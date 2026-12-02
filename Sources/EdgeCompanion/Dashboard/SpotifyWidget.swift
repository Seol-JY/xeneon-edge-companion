import AppKit
import EdgeCore
import SwiftUI

/// Spotify's current track: artwork (tap to open Spotify), title, artist, a progress bar you can
/// tap to seek, previous / play-pause / next, and volume (a slider you can drag or tap; − / + on a
/// compact 1×1). Side by side in a wide card, stacked in a tall or large one, compact in a 1×1.
/// Shows an idle card while Spotify is closed or has nothing loaded.
struct SpotifyWidget: View {
  @ObservedObject private var spotify = SpotifyController.shared
  @ObservedObject private var web = SpotifyWebAPI.shared

  var body: some View {
    WidgetCard {
      SpotifyBackdrop()
    } content: {
      Group {
        if spotify.hasTrack { SpotifyPlayerView() } else { SpotifyIdleView() }
      }
      .animation(.easeInOut(duration: 0.3), value: spotify.hasTrack)
    }
    .overlay(alignment: .bottom) {
      // Web API failures from the widget's own buttons (the sheet shows its own banner).
      if web.panel == nil, let problem = web.problem {
        SpotifyToast(problem: problem)
          .padding(10)
          .transition(.opacity.combined(with: .offset(y: 8)))
      }
    }
    .animation(.easeOut(duration: 0.25), value: web.problem)
    .onAppear {
      spotify.start()
      web.retain()
    }
    .onDisappear { web.release() }
  }
}

/// A short message over the widget; taps dismiss it and it leaves by itself after a few seconds.
private struct SpotifyToast: View {
  let problem: SpotifyAPIError
  @ObservedObject private var web = SpotifyWebAPI.shared

  var body: some View {
    Button {
      if problem == .noActiveDevice { web.panel = .devices }
      web.problem = nil
    } label: {
      Text(problem.userMessage)
        .font(Theme.text(14, weight: .semibold))
        .foregroundStyle(Theme.textPrimary)
        .lineLimit(2)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Capsule().fill(Color.black.opacity(0.78)))
        .overlay(Capsule().strokeBorder(Theme.warning.opacity(0.5), lineWidth: 1))
        .contentShape(Capsule())
    }
    .buttonStyle(PressableStyle())
    .task(id: problem) {
      try? await Task.sleep(for: .seconds(5))
      if web.problem == problem, web.panel == nil { web.problem = nil }
    }
  }
}

/// Devices and Library buttons, shown once the Spotify Web API is connected.
struct SpotifyWebButtons: View {
  var size: CGFloat = 40
  var labeled = false
  @ObservedObject private var web = SpotifyWebAPI.shared

  var body: some View {
    if web.isConnected {
      HStack(spacing: labeled ? 12 : 8) {
        button(tr("기기", "Devices"), "hifispeaker.2.fill") { web.panel = .devices }
        button(tr("보관함", "Library"), "square.stack.fill") { web.panel = .library(.playlists) }
      }
    }
  }

  private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Group {
        if labeled {
          Label(title, systemImage: symbol)
            .font(Theme.text(size * 0.36, weight: .semibold))
            .padding(.horizontal, size * 0.4)
            .frame(height: size)
        } else {
          Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .frame(width: size, height: size)
        }
      }
      .foregroundStyle(Color.white.opacity(0.88))
      .background(Capsule().fill(Color.white.opacity(0.12)))
      .contentShape(Capsule().inset(by: -6))
    }
    .buttonStyle(PressableStyle())
  }
}

enum SpotifyStyle {
  static let green = Color(red: 0.118, green: 0.843, blue: 0.376)
}

private struct SpotifyPlayerView: View {
  var body: some View {
    GeometryReader { geo in
      let w = geo.size.width, h = geo.size.height
      Group {
        // A 1×1 on a page with few columns is wide too, but too small for the side-by-side layout.
        if w > h * 1.3, w >= 560 { wide(w: w, h: h) }
        else if h > w * 1.3 || h >= 480 { stacked(w: w, h: h) }
        else { compact(w: w, h: h) }
      }
      .frame(width: w, height: h)
    }
  }

  /// 2×1: artwork on the left, everything else beside it.
  private func wide(w: CGFloat, h: CGFloat) -> some View {
    let art = min(h, w * 0.42)
    return HStack(spacing: 28) {
      SpotifyArtwork(side: art)
      VStack(alignment: .leading, spacing: 0) {
        HStack {
          SpotifyBadge(size: 13)
          Spacer()
          SpotifyWebButtons(size: 40)
        }
        .padding(.bottom, 10)
        SpotifyTitle(titleSize: 30, artistSize: 19, lines: 2)
          .padding(.bottom, 20)
        SpotifyProgress()
          .padding(.bottom, 16)
        SpotifyTransport(main: 58)
          .frame(maxWidth: .infinity)
        SpotifyVolumeControl(style: .bar)
          .padding(.top, 12)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .frame(maxHeight: .infinity, alignment: .center)
    }
    .frame(maxHeight: .infinity)
  }

  /// 1×1: small artwork beside the title, controls underneath. Volume is − / + when the
  /// card is too narrow for a slider; a slim bar is used when there is enough width.
  private func compact(w: CGFloat, h: CGFloat) -> some View {
    let art = min(w * 0.4, h * 0.4)
    return VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .bottom, spacing: 14) {
        SpotifyArtwork(side: art)
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            SpotifyBadge(size: 11.5)
            Spacer(minLength: 4)
            SpotifyWebButtons(size: 34)
          }
          SpotifyTitle(titleSize: 19, artistSize: 14.5, lines: 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      Spacer(minLength: 8)
      SpotifyProgress()
      Spacer(minLength: 8)
      SpotifyTransport(main: 50)
        .frame(maxWidth: .infinity)
      SpotifyVolumeControl(style: w >= 300 ? .bar : .stepper)
        .padding(.top, 8)
    }
  }

  /// 1×2 and 2×2: large artwork on top, centred text and controls below.
  private func stacked(w: CGFloat, h: CGFloat) -> some View {
    let art = max(80, min(w * 0.95, h - (SpotifyWebAPI.shared.isConnected ? 340 : 280)))
    return VStack(spacing: 0) {
      SpotifyArtwork(side: art)
      Spacer(minLength: 14)
      SpotifyTitle(titleSize: 26, artistSize: 18, lines: 1, alignment: .center)
      Spacer(minLength: 12)
      SpotifyProgress()
      Spacer(minLength: 12)
      SpotifyTransport(main: 58)
      SpotifyVolumeControl(style: .bar)
        .padding(.top, 12)
      if SpotifyWebAPI.shared.isConnected {
        Spacer(minLength: 12)
        SpotifyWebButtons(size: 44, labeled: true)
      }
    }
    .frame(maxWidth: .infinity)
  }
}

/// Spotify closed, not installed, or nothing loaded.
private struct SpotifyIdleView: View {
  @ObservedObject private var spotify = SpotifyController.shared

  var body: some View {
    GeometryReader { geo in
      let w = geo.size.width, h = geo.size.height
      let icon = min(96, max(44, min(w, h) * 0.3))
      let content = Group {
        Button { spotify.openSpotify() } label: { SpotifyAppIcon().frame(width: icon, height: icon) }
          .buttonStyle(PressableStyle())
          .disabled(spotify.state == .notInstalled)
        VStack(alignment: w > h * 1.3 ? .leading : .center, spacing: 5) {
          Text(title)
            .font(Theme.text(w > 420 ? 24 : 19, weight: .bold))
            .foregroundStyle(Theme.textPrimary)
          Text(subtitle)
            .font(Theme.text(w > 420 ? 15 : 13.5, weight: .medium))
            .foregroundStyle(Theme.textSecondary)
          if let action = actionTitle {
            Button(action: perform) {
              Label(action.text, systemImage: action.symbol)
                .font(Theme.text(14, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.88))
                .padding(.horizontal, 16)
                .frame(height: 38)
                .background(Capsule().fill(SpotifyStyle.green))
                .contentShape(Capsule())
            }
            .buttonStyle(PressableStyle())
            .padding(.top, 10)
          }
          if SpotifyWebAPI.shared.isConnected {
            SpotifyWebButtons(size: 38, labeled: w > 300)
              .padding(.top, actionTitle == nil ? 10 : 2)
          }
          if spotify.volumeAvailable || SpotifyWebAPI.shared.isConnected {
            SpotifyVolumeControl(style: w >= 300 ? .bar : .stepper)
              .padding(.top, 10)
          }
        }
        .multilineTextAlignment(w > h * 1.3 ? .leading : .center)
        .lineLimit(2)
        .minimumScaleFactor(0.8)
      }
      Group {
        if w > h * 1.3 {
          HStack(spacing: 24) { content }
        } else {
          VStack(spacing: 16) { content }
        }
      }
      .frame(width: w, height: h)
    }
  }

  private var title: String {
    switch spotify.state {
    case .notInstalled: return tr("Spotify 없음", "Spotify isn't installed")
    case .notRunning: return tr("Spotify가 꺼져 있어요", "Spotify not running")
    default: return tr("재생 중인 곡 없음", "Nothing playing")
    }
  }

  private var subtitle: String {
    switch spotify.state {
    case .notInstalled: return tr("spotify.com에서 설치하세요", "Get it from spotify.com")
    case .notRunning: return tr("아이콘을 누르면 열려요", "Tap the icon to open it")
    default: return "Spotify"
    }
  }

  private var actionTitle: (text: String, symbol: String)? {
    switch spotify.state {
    case .notRunning: return (tr("Spotify 열기", "Open Spotify"), "arrow.up.forward.app")
    case .idle: return (tr("재생", "Play"), "play.fill")
    default: return nil
    }
  }

  private func perform() {
    if spotify.state == .idle { spotify.playPause() } else { spotify.openSpotify() }
  }
}

private struct SpotifyAppIcon: View {
  var body: some View {
    if let url = SpotifyController.appURL {
      Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().interpolation(.high)
    } else {
      Image(systemName: "music.note")
        .resizable().scaledToFit().padding(18)
        .foregroundStyle(Theme.textTertiary)
    }
  }
}

/// A small green dot and "Spotify", so the card says what it is.
private struct SpotifyBadge: View {
  let size: CGFloat

  var body: some View {
    HStack(spacing: 6) {
      Circle().fill(SpotifyStyle.green).frame(width: size * 0.62, height: size * 0.62)
      Text("Spotify")
        .font(Theme.text(size, weight: .semibold))
        .foregroundStyle(Color.white.opacity(0.6))
    }
  }
}

/// Blurred artwork filling the card behind the player.
private struct SpotifyBackdrop: View {
  @ObservedObject private var spotify = SpotifyController.shared

  var body: some View {
    GeometryReader { geo in
      ZStack {
        if spotify.hasTrack, let image = spotify.backdrop {
          Image(nsImage: image)
            .resizable()
            .interpolation(.medium)
            .aspectRatio(contentMode: .fill)
            .frame(width: geo.size.width, height: geo.size.height)
            .scaleEffect(1.2)   // the blur fades at the image edges
            .clipped()
          LinearGradient(colors: [Color.black.opacity(0.24), Color.black.opacity(0.52)], startPoint: .top, endPoint: .bottom)
          LinearGradient(colors: [Color.black.opacity(0.0), Color.black.opacity(0.16)], startPoint: .leading, endPoint: .trailing)
        } else {
          RadialGradient(colors: [SpotifyStyle.green.opacity(0.10), .clear], center: .topLeading, startRadius: 0,
                         endRadius: max(geo.size.width, 300))
        }
      }
    }
    .allowsHitTesting(false)
  }
}

/// Tapping the cover brings Spotify to the front.
private struct SpotifyArtwork: View {
  let side: CGFloat
  @ObservedObject private var spotify = SpotifyController.shared

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: max(8, side * 0.055), style: .continuous)
    Button { spotify.openSpotify() } label: {
      ZStack {
        if let art = spotify.artwork {
          Image(nsImage: art)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fill)
        } else {
          LinearGradient(colors: [Color.white.opacity(0.13), Color.white.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing)
          Image(systemName: "music.note")
            .font(.system(size: side * 0.3, weight: .semibold))
            .foregroundStyle(Color.white.opacity(0.32))
        }
      }
      .frame(width: side, height: side)
      .clipShape(shape)
      .overlay(shape.strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
      .shadow(color: .black.opacity(0.28), radius: side * 0.05, y: side * 0.02)
      .contentShape(shape)
    }
    .buttonStyle(PressableStyle())
    // The cover settles back while paused.
    .scaleEffect(spotify.state == .paused ? 0.93 : 1)
    .animation(.spring(response: 0.45, dampingFraction: 0.8), value: spotify.state == .paused)
  }
}

private struct SpotifyTitle: View {
  let titleSize: CGFloat
  let artistSize: CGFloat
  let lines: Int
  var alignment: HorizontalAlignment = .leading
  @ObservedObject private var spotify = SpotifyController.shared

  var body: some View {
    let track = spotify.track
    let textAlignment: TextAlignment = alignment == .center ? .center : .leading
    VStack(alignment: alignment, spacing: 4) {
      Text(track?.title.isEmpty == false ? track!.title : "Spotify")
        .font(Theme.text(titleSize, weight: .bold))
        .tracking(-0.3)
        .foregroundStyle(Color.white.opacity(0.97))
        .lineLimit(lines)
        .minimumScaleFactor(0.8)
        .multilineTextAlignment(textAlignment)
      if let artist = track?.artist, !artist.isEmpty {
        Text(artist)
          .font(Theme.text(artistSize, weight: .semibold))
          .foregroundStyle(Color.white.opacity(0.74))
          .lineLimit(1)
      }
    }
    .shadow(color: .black.opacity(0.12), radius: 6, y: 1)
    .fixedSize(horizontal: false, vertical: true)
    .id(track?.key)
    .transition(.opacity.combined(with: .offset(y: 6)))
    .animation(.easeOut(duration: 0.35), value: track?.key)
  }
}

/// Elapsed and remaining time over a thin bar. Ticks once a second, and only while playing.
private struct SpotifyProgress: View {
  @ObservedObject private var spotify = SpotifyController.shared

  var body: some View {
    if spotify.state == .playing {
      TimelineView(.periodic(from: .now, by: 1)) { context in row(spotify.currentPosition(at: context.date)) }
    } else {
      row(spotify.currentPosition())
    }
  }

  private func row(_ position: TimeInterval) -> some View {
    let duration = spotify.track?.duration ?? 0
    let fraction = duration > 0 ? min(max(position / duration, 0), 1) : 0
    return VStack(spacing: 7) {
      GeometryReader { geo in
        ZStack(alignment: .leading) {
          Capsule().fill(Color.white.opacity(0.16))
          Capsule()
            .fill(Color.white.opacity(spotify.state == .playing ? 0.92 : 0.6))
            .frame(width: max(5, geo.size.width * fraction))
        }
        .frame(height: 5)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .local) { location in
          spotify.seek(toFraction: Double(location.x / max(geo.size.width, 1)))
        }
      }
      .frame(height: 18)   // taller than the bar so it is easy to hit
      .padding(.vertical, -6)
      HStack {
        Text(Self.clock(position))
        Spacer()
        if duration > 0 { Text("-" + Self.clock(duration - position)) }
      }
      .font(Theme.number(12.5, weight: .semibold))
      .foregroundStyle(Color.white.opacity(0.52))
    }
    .animation(nil, value: position)
  }

  private static func clock(_ t: TimeInterval) -> String {
    let s = max(0, Int(t.rounded(.down)))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
  }
}

/// Volume of the Spotify app, or of the active Spotify Connect device when the Web API
/// is linked. A touch-friendly slider on 2×1 and 2×2 (drag, or tap a point); − / + and mute
/// on a compact 1×1 that cannot fit a bar. Hidden while Spotify is closed (and no Web API
/// device is available) or Automation is denied. Mute is volume 0: Spotify has no mute property.
private struct SpotifyVolumeControl: View {
  enum Style { case bar, stepper }
  var style: Style
  @ObservedObject private var spotify = SpotifyController.shared
  @ObservedObject private var web = SpotifyWebAPI.shared

  var body: some View {
    if visible {
      Group {
        if style == .bar { bar } else { stepper }
      }
    }
  }

  /// Prefer the Web API when connected, unless the active device cannot set volume and
  /// the local app can.
  private var useWeb: Bool {
    guard web.isConnected else { return false }
    if let device = activeDevice, !device.supportsVolume { return spotify.volumeAvailable == false }
    return true
  }

  private var activeDevice: SpotifyDevice? {
    web.playback?.device ?? web.devices.first(where: \.isActive)
  }

  private var visible: Bool {
    if useWeb { return true }
    return spotify.volumeAvailable
  }

  private var percent: Int {
    if useWeb, let v = activeDevice?.volume { return v }
    return spotify.volume ?? 0
  }

  private var bar: some View {
    HStack(spacing: 10) {
      muteButton(size: 30)
      SpotifyVolumeSlider(percent: percent,
                          onChange: { apply($0, flush: false) },
                          onFlush: { apply($0, flush: true) })
      Text("\(percent)")
        .font(Theme.number(13, weight: .semibold))
        .monospacedDigit()
        .foregroundStyle(Color.white.opacity(0.7))
        .frame(width: 28, alignment: .trailing)
    }
    .frame(maxWidth: .infinity)
  }

  private var stepper: some View {
    HStack(spacing: 8) {
      muteButton(size: 28)
      Spacer(minLength: 0)
      stepButton("minus") { apply(percent - 10, flush: true) }
      Text("\(percent)")
        .font(Theme.number(14, weight: .semibold))
        .monospacedDigit()
        .foregroundStyle(Color.white.opacity(0.8))
        .frame(width: 28, alignment: .center)
      stepButton("plus") { apply(percent + 10, flush: true) }
    }
  }

  private func apply(_ percent: Int, flush: Bool) {
    let value = SpotifyVolume.clamp(percent)
    spotify.noteVolume(value)
    if useWeb {
      web.setVolume(value, flush: flush) {
        if spotify.volumeAvailable { spotify.setVolume(value, flush: true) }
      }
    } else {
      spotify.setVolume(value, flush: flush)
    }
  }

  private func muteButton(size: CGFloat) -> some View {
    let muted = percent == 0
    return Button { apply(spotify.volumeAfterTogglingMute(current: percent), flush: true) } label: {
      Image(systemName: Self.speakerSymbol(volume: percent, muted: muted))
        .font(.system(size: size * 0.46, weight: .semibold))
        .foregroundStyle(Color.white.opacity(muted ? 0.55 : 0.88))
        .frame(width: size, height: size)
        .contentShape(Rectangle().inset(by: -8))
    }
    .buttonStyle(PressableStyle())
    .accessibilityLabel(muted ? tr("음소거 해제", "Unmute") : tr("음소거", "Mute"))
  }

  private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 14, weight: .bold))
        .foregroundStyle(Color.white.opacity(0.88))
        .frame(width: 32, height: 28)
        .background(Capsule().fill(Color.white.opacity(0.12)))
        .contentShape(Capsule().inset(by: -6))
    }
    .buttonStyle(PressableStyle())
  }

  static func speakerSymbol(volume: Int, muted: Bool) -> String {
    guard !muted, volume > 0 else { return "speaker.slash.fill" }
    return volume < 34 ? "speaker.wave.1.fill" : volume < 67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
  }
}

/// A thick bar you can drag or tap on the Edge. A short hold before moving, or Settings →
/// "Horizontal drag presses", is needed for a finger drag (otherwise a sideways move scrolls
/// the dashboard). A tap always sets the level.
private struct SpotifyVolumeSlider: View {
  let percent: Int
  let onChange: (Int) -> Void
  let onFlush: (Int) -> Void
  @State private var dragging: Int?

  var body: some View {
    let shown = dragging ?? percent
    GeometryReader { geo in
      let fraction = SpotifyVolume.fraction(fromPercent: shown)
      ZStack(alignment: .leading) {
        Capsule().fill(Color.white.opacity(0.16))
        Capsule()
          .fill(SpotifyStyle.green)
          .frame(width: max(14, geo.size.width * fraction))
      }
      .frame(height: 10)
      .frame(maxHeight: .infinity)
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { value in
            let p = SpotifyVolume.percent(fromFraction: Double(value.location.x / max(geo.size.width, 1)))
            dragging = p
            onChange(p)
          }
          .onEnded { value in
            let p = SpotifyVolume.percent(fromFraction: Double(value.location.x / max(geo.size.width, 1)))
            dragging = nil
            onFlush(p)
          }
      )
    }
    .frame(height: 28)
    .animation(nil, value: shown)
  }
}

private struct SpotifyTransport: View {
  let main: CGFloat
  @ObservedObject private var spotify = SpotifyController.shared
  @ObservedObject private var web = SpotifyWebAPI.shared

  var body: some View {
    if spotify.automationDenied {
      Button {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
          NSWorkspace.shared.open(url)
        }
      } label: {
        Label(tr("Spotify 제어 권한 켜기", "Allow controlling Spotify"), systemImage: "lock.fill")
          .font(Theme.text(14, weight: .semibold))
          .foregroundStyle(Color.white.opacity(0.85))
          .padding(.horizontal, 16)
          .frame(height: 40)
          .background(Capsule().fill(Color.white.opacity(0.12)))
          .contentShape(Capsule())
      }
      .buttonStyle(PressableStyle())
    } else {
      HStack(spacing: main * (web.isConnected ? 0.36 : 0.5)) {
        if web.isConnected {
          SpotifyModeButton(symbol: "shuffle", size: main * 0.62, on: web.playback?.shuffle ?? false) { web.toggleShuffle() }
        }
        SpotifyTransportButton(symbol: "backward.fill", size: main * 0.8) { spotify.previous() }
        SpotifyTransportButton(symbol: spotify.state == .playing ? "pause.fill" : "play.fill", size: main, primary: true) { spotify.playPause() }
        SpotifyTransportButton(symbol: "forward.fill", size: main * 0.8) { spotify.next() }
        if web.isConnected {
          let mode = web.playback?.repeatMode ?? .off
          SpotifyModeButton(symbol: mode == .track ? "repeat.1" : "repeat", size: main * 0.62, on: mode != .off) { web.cycleRepeat() }
        }
      }
    }
  }
}

private struct SpotifyTransportButton: View {
  let symbol: String
  let size: CGFloat
  var primary = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: size * (primary ? 0.6 : 0.46), weight: .bold))
        .foregroundStyle(Color.white.opacity(primary ? 0.96 : 0.86))
        .shadow(color: .black.opacity(0.12), radius: 4, y: 1)
        .frame(width: size, height: size * 0.66)
        .contentShape(Rectangle().inset(by: -10))
    }
    .buttonStyle(PressableStyle())
  }
}

/// Shuffle and repeat (Web API): green with a dot while on, like Spotify's own buttons.
private struct SpotifyModeButton: View {
  let symbol: String
  let size: CGFloat
  let on: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: size * 0.6, weight: .bold))
        .foregroundStyle(on ? SpotifyStyle.green : Color.white.opacity(0.6))
        .frame(width: size, height: size * 0.9)
        .overlay(alignment: .bottom) {
          Circle().fill(SpotifyStyle.green).frame(width: 4, height: 4).offset(y: 6).opacity(on ? 1 : 0)
        }
        .contentShape(Rectangle().inset(by: -10))
    }
    .buttonStyle(PressableStyle())
  }
}
