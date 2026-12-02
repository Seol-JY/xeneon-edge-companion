import AppKit
import EdgeCore
import SwiftUI

/// The Spotify devices and library sheet, laid over the whole dashboard so lists get the Edge's
/// full width. Large tiles and buttons for single-finger taps; lists scroll vertically so a
/// drag never turns the dashboard page.
struct SpotifyOverlay: View {
  @ObservedObject private var web = SpotifyWebAPI.shared

  var body: some View {
    ZStack {
      if let panel = web.panel {
        Color.black.opacity(0.55)
          .contentShape(Rectangle())
          .onTapGesture { close() }
          .transition(.opacity)
        SpotifySheet(panel: panel)
          .padding(Theme.padding)
          .transition(.opacity.combined(with: .offset(y: 40)))
      }
    }
    .animation(.spring(response: 0.38, dampingFraction: 0.86), value: web.panel)
    .allowsHitTesting(web.panel != nil)
  }

  private func close() { web.panel = nil }
}

private struct SpotifySheet: View {
  let panel: SpotifyWebAPI.Panel
  @ObservedObject private var web = SpotifyWebAPI.shared

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      header
      if let problem = web.problem { ProblemBanner(problem: problem) }
      Group {
        switch panel {
        case .devices: DevicesPane()
        case let .library(section): LibraryPane(section: section)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    .padding(20)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.card))
    .overlay(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).strokeBorder(Theme.cardBorder, lineWidth: 1))
    .shadow(color: .black.opacity(0.4), radius: 24, y: 8)
  }

  private var header: some View {
    HStack(spacing: 12) {
      HStack(spacing: 8) {
        Circle().fill(SpotifyStyle.green).frame(width: 12, height: 12)
        Text("Spotify").font(Theme.text(20, weight: .bold)).foregroundStyle(Theme.textPrimary)
      }
      .padding(.trailing, 18)
      ForEach(SpotifyLibrarySection.allCases) { section in
        tab(section.title, symbol: section.symbol, selected: panel == .library(section)) { web.panel = .library(section) }
      }
      tab(tr("기기", "Devices"), symbol: "hifispeaker.2.fill", selected: panel == .devices) { web.panel = .devices }
      Spacer()
      SheetRoundButton(symbol: "arrow.clockwise") {
        switch panel {
        case .devices: web.refreshDevices()
        case let .library(section): web.reloadLibrary(section)
        }
      }
      SheetRoundButton(symbol: "xmark") { web.panel = nil }
    }
  }

  private func tab(_ title: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Label(title, systemImage: symbol)
        .font(Theme.text(17, weight: .semibold))
        .foregroundStyle(selected ? Color.black.opacity(0.9) : Theme.textPrimary)
        .padding(.horizontal, 22)
        .frame(height: 56)
        .background(Capsule().fill(selected ? SpotifyStyle.green : Color.white.opacity(0.07)))
        .contentShape(Capsule())
    }
    .buttonStyle(PressableStyle())
  }
}

private struct SheetRoundButton: View {
  let symbol: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 22, weight: .bold))
        .foregroundStyle(Theme.textPrimary)
        .frame(width: 56, height: 56)
        .background(Circle().fill(Color.white.opacity(0.08)))
        .contentShape(Circle())
    }
    .buttonStyle(PressableStyle())
  }
}

private struct ProblemBanner: View {
  let problem: SpotifyAPIError
  @ObservedObject private var web = SpotifyWebAPI.shared

  var body: some View {
    HStack(spacing: 14) {
      Image(systemName: icon).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.warning)
      Text(problem.userMessage).font(Theme.text(17, weight: .semibold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
      Spacer()
      if problem == .noActiveDevice, web.panel != .devices {
        Button { web.panel = .devices } label: {
          Text(tr("기기 고르기", "Choose device"))
            .font(Theme.text(16, weight: .semibold)).foregroundStyle(Color.black.opacity(0.9))
            .padding(.horizontal, 20).frame(height: 46)
            .background(Capsule().fill(SpotifyStyle.green))
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
      }
      Button { web.problem = nil } label: {
        Image(systemName: "xmark").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.textSecondary)
          .frame(width: 46, height: 46).contentShape(Rectangle())
      }
      .buttonStyle(PressableStyle())
    }
    .padding(.horizontal, 18)
    .frame(height: 60)
    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.warning.opacity(0.12)))
  }

  private var icon: String {
    switch problem {
    case .offline: return "wifi.slash"
    case .premiumRequired: return "crown.fill"
    case .noActiveDevice: return "hifispeaker.2"
    case .rateLimited: return "hourglass"
    default: return "exclamationmark.triangle.fill"
    }
  }
}

// MARK: - Library

private struct LibraryPane: View {
  let section: SpotifyLibrarySection
  @ObservedObject private var web = SpotifyWebAPI.shared

  var body: some View {
    let list = web.library[section] ?? SpotifyWebAPI.LibraryList()
    Group {
      if list.items.isEmpty {
        VStack(spacing: 12) {
          if list.loading || !list.loaded {
            ProgressView().controlSize(.large)
          } else {
            Image(systemName: section.symbol).font(.system(size: 40, weight: .semibold)).foregroundStyle(Theme.textTertiary)
            Text(tr("비어 있어요", "Nothing here yet")).font(Theme.text(18, weight: .semibold)).foregroundStyle(Theme.textSecondary)
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollView(.vertical, showsIndicators: true) {
          LazyVGrid(columns: [GridItem(.adaptive(minimum: 196, maximum: 240), spacing: 16)], alignment: .leading, spacing: 16) {
            ForEach(list.items) { item in
              LibraryTile(item: item) { web.play(item, in: section) }
                .onAppear { if item.id == list.items.last?.id { web.loadLibrary(section, more: true) } }
            }
            if list.next != nil {
              Button { web.loadLibrary(section, more: true) } label: {
                VStack(spacing: 10) {
                  if list.loading { ProgressView() } else { Image(systemName: "ellipsis").font(.system(size: 28, weight: .bold)) }
                  Text(tr("더 보기", "Load more")).font(Theme.text(16, weight: .semibold))
                }
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity).frame(height: 196)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.05)))
                .contentShape(Rectangle())
              }
              .buttonStyle(PressableStyle())
            }
          }
          .padding(.bottom, 8)
        }
      }
    }
    .onAppear { web.loadLibrary(section) }
    .onChange(of: section) { _, s in web.loadLibrary(s) }
  }
}

private struct LibraryTile: View {
  let item: SpotifyLibraryItem
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 8) {
        Cover(url: item.imageURL, symbol: item.isTrack ? "music.note" : "music.note.list")
          .aspectRatio(1, contentMode: .fit)
          .overlay(alignment: .bottomTrailing) {
            Image(systemName: "play.fill")
              .font(.system(size: 18, weight: .bold)).foregroundStyle(Color.black.opacity(0.9))
              .frame(width: 44, height: 44).background(Circle().fill(SpotifyStyle.green))
              .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
              .padding(10)
          }
        Text(item.title).font(Theme.text(16, weight: .semibold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
        Text(item.subtitle).font(Theme.text(13.5, weight: .medium)).foregroundStyle(Theme.textSecondary).lineLimit(1)
      }
      .padding(10)
      .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.04)))
      .contentShape(Rectangle())
    }
    .buttonStyle(PressableStyle())
  }
}

private struct Cover: View {
  let url: URL?
  let symbol: String

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
    ZStack {
      LinearGradient(colors: [Color.white.opacity(0.12), Color.white.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing)
      if let url {
        AsyncImage(url: url) { phase in
          if let image = phase.image { image.resizable().interpolation(.high).aspectRatio(contentMode: .fill) }
          else { placeholder }
        }
      } else {
        placeholder
      }
    }
    .clipShape(shape)
  }

  private var placeholder: some View {
    Image(systemName: symbol).font(.system(size: 34, weight: .semibold)).foregroundStyle(Color.white.opacity(0.3))
  }
}

// MARK: - Devices

private struct DevicesPane: View {
  @ObservedObject private var web = SpotifyWebAPI.shared

  var body: some View {
    HStack(alignment: .top, spacing: 20) {
      Group {
        if web.devices.isEmpty {
          VStack(spacing: 12) {
            if web.devicesLoading {
              ProgressView().controlSize(.large)
            } else {
              Image(systemName: "hifispeaker.2").font(.system(size: 40, weight: .semibold)).foregroundStyle(Theme.textTertiary)
              Text(tr("기기가 없어요. 휴대폰이나 Mac에서 Spotify를 열어 주세요.", "No devices. Open Spotify on a phone, speaker or this Mac."))
                .font(Theme.text(18, weight: .semibold)).foregroundStyle(Theme.textSecondary)
            }
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          ScrollView(.vertical) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 320), spacing: 16)], alignment: .leading, spacing: 16) {
              ForEach(web.devices) { device in DeviceTile(device: device) { web.transfer(to: device) } }
            }
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      if let active = web.devices.first(where: \.isActive), active.supportsVolume {
        VolumePane(device: active).frame(width: 520)
      }
    }
    .onAppear { web.refreshDevices() }
  }
}

private struct DeviceTile: View {
  let device: SpotifyDevice
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Image(systemName: SpotifyDeviceIcon.symbol(for: device.type))
            .font(.system(size: 38, weight: .semibold))
            .foregroundStyle(device.isActive ? SpotifyStyle.green : Theme.textPrimary)
          Spacer()
          if device.isActive {
            Image(systemName: "speaker.wave.2.fill").font(.system(size: 20, weight: .bold)).foregroundStyle(SpotifyStyle.green)
          }
        }
        Spacer(minLength: 0)
        Text(device.name).font(Theme.text(19, weight: .bold)).foregroundStyle(Theme.textPrimary).lineLimit(2)
        Text(device.isActive ? tr("지금 재생 중", "Playing here") : device.isRestricted ? tr("제어할 수 없음", "Can't be controlled") : SpotifyDeviceIcon.label(for: device.type))
          .font(Theme.text(14.5, weight: .semibold))
          .foregroundStyle(device.isActive ? SpotifyStyle.green : Theme.textSecondary)
      }
      .padding(20)
      .frame(height: 190)
      .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(device.isActive ? 0.09 : 0.05)))
      .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(device.isActive ? SpotifyStyle.green : .clear, lineWidth: 2))
      .contentShape(Rectangle())
      .opacity(device.isSelectable ? 1 : 0.45)
    }
    .buttonStyle(PressableStyle())
    .disabled(!device.isSelectable)
  }
}

/// Volume for the active device: big − and + buttons and a bar you tap to set.
private struct VolumePane: View {
  let device: SpotifyDevice
  @ObservedObject private var web = SpotifyWebAPI.shared

  var body: some View {
    let volume = device.volume ?? 0
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Text(tr("볼륨", "Volume")).font(Theme.text(18, weight: .bold)).foregroundStyle(Theme.textPrimary)
        Spacer()
        Text("\(volume)%").font(Theme.number(22, weight: .bold)).foregroundStyle(Theme.textPrimary)
      }
      Text(device.name).font(Theme.text(14.5, weight: .medium)).foregroundStyle(Theme.textSecondary).lineLimit(1)
      GeometryReader { geo in
        ZStack(alignment: .leading) {
          Capsule().fill(Color.white.opacity(0.12))
          Capsule().fill(SpotifyStyle.green).frame(width: max(14, geo.size.width * CGFloat(volume) / 100))
        }
        .frame(height: 14)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .local) { p in web.setVolume(Int((p.x / max(geo.size.width, 1) * 100).rounded())) }
      }
      .frame(height: 56)
      HStack(spacing: 16) {
        step("speaker.fill", -10, volume)
        step("speaker.wave.3.fill", 10, volume)
      }
      Spacer(minLength: 0)
    }
    .padding(22)
    .frame(maxHeight: .infinity, alignment: .top)
    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.05)))
  }

  private func step(_ symbol: String, _ delta: Int, _ volume: Int) -> some View {
    Button { web.setVolume(volume + delta, flush: true) } label: {
      Label(delta < 0 ? "−10" : "+10", systemImage: symbol)
        .font(Theme.text(18, weight: .semibold))
        .foregroundStyle(Theme.textPrimary)
        .frame(maxWidth: .infinity).frame(height: 64)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.08)))
        .contentShape(Rectangle())
    }
    .buttonStyle(PressableStyle())
  }
}

enum SpotifyDeviceIcon {
  static func symbol(for type: String) -> String {
    switch type.lowercased() {
    case "computer": return "laptopcomputer"
    case "smartphone": return "iphone"
    case "tablet": return "ipad"
    case "speaker": return "hifispeaker.fill"
    case "tv": return "tv"
    case "avr", "audiodongle": return "hifireceiver"
    case "stb": return "tv.and.mediabox"
    case "castaudio": return "airplayaudio"
    case "castvideo": return "airplayvideo"
    case "gameconsole": return "gamecontroller.fill"
    case "automobile": return "car.fill"
    case "smartwatch": return "applewatch"
    default: return "hifispeaker.2.fill"
    }
  }

  static func label(for type: String) -> String {
    switch type.lowercased() {
    case "computer": return tr("컴퓨터", "Computer")
    case "smartphone": return tr("휴대폰", "Phone")
    case "tablet": return tr("태블릿", "Tablet")
    case "speaker": return tr("스피커", "Speaker")
    case "tv": return "TV"
    case "castaudio", "castvideo": return "Cast"
    case "gameconsole": return tr("게임기", "Game console")
    case "automobile": return tr("자동차", "Car")
    default: return type
    }
  }
}

extension SpotifyLibrarySection {
  var title: String {
    switch self {
    case .playlists: return tr("플레이리스트", "Playlists")
    case .albums: return tr("앨범", "Albums")
    case .liked: return tr("좋아요 표시한 곡", "Liked Songs")
    case .recent: return tr("최근 재생", "Recently played")
    }
  }

  var symbol: String {
    switch self {
    case .playlists: return "music.note.list"
    case .albums: return "square.stack.fill"
    case .liked: return "heart.fill"
    case .recent: return "clock.arrow.circlepath"
    }
  }
}
