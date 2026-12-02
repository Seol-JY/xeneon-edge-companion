import Foundation

/// Errors from the Spotify Web API, classified for what the widget should say.
public enum SpotifyAPIError: Error, Equatable {
  case notConnected
  /// The token was refused even after a refresh, or the grant was revoked.
  case unauthorized
  case premiumRequired
  case noActiveDevice
  case rateLimited(retryAfter: TimeInterval)
  case offline
  case server(status: Int, message: String?)

  /// Classifies an error response. `player` marks /me/player endpoints, where a 404 means no
  /// device is active.
  public static func classify(status: Int, body: Data?, retryAfter: String?, player: Bool) -> SpotifyAPIError? {
    guard !(200 ..< 300).contains(status) else { return nil }
    let (message, reason) = parseError(body)
    switch status {
    case 401: return .unauthorized
    case 403:
      if reason == "PREMIUM_REQUIRED" || (message?.lowercased().contains("premium") ?? false) { return .premiumRequired }
      return .server(status: 403, message: message)
    case 404:
      if reason == "NO_ACTIVE_DEVICE" || player { return .noActiveDevice }
      return .server(status: 404, message: message)
    case 429: return .rateLimited(retryAfter: parseRetryAfter(retryAfter))
    default: return .server(status: status, message: message)
    }
  }

  /// Seconds from a Retry-After header; 5 when missing or unreadable, at most an hour.
  public static func parseRetryAfter(_ header: String?) -> TimeInterval {
    guard let header, let seconds = Double(header.trimmingCharacters(in: .whitespaces)), seconds >= 0 else { return 5 }
    return min(max(seconds, 1), 3600)
  }

  static func parseError(_ body: Data?) -> (message: String?, reason: String?) {
    guard let body, let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return (nil, nil) }
    if let error = json["error"] as? [String: Any] {
      return (error["message"] as? String, error["reason"] as? String)
    }
    return (json["error_description"] as? String ?? json["error"] as? String, nil)
  }
}

/// A Spotify Connect device from GET /v1/me/player/devices.
public struct SpotifyDevice: Equatable, Identifiable, Decodable {
  public var id: String
  public var name: String
  public var type: String
  public var isActive: Bool
  public var isRestricted: Bool
  public var volume: Int?
  public var supportsVolume: Bool

  public init(id: String, name: String, type: String, isActive: Bool = false, isRestricted: Bool = false,
              volume: Int? = nil, supportsVolume: Bool = false) {
    self.id = id; self.name = name; self.type = type; self.isActive = isActive
    self.isRestricted = isRestricted; self.volume = volume; self.supportsVolume = supportsVolume
  }

  private enum CodingKeys: String, CodingKey {
    case id, name, type, is_active, is_restricted, volume_percent, supports_volume
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? ""
    name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
    type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? "Unknown"
    isActive = (try? c.decodeIfPresent(Bool.self, forKey: .is_active)) ?? false
    isRestricted = (try? c.decodeIfPresent(Bool.self, forKey: .is_restricted)) ?? false
    volume = try? c.decodeIfPresent(Int.self, forKey: .volume_percent)
    // Older responses leave supports_volume out; a reported volume implies support.
    supportsVolume = (try? c.decodeIfPresent(Bool.self, forKey: .supports_volume)) ?? (volume != nil)
  }

  /// Devices without an id can't be targeted; restricted ones refuse Web API commands.
  public var isSelectable: Bool { !id.isEmpty && !isRestricted }

  public static func parseList(_ data: Data) -> [SpotifyDevice] {
    struct Response: Decodable { var devices: [SpotifyDevice]? }
    return ((try? JSONDecoder().decode(Response.self, from: data))?.devices ?? []).filter { !$0.name.isEmpty }
  }
}

public enum SpotifyRepeat: String, Equatable {
  case off, context, track

  /// Spotify's own order: off → all (context) → one (track).
  public var next: SpotifyRepeat {
    switch self {
    case .off: return .context
    case .context: return .track
    case .track: return .off
    }
  }
}

/// Shuffle, repeat and the active device from GET /v1/me/player.
public struct SpotifyPlayback: Equatable {
  public var device: SpotifyDevice?
  public var isPlaying: Bool
  public var shuffle: Bool
  public var repeatMode: SpotifyRepeat
  public var itemURI: String?

  public init(device: SpotifyDevice? = nil, isPlaying: Bool = false, shuffle: Bool = false,
              repeatMode: SpotifyRepeat = .off, itemURI: String? = nil) {
    self.device = device; self.isPlaying = isPlaying; self.shuffle = shuffle
    self.repeatMode = repeatMode; self.itemURI = itemURI
  }

  /// Nil for an empty body (204: nothing playing anywhere).
  public static func parse(_ data: Data?) -> SpotifyPlayback? {
    struct Item: Decodable { var uri: String? }
    struct Response: Decodable {
      var device: SpotifyDevice?
      var is_playing: Bool?
      var shuffle_state: Bool?
      var repeat_state: String?
      var item: Item?
    }
    guard let data, !data.isEmpty, let r = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
    return SpotifyPlayback(device: r.device, isPlaying: r.is_playing ?? false, shuffle: r.shuffle_state ?? false,
                           repeatMode: SpotifyRepeat(rawValue: r.repeat_state ?? "off") ?? .off, itemURI: r.item?.uri)
  }
}

public enum SpotifyLibrarySection: String, CaseIterable, Identifiable {
  case playlists, albums, liked, recent
  public var id: String { rawValue }

  /// First page; later pages follow the response's absolute `next` URL.
  public var firstPage: URL {
    switch self {
    case .playlists: return URL(string: "https://api.spotify.com/v1/me/playlists?limit=50")!
    case .albums: return URL(string: "https://api.spotify.com/v1/me/albums?limit=50")!
    case .liked: return URL(string: "https://api.spotify.com/v1/me/tracks?limit=50")!
    case .recent: return URL(string: "https://api.spotify.com/v1/me/player/recently-played?limit=50")!
    }
  }
}

/// One row in the library browser: a playlist, album or track.
public struct SpotifyLibraryItem: Equatable, Identifiable {
  /// Unique within a list (recently played repeats tracks).
  public var id: String
  public var uri: String
  public var title: String
  public var subtitle: String
  public var imageURL: URL?
  /// Playlist or album to play; for a track, the playlist or album it was played from, if any.
  public var contextURI: String?
  public var isTrack: Bool

  public init(id: String, uri: String, title: String, subtitle: String, imageURL: URL?, contextURI: String?, isTrack: Bool) {
    self.id = id; self.uri = uri; self.title = title; self.subtitle = subtitle
    self.imageURL = imageURL; self.contextURI = contextURI; self.isTrack = isTrack
  }
}

public struct SpotifyLibraryPage: Equatable {
  public var items: [SpotifyLibraryItem]
  public var next: URL?
  public var total: Int?
}

public enum SpotifyLibraryParser {
  private struct Image: Decodable { var url: String?; var width: Int? }
  private struct Artist: Decodable { var name: String? }
  private struct Owner: Decodable { var display_name: String?; var id: String? }
  private struct Album: Decodable { var uri: String?; var name: String?; var images: [Image]?; var artists: [Artist]? }
  private struct Track: Decodable { var uri: String?; var name: String?; var artists: [Artist]?; var album: Album?; var is_local: Bool? }
  private struct Context: Decodable { var uri: String?; var type: String? }
  private struct Tracks: Decodable { var total: Int? }
  private struct Playlist: Decodable { var uri: String?; var name: String?; var images: [Image]?; var owner: Owner?; var tracks: Tracks? }
  private struct Entry: Decodable {
    var album: Album?
    var track: Track?
    var context: Context?
    // Playlist fields when the entry itself is a playlist.
    var uri: String?
    var name: String?
    var images: [Image]?
    var owner: Owner?
    var tracks: Tracks?
  }
  private struct Response: Decodable { var items: [Entry?]?; var next: String?; var total: Int? }

  /// Parses one page of a library section. `startIndex` keeps ids unique across pages.
  public static func parse(_ data: Data, section: SpotifyLibrarySection, startIndex: Int = 0) -> SpotifyLibraryPage? {
    guard let r = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
    var items: [SpotifyLibraryItem] = []
    for (offset, entry) in (r.items ?? []).enumerated() {
      guard let entry else { continue }
      let index = startIndex + offset
      switch section {
      case .playlists:
        guard let uri = entry.uri, let name = entry.name else { continue }
        let owner = entry.owner?.display_name ?? ""
        let count = entry.tracks?.total.map { "\($0) songs" }
        items.append(SpotifyLibraryItem(id: "\(index)-\(uri)", uri: uri, title: name,
                                        subtitle: [owner, count].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
                                        imageURL: pickImage(entry.images), contextURI: uri, isTrack: false))
      case .albums:
        guard let album = entry.album, let uri = album.uri, let name = album.name else { continue }
        items.append(SpotifyLibraryItem(id: "\(index)-\(uri)", uri: uri, title: name, subtitle: artists(album.artists),
                                        imageURL: pickImage(album.images), contextURI: uri, isTrack: false))
      case .liked, .recent:
        guard let track = entry.track, let uri = track.uri, let name = track.name, track.is_local != true else { continue }
        items.append(SpotifyLibraryItem(id: "\(index)-\(uri)", uri: uri, title: name, subtitle: artists(track.artists),
                                        imageURL: pickImage(track.album?.images),
                                        contextURI: section == .recent ? entry.context?.uri : nil, isTrack: true))
      }
    }
    return SpotifyLibraryPage(items: items, next: r.next.flatMap(URL.init(string:)), total: r.total)
  }

  private static func artists(_ list: [Artist]?) -> String {
    (list ?? []).compactMap(\.name).joined(separator: ", ")
  }

  /// The smallest image at least 160 px wide (thumbnails), else the largest there is.
  private static func pickImage(_ images: [Image]?) -> URL? {
    let usable = (images ?? []).filter { $0.url != nil }
    let sorted = usable.sorted { ($0.width ?? 0) < ($1.width ?? 0) }
    let pick = sorted.first { ($0.width ?? 0) >= 160 } ?? sorted.last
    return pick?.url.flatMap(URL.init(string:))
  }
}

/// Body for PUT /v1/me/player/play.
public enum SpotifyPlayRequest {
  /// A playlist or album (optionally starting at a track), or a list of tracks.
  public static func body(contextURI: String?, uris: [String]?, offsetURI: String?) -> [String: Any] {
    var body: [String: Any] = [:]
    if let contextURI {
      body["context_uri"] = contextURI
      if let offsetURI { body["offset"] = ["uri": offsetURI] }
    } else if let uris, !uris.isEmpty {
      body["uris"] = Array(uris.prefix(100))
    }
    return body
  }
}
