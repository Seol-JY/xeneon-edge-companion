import Foundation
import Testing
@testable import EdgeCore

@Suite struct SpotifyPKCETests {
  @Test func challengeMatchesRFC7636Vector() {
    #expect(SpotifyPKCE.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
  }

  @Test func verifierUsesUnreservedCharactersAndValidLength() {
    let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    for length in [10, 43, 64, 128, 500] {
      let v = SpotifyPKCE.makeVerifier(length: length)
      #expect((43 ... 128).contains(v.count))
      #expect(v.allSatisfy { allowed.contains($0) })
    }
    #expect(SpotifyPKCE.makeVerifier() != SpotifyPKCE.makeVerifier())
  }

  @Test func challengeIsBase64URLWithoutPadding() {
    let c = SpotifyPKCE.challenge(for: SpotifyPKCE.makeVerifier())
    #expect(c.count == 43)
    #expect(!c.contains("=") && !c.contains("+") && !c.contains("/"))
  }
}

@Suite struct SpotifyOAuthTests {
  @Test func authorizeURLCarriesPKCEAndLoopbackRedirect() throws {
    let redirect = SpotifyOAuth.redirectURI(port: 47823)
    #expect(redirect == "http://127.0.0.1:47823/callback")
    let url = SpotifyOAuth.authorizeURL(clientID: "abc", redirectURI: redirect, challenge: "ch", state: "st")
    let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
    func value(_ n: String) -> String? { items.first { $0.name == n }?.value }
    #expect(url.host == "accounts.spotify.com")
    #expect(value("client_id") == "abc")
    #expect(value("response_type") == "code")
    #expect(value("redirect_uri") == redirect)
    #expect(value("code_challenge_method") == "S256")
    #expect(value("code_challenge") == "ch")
    #expect(value("state") == "st")
    #expect(value("scope")?.split(separator: " ").count == 7)
    #expect(value("client_secret") == nil)
    #expect(url.absoluteString.contains("redirect_uri=http%3A%2F%2F127.0.0.1%3A47823%2Fcallback"))
  }

  @Test func tokenBodiesAreFormEncoded() {
    let exchange = String(decoding: SpotifyOAuth.tokenRequestBody(code: "a+b/c", verifier: "v~1", clientID: "id", redirectURI: "http://127.0.0.1:1/callback"), as: UTF8.self)
    #expect(exchange == "grant_type=authorization_code&code=a%2Bb%2Fc&redirect_uri=http%3A%2F%2F127.0.0.1%3A1%2Fcallback&client_id=id&code_verifier=v~1")
    let refresh = String(decoding: SpotifyOAuth.refreshRequestBody(refreshToken: "r=1", clientID: "id"), as: UTF8.self)
    #expect(refresh == "grant_type=refresh_token&refresh_token=r%3D1&client_id=id")
  }

  @Test func callbackParsing() {
    #expect(SpotifyOAuth.parseCallback(target: "/callback?code=xyz&state=s1", expectedState: "s1") == .success("xyz"))
    #expect(SpotifyOAuth.parseCallback(target: "/callback?code=xyz&state=other", expectedState: "s1") == .failure(.stateMismatch))
    #expect(SpotifyOAuth.parseCallback(target: "/callback?error=access_denied&state=s1", expectedState: "s1") == .failure(.denied))
    #expect(SpotifyOAuth.parseCallback(target: "/favicon.ico", expectedState: "s1") == nil)
    #expect(SpotifyOAuth.requestTarget("GET /callback?code=1&state=2 HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n") == "/callback?code=1&state=2")
    #expect(SpotifyOAuth.requestTarget("POST / HTTP/1.1") == nil)
  }
}

@Suite struct SpotifyTokenTests {
  let now = Date(timeIntervalSince1970: 1_000_000)

  @Test func parsesExchangeResponse() throws {
    let json = #"{"access_token":"A","token_type":"Bearer","scope":"user-library-read","expires_in":3600,"refresh_token":"R"}"#
    let t = try SpotifyToken.parse(Data(json.utf8), now: now)
    #expect(t == SpotifyToken(access: "A", refresh: "R", expires: now.addingTimeInterval(3600), scope: "user-library-read"))
    #expect(!t.needsRefresh(at: now))
    #expect(t.needsRefresh(at: now.addingTimeInterval(3550)))
  }

  @Test func refreshKeepsPreviousRefreshTokenWhenOmitted() throws {
    let old = SpotifyToken(access: "A", refresh: "R", expires: now, scope: "s")
    let t = try SpotifyToken.parse(Data(#"{"access_token":"B","expires_in":3600}"#.utf8), now: now, previous: old)
    #expect(t.access == "B" && t.refresh == "R" && t.scope == "s")
    let rotated = try SpotifyToken.parse(Data(#"{"access_token":"C","expires_in":60,"refresh_token":"R2"}"#.utf8), now: now, previous: old)
    #expect(rotated.refresh == "R2")
  }

  @Test func errorResponsesThrowReadableMessages() {
    do {
      _ = try SpotifyToken.parse(Data(#"{"error":"invalid_grant","error_description":"Invalid refresh token"}"#.utf8))
      Issue.record("expected an error")
    } catch {
      #expect(error as? SpotifyAuthError == .tokenResponse("Invalid refresh token"))
    }
    #expect(SpotifyToken.isInvalidGrant(Data(#"{"error":"invalid_grant"}"#.utf8)))
    #expect(!SpotifyToken.isInvalidGrant(Data(#"{"error":"server_error"}"#.utf8)))
    #expect(!SpotifyToken.isInvalidGrant(nil))
  }

  @Test func tokenRoundTripsThroughJSON() throws {
    let t = SpotifyToken(access: "A", refresh: "R", expires: now, scope: "x")
    #expect(try JSONDecoder().decode(SpotifyToken.self, from: JSONEncoder().encode(t)) == t)
  }
}

@Suite struct SpotifyAPIErrorTests {
  @Test func classifiesStatuses() {
    let premium = Data(#"{"error":{"status":403,"message":"Player command failed: Premium required","reason":"PREMIUM_REQUIRED"}}"#.utf8)
    #expect(SpotifyAPIError.classify(status: 403, body: premium, retryAfter: nil, player: true) == .premiumRequired)
    #expect(SpotifyAPIError.classify(status: 403, body: Data(#"{"error":{"status":403,"message":"Restriction violated"}}"#.utf8), retryAfter: nil, player: true) == .server(status: 403, message: "Restriction violated"))
    #expect(SpotifyAPIError.classify(status: 404, body: Data(#"{"error":{"status":404,"message":"Player command failed: No active device found","reason":"NO_ACTIVE_DEVICE"}}"#.utf8), retryAfter: nil, player: false) == .noActiveDevice)
    #expect(SpotifyAPIError.classify(status: 404, body: nil, retryAfter: nil, player: true) == .noActiveDevice)
    #expect(SpotifyAPIError.classify(status: 404, body: nil, retryAfter: nil, player: false) == .server(status: 404, message: nil))
    #expect(SpotifyAPIError.classify(status: 401, body: nil, retryAfter: nil, player: false) == .unauthorized)
    #expect(SpotifyAPIError.classify(status: 429, body: nil, retryAfter: "12", player: false) == .rateLimited(retryAfter: 12))
    #expect(SpotifyAPIError.classify(status: 204, body: nil, retryAfter: nil, player: true) == nil)
  }

  @Test func retryAfterDefaultsAndClamps() {
    #expect(SpotifyAPIError.parseRetryAfter(nil) == 5)
    #expect(SpotifyAPIError.parseRetryAfter("abc") == 5)
    #expect(SpotifyAPIError.parseRetryAfter("0") == 1)
    #expect(SpotifyAPIError.parseRetryAfter("99999") == 3600)
  }
}

@Suite struct SpotifyParsingTests {
  @Test func parsesDevices() {
    let json = #"{"devices":[{"id":"d1","is_active":true,"is_restricted":false,"name":"Tony's Air","type":"Computer","volume_percent":60,"supports_volume":true},{"id":null,"is_active":false,"name":"Kitchen","type":"Speaker","volume_percent":null},{"id":"d3","name":"TV","type":"TV","is_restricted":true}]}"#
    let devices = SpotifyDevice.parseList(Data(json.utf8))
    #expect(devices.count == 3)
    #expect(devices[0] == SpotifyDevice(id: "d1", name: "Tony's Air", type: "Computer", isActive: true, volume: 60, supportsVolume: true))
    #expect(!devices[1].isSelectable && devices[1].volume == nil && !devices[1].supportsVolume)
    #expect(!devices[2].isSelectable)
    #expect(SpotifyDevice.parseList(Data("garbage".utf8)).isEmpty)
  }

  @Test func parsesPlayback() {
    let json = #"{"device":{"id":"d1","name":"Air","type":"Computer","is_active":true,"volume_percent":40,"supports_volume":true},"shuffle_state":true,"repeat_state":"context","is_playing":true,"item":{"uri":"spotify:track:1"}}"#
    let p = SpotifyPlayback.parse(Data(json.utf8))
    #expect(p?.shuffle == true && p?.repeatMode == .context && p?.isPlaying == true && p?.device?.volume == 40 && p?.itemURI == "spotify:track:1")
    #expect(SpotifyPlayback.parse(nil) == nil)
    #expect(SpotifyPlayback.parse(Data()) == nil)
    #expect(SpotifyRepeat.off.next == .context && SpotifyRepeat.context.next == .track && SpotifyRepeat.track.next == .off)
  }

  @Test func parsesPlaylistsWithMissingImages() throws {
    let json = #"{"items":[{"uri":"spotify:playlist:1","name":"Mix","owner":{"display_name":"Tony"},"tracks":{"total":12},"images":[{"url":"https://i/640","width":640},{"url":"https://i/300","width":300},{"url":"https://i/60","width":60}]},{"uri":"spotify:playlist:2","name":"Empty","images":null},null],"next":"https://api.spotify.com/v1/me/playlists?offset=50&limit=50","total":51}"#
    let page = try #require(SpotifyLibraryParser.parse(Data(json.utf8), section: .playlists))
    #expect(page.items.count == 2)
    #expect(page.items[0].title == "Mix" && page.items[0].subtitle == "Tony · 12 songs" && page.items[0].imageURL?.absoluteString == "https://i/300")
    #expect(page.items[0].contextURI == "spotify:playlist:1" && !page.items[0].isTrack)
    #expect(page.items[1].imageURL == nil)
    #expect(page.next?.absoluteString.contains("offset=50") == true)
    #expect(page.total == 51)
  }

  @Test func parsesAlbumsLikedAndRecent() throws {
    let albums = #"{"items":[{"added_at":"x","album":{"uri":"spotify:album:9","name":"LP","artists":[{"name":"A"},{"name":"B"}],"images":[{"url":"https://i/a","width":640}]}}],"next":null}"#
    let a = try #require(SpotifyLibraryParser.parse(Data(albums.utf8), section: .albums))
    #expect(a.items.first?.subtitle == "A, B" && a.items.first?.contextURI == "spotify:album:9" && a.next == nil)

    let liked = #"{"items":[{"track":{"uri":"spotify:track:1","name":"Song","artists":[{"name":"A"}],"album":{"images":[]}}},{"track":{"uri":"spotify:local:x","name":"Local","is_local":true}}]}"#
    let l = try #require(SpotifyLibraryParser.parse(Data(liked.utf8), section: .liked, startIndex: 50))
    #expect(l.items.count == 1 && l.items[0].isTrack && l.items[0].contextURI == nil && l.items[0].id == "50-spotify:track:1")

    let recent = #"{"items":[{"track":{"uri":"spotify:track:1","name":"Song"},"context":{"uri":"spotify:playlist:7","type":"playlist"}},{"track":{"uri":"spotify:track:1","name":"Song"},"context":null}],"next":"https://api.spotify.com/v1/me/player/recently-played?before=1"}"#
    let r = try #require(SpotifyLibraryParser.parse(Data(recent.utf8), section: .recent))
    #expect(r.items.count == 2 && r.items[0].id != r.items[1].id)
    #expect(r.items[0].contextURI == "spotify:playlist:7" && r.items[1].contextURI == nil)
  }

  @Test func playRequestBodies() {
    let ctx = SpotifyPlayRequest.body(contextURI: "spotify:playlist:1", uris: nil, offsetURI: "spotify:track:2")
    #expect(ctx["context_uri"] as? String == "spotify:playlist:1")
    #expect((ctx["offset"] as? [String: String])?["uri"] == "spotify:track:2")
    let tracks = SpotifyPlayRequest.body(contextURI: nil, uris: (0 ..< 150).map { "spotify:track:\($0)" }, offsetURI: nil)
    #expect((tracks["uris"] as? [String])?.count == 100)
    #expect(SpotifyPlayRequest.body(contextURI: nil, uris: [], offsetURI: nil).isEmpty)
  }
}
