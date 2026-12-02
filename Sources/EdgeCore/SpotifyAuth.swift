import CryptoKit
import Foundation

/// OAuth 2.0 Authorization Code with PKCE for the Spotify Web API: no client secret, the user's
/// own Client ID, and a loopback redirect. Pure helpers, so they can be unit tested.
public enum SpotifyOAuth {
  public static let authorizeEndpoint = URL(string: "https://accounts.spotify.com/authorize")!
  public static let tokenEndpoint = URL(string: "https://accounts.spotify.com/api/token")!

  /// The minimum the widget needs: playback state and control, playlists, saved albums and
  /// tracks, and recently played.
  public static let scopes = [
    "user-read-playback-state",
    "user-modify-playback-state",
    "user-read-currently-playing",
    "playlist-read-private",
    "playlist-read-collaborative",
    "user-library-read",
    "user-read-recently-played",
  ]

  public static func redirectURI(port: UInt16) -> String { "http://127.0.0.1:\(port)/callback" }

  public static func authorizeURL(clientID: String, redirectURI: String, challenge: String, state: String,
                                  scopes: [String] = scopes) -> URL {
    var c = URLComponents(url: authorizeEndpoint, resolvingAgainstBaseURL: false)!
    c.percentEncodedQueryItems = [
      ("client_id", clientID),
      ("response_type", "code"),
      ("redirect_uri", redirectURI),
      ("code_challenge_method", "S256"),
      ("code_challenge", challenge),
      ("state", state),
      ("scope", scopes.joined(separator: " ")),
    ].map { URLQueryItem(name: $0.0, value: formEscape($0.1)) }
    return c.url!
  }

  public static func tokenRequestBody(code: String, verifier: String, clientID: String, redirectURI: String) -> Data {
    Data(formEncode([
      ("grant_type", "authorization_code"),
      ("code", code),
      ("redirect_uri", redirectURI),
      ("client_id", clientID),
      ("code_verifier", verifier),
    ]).utf8)
  }

  public static func refreshRequestBody(refreshToken: String, clientID: String) -> Data {
    Data(formEncode([
      ("grant_type", "refresh_token"),
      ("refresh_token", refreshToken),
      ("client_id", clientID),
    ]).utf8)
  }

  /// `application/x-www-form-urlencoded`, escaping everything but RFC 3986 unreserved characters.
  public static func formEncode(_ fields: [(String, String)]) -> String {
    fields.map { "\(formEscape($0.0))=\(formEscape($0.1))" }.joined(separator: "&")
  }

  static func formEscape(_ s: String) -> String {
    var allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
    allowed.insert(charactersIn: "-._~")
    return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
  }

  /// Reads the request target the browser sent to the loopback listener
  /// (`/callback?code=…&state=…`). Nil for anything else (a favicon request), so the listener
  /// keeps waiting.
  public static func parseCallback(target: String, expectedState: String) -> Result<String, SpotifyAuthError>? {
    guard let c = URLComponents(string: target), c.path == "/callback" else { return nil }
    let items = c.queryItems ?? []
    func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
    guard value("state") == expectedState else { return .failure(.stateMismatch) }
    if let error = value("error") { return .failure(error == "access_denied" ? .denied : .provider(error)) }
    guard let code = value("code"), !code.isEmpty else { return .failure(.provider("no code")) }
    return .success(code)
  }

  /// The target of an HTTP request line such as `GET /callback?code=x HTTP/1.1`.
  public static func requestTarget(_ request: String) -> String? {
    guard let line = request.split(whereSeparator: \.isNewline).first else { return nil }
    let parts = line.split(separator: " ")
    guard parts.count >= 2, parts[0] == "GET" else { return nil }
    return String(parts[1])
  }
}

public enum SpotifyAuthError: Error, Equatable {
  case stateMismatch
  case denied
  case provider(String)
  case tokenResponse(String)

  public var message: String {
    switch self {
    case .stateMismatch: return "The sign-in response didn't match this request."
    case .denied: return "Access wasn't allowed in Spotify."
    case let .provider(error): return "Spotify returned \(error)."
    case let .tokenResponse(error): return error
    }
  }
}

/// PKCE code verifier, challenge and state (RFC 7636).
public enum SpotifyPKCE {
  static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

  /// 43–128 unreserved characters; 64 by default.
  public static func makeVerifier<R: RandomNumberGenerator>(length: Int = 64, using rng: inout R) -> String {
    let n = min(max(length, 43), 128)
    return String((0 ..< n).map { _ in alphabet[Int.random(in: 0 ..< alphabet.count, using: &rng)] })
  }

  public static func makeVerifier(length: Int = 64) -> String {
    var rng = SystemRandomNumberGenerator()
    return makeVerifier(length: length, using: &rng)
  }

  public static func makeState() -> String {
    var rng = SystemRandomNumberGenerator()
    return makeVerifier(length: 43, using: &rng)
  }

  /// BASE64URL(SHA256(verifier)) without padding.
  public static func challenge(for verifier: String) -> String {
    base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
  }

  static func base64URL(_ data: Data) -> String {
    data.base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }
}

/// Access and refresh tokens, kept in the keychain as JSON (never in user defaults or logs).
public struct SpotifyToken: Codable, Equatable {
  public var access: String
  public var refresh: String
  public var expires: Date
  public var scope: String

  public init(access: String, refresh: String, expires: Date, scope: String = "") {
    self.access = access
    self.refresh = refresh
    self.expires = expires
    self.scope = scope
  }

  /// Refresh a minute early so a request never goes out with a token about to lapse.
  public func needsRefresh(at now: Date = Date(), margin: TimeInterval = 60) -> Bool {
    access.isEmpty || now.addingTimeInterval(margin) >= expires
  }

  /// Parses a token endpoint response. A refresh response may leave out `refresh_token`, in
  /// which case the previous one stays valid.
  public static func parse(_ data: Data, now: Date = Date(), previous: SpotifyToken? = nil) throws -> SpotifyToken {
    struct Response: Decodable {
      var access_token: String?
      var refresh_token: String?
      var expires_in: Double?
      var scope: String?
      var error: String?
      var error_description: String?
    }
    guard let r = try? JSONDecoder().decode(Response.self, from: data) else {
      throw SpotifyAuthError.tokenResponse("Unreadable token response")
    }
    guard let access = r.access_token, !access.isEmpty else {
      throw SpotifyAuthError.tokenResponse(r.error_description ?? r.error ?? "No access token")
    }
    let refresh = (r.refresh_token?.isEmpty == false ? r.refresh_token : nil) ?? previous?.refresh ?? ""
    return SpotifyToken(access: access, refresh: refresh, expires: now.addingTimeInterval(r.expires_in ?? 3600),
                        scope: r.scope ?? previous?.scope ?? "")
  }

  /// True when a refresh failure means the grant is gone (revoked or expired) rather than a blip.
  public static func isInvalidGrant(_ data: Data?) -> Bool {
    guard let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
    return (json["error"] as? String) == "invalid_grant" || (json["error"] as? String) == "invalid_client"
  }
}
