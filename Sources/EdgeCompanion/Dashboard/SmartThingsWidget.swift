import AppKit
import EdgeCore
import SwiftUI

/// The house's SmartThings devices as tiles: tap to switch lights and plugs, lock, open or close;
/// drag or tap a dimmer's bar to set its level; − and + for a thermostat's setpoint. Room chips
/// filter the tiles, more tiles than fit turn as pages (swipe on the widget), and scenes run from
/// a column at the side when there is room, or from tiles of their own when there isn't.
/// Unlocking and moving doors or valves ask for a second tap.
struct SmartThingsWidget: View {
  let id: UUID
  let options: WidgetOptions
  @ObservedObject private var service = SmartThingsService.shared
  /// Not the slot's id: while a page slides back in, the widget can be on screen twice for a moment.
  @State private var viewID = UUID()

  var body: some View {
    WidgetCard {
      if service.isConnected {
        if service.loaded {
          SmartThingsBoardView(id: id, options: options, service: service)
        } else {
          SmartThingsMessage(symbol: "house", title: tr("기기를 불러오는 중…", "Loading devices…"), detail: nil, loading: true, opensSettings: false)
        }
      } else {
        SmartThingsMessage(symbol: "house", title: "SmartThings", detail: disconnectedDetail, loading: service.connection == .connecting, opensSettings: true)
      }
    }
    .overlay(alignment: .bottom) {
      if let problem = service.problem, service.isConnected {
        SmartThingsToast(problem: problem)
          .padding(.horizontal, 14)
          .padding(.bottom, 4)
          .transition(.opacity.combined(with: .offset(y: 8)))
      }
    }
    .animation(.easeOut(duration: 0.25), value: service.problem)
    .onAppear { service.show(viewID) }
    .onDisappear { service.hide(viewID) }
  }

  private var disconnectedDetail: String {
    switch service.connection {
    case let .failed(message): return message
    case .waitingForCode: return tr("Mac의 설정 창에서 연결을 마저 진행해 주세요.", "Finish connecting in Settings on the Mac.")
    case .connecting: return tr("연결하는 중…", "Connecting…")
    default: return tr("설정에서 SmartThings 계정을 연결하면 집의 기기를 여기서 켜고 끌 수 있어요.", "Connect your SmartThings account in Settings to control the house from here.")
    }
  }
}

// MARK: - Board

private struct SmartThingsBoardView: View {
  let id: UUID
  let options: WidgetOptions
  @ObservedObject var service: SmartThingsService
  @ObservedObject private var pager = TilePager.shared
  @State private var showRooms = false
  /// Pages of tiles, for swipes on the widget.
  @State private var pageCount = 1

  private static let header: CGFloat = 46
  private static let minTile = CGSize(width: 220, height: 150)
  private static let gap: CGFloat = 12
  private static let dots: CGFloat = 22
  /// The scenes get a column of their own from this width on.
  private static let sceneColumnFrom: CGFloat = 1100
  private static let sceneColumn: CGFloat = 300

  private var location: String? { options.smartThingsLocation.isEmpty ? nil : options.smartThingsLocation }
  private var hidden: Set<String> { Set(options.smartThingsHidden) }

  var body: some View {
    let inLocation = SmartThingsBoard.devices(service.devices, rooms: service.rooms, location: location, room: nil, hidden: hidden)
    let rooms = SmartThingsBoard.rooms(service.rooms, with: inLocation)
    let room = service.selectedRooms[id].flatMap { r in rooms.contains { $0.id == r } ? r : nil }
    let devices = room == nil ? inLocation : inLocation.filter { $0.roomID == room }
    let scenes = options.smartThingsScenes ? service.scenes.filter { location == nil || $0.locationID == nil || $0.locationID == location } : []

    GeometryReader { geo in
      let sideScenes = !scenes.isEmpty && geo.size.width >= Self.sceneColumnFrom
      let items = devices.map(Item.device) + (sideScenes ? [] : scenes.map(Item.scene))
      VStack(alignment: .leading, spacing: 14) {
        header(devices: inLocation, rooms: rooms, room: room, width: geo.size.width)
          .frame(height: Self.header)
        HStack(alignment: .top, spacing: 16) {
          tiles(items, showRoom: room == nil && rooms.count > 1)
          if sideScenes {
            SmartThingsSceneColumn(scenes: scenes, service: service)
              .frame(width: Self.sceneColumn)
          }
        }
        .frame(maxHeight: .infinity)
      }
      .overlay {
        if showRooms {
          roomPicker(rooms, selected: room)
            .transition(.opacity)
        }
      }
      .animation(.easeOut(duration: 0.2), value: showRooms)
    }
    .onChange(of: service.selectedRooms[id]) { _, _ in pager.show(id, page: 0) }
  }

  // MARK: Header

  private func header(devices: [SmartThingsDevice], rooms: [SmartThingsRoom], room: String?, width: CGFloat) -> some View {
    let on = devices.filter { $0.control == .power && $0.isOn == true && !$0.isOffline }.count
    let attention = devices.filter { $0.emphasis == .alert || $0.emphasis == .critical }.count
    return HStack(spacing: 14) {
      Image(systemName: "house.fill")
        .font(.system(size: 22, weight: .semibold))
        .foregroundStyle(Theme.textSecondary)
      Text(title)
        .font(Theme.text(24, weight: .bold))
        .foregroundStyle(Theme.textPrimary)
        .lineLimit(1)
        .layoutPriority(1)
      if width >= 900 {
        HStack(spacing: 8) {
          SmartThingsCount(symbol: "power", value: on, tint: Theme.memory)
          if attention > 0 { SmartThingsCount(symbol: "exclamationmark.triangle.fill", value: attention, tint: Theme.warning) }
        }
      }
      GeometryReader { geo in
        roomChips(rooms, selected: room, width: geo.size.width)
          .frame(width: geo.size.width, height: geo.size.height, alignment: .trailing)
      }
      Button { service.refreshNow() } label: {
        Image(systemName: "arrow.clockwise")
          .font(.system(size: 18, weight: .bold))
          .foregroundStyle(Theme.textSecondary)
          .frame(width: 46, height: 42)
          .background(Capsule().fill(Color.white.opacity(0.07)))
          .contentShape(Capsule())
      }
      .buttonStyle(PressableStyle())
      .accessibilityLabel(tr("새로고침", "Refresh"))
    }
  }

  private var title: String {
    if let location, let name = service.locations.first(where: { $0.id == location })?.name, !name.isEmpty { return name }
    if service.locations.count == 1, let name = service.locations.first?.name, !name.isEmpty { return name }
    return "SmartThings"
  }

  private struct RoomChip: Identifiable {
    let id: String?
    let name: String
  }

  /// "All" and as many rooms as fit; the rest behind a "+n" chip that lists them all.
  private func roomChips(_ rooms: [SmartThingsRoom], selected: String?, width: CGFloat) -> some View {
    let chips = [RoomChip(id: nil, name: tr("전체", "All"))] + rooms.map { RoomChip(id: $0.id, name: $0.name) }
    let fit = Self.chipsThatFit(chips.map(\.name), width: width)
    var shown = Array(chips.prefix(fit.count))
    // Keep the selected room in view even when it falls past the edge.
    if let selected, !shown.contains(where: { $0.id == selected }), let chip = chips.first(where: { $0.id == selected }), shown.count > 1 {
      shown[shown.count - 1] = chip
    }
    let rest = chips.count - shown.count
    return HStack(spacing: 8) {
      ForEach(shown) { chip in
        SmartThingsChip(title: chip.name, selected: chip.id == selected) { select(chip.id) }
      }
      if rest > 0 {
        SmartThingsChip(title: "+\(rest)", selected: false) { showRooms = true }
      }
    }
  }

  /// How many chips fit in `width`, leaving room for a "+n" chip when not all do.
  private static func chipsThatFit(_ titles: [String], width: CGFloat) -> (count: Int, all: Bool) {
    let widths = titles.map(SmartThingsChip.width)
    var used: CGFloat = 0
    for (i, w) in widths.enumerated() {
      let next = used + (i > 0 ? 8 : 0) + w
      let more = i < widths.count - 1 ? 8 + SmartThingsChip.width("+\(widths.count - i - 1)") : 0
      if next + more > width {
        return (max(1, i), false)
      }
      used = next
    }
    return (titles.count, true)
  }

  private func select(_ room: String?) {
    service.selectedRooms[id] = room
    showRooms = false
  }

  private func roomPicker(_ rooms: [SmartThingsRoom], selected: String?) -> some View {
    ZStack(alignment: .topTrailing) {
      Color.black.opacity(0.55)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { showRooms = false }
      VStack(alignment: .leading, spacing: 12) {
        Text(tr("방", "Rooms"))
          .font(Theme.text(15, weight: .semibold))
          .foregroundStyle(Theme.textTertiary)
        SmartThingsChipFlow(spacing: 8) {
          SmartThingsChip(title: tr("전체", "All"), selected: selected == nil) { select(nil) }
          ForEach(rooms) { room in
            SmartThingsChip(title: room.name, selected: room.id == selected) { select(room.id) }
          }
        }
      }
      .padding(18)
      .frame(maxWidth: 720, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
      .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.cardBorder, lineWidth: 1))
      .padding(.top, Self.header + 4)
    }
  }

  // MARK: Tiles

  enum Item: Identifiable, Equatable {
    case device(SmartThingsDevice)
    case scene(SmartThingsScene)
    var id: String {
      switch self {
      case let .device(d): return "d:" + d.id
      case let .scene(s): return "s:" + s.id
      }
    }
  }

  @ViewBuilder
  private func tiles(_ items: [Item], showRoom: Bool) -> some View {
    GeometryReader { geo in
      let full = SmartThingsGrid(size: geo.size, minTile: Self.minTile, gap: Self.gap)
      let paged = full.pages(for: items.count) > 1
      let grid = paged ? SmartThingsGrid(size: CGSize(width: geo.size.width, height: geo.size.height - Self.dots), minTile: Self.minTile, gap: Self.gap) : full
      let pages = grid.pages(for: items.count)
      let current = min(pager.page(of: id), pages - 1)
      let height = geo.size.height - (pages > 1 ? Self.dots : 0)
      let tile = CGSize(width: floor((geo.size.width - Self.gap * CGFloat(grid.columns - 1)) / CGFloat(grid.columns)),
                        height: floor((height - Self.gap * CGFloat(grid.rows - 1)) / CGFloat(grid.rows)))
      ZStack(alignment: .topLeading) {
        if items.isEmpty {
          emptyState.frame(width: geo.size.width, height: geo.size.height)
        } else {
          let slide = Self.slide(pager.direction(of: id))
          ZStack(alignment: .topLeading) {
            page(items, range: grid.range(page: current, count: items.count), grid: grid, tile: tile, showRoom: showRoom)
              .id(current)
              .transition(slide)
          }
          .frame(width: geo.size.width, height: height, alignment: .topLeading)
          .clipped()
        }
        if pages > 1 {
          dotsView(pages: pages, current: current)
            .frame(width: geo.size.width, height: Self.dots)
            .offset(y: geo.size.height - Self.dots + 4)
        }
      }
      .onAppear { pageCount = pages }
      .onChange(of: pages) { _, count in pageCount = count }
    }
    // Swipes anywhere on the widget turn its pages.
    .background(
      GeometryReader { geo in
        Color.clear
          .onAppear { pager.register(id, count: pageCount, frame: geo.frame(in: .global)) }
          .onChange(of: geo.frame(in: .global)) { _, frame in pager.register(id, count: pageCount, frame: frame) }
      }
    )
    .onChange(of: pageCount) { _, count in pager.setCount(id, count: count) }
    .onDisappear { pager.unregister(id) }
  }

  private func page(_ items: [Item], range: Range<Int>, grid: SmartThingsGrid, tile: CGSize, showRoom: Bool) -> some View {
    // Every tile in a row keeps the room its tallest control needs, so the names line up.
    let footers = Dictionary(grouping: range, by: { ($0 - range.lowerBound) / grid.columns })
      .mapValues { row in row.map { Self.footer(items[$0]) }.max() ?? 0 }
    return ZStack(alignment: .topLeading) {
      ForEach(range, id: \.self) { index in
        let slot = index - range.lowerBound
        let column = slot % grid.columns, row = slot / grid.columns
        let footer = footers[row] ?? 0
        Group {
          switch items[index] {
          case let .device(device):
            SmartThingsTile(device: device, roomName: showRoom ? roomName(device) : nil, footer: footer, service: service)
          case let .scene(scene):
            SmartThingsSceneTile(scene: scene, footer: footer, service: service)
          }
        }
        .frame(width: tile.width, height: tile.height)
        .offset(x: CGFloat(column) * (tile.width + Self.gap), y: CGFloat(row) * (tile.height + Self.gap))
      }
    }
  }

  private static func footer(_ item: Item) -> CGFloat {
    if case let .device(device) = item { return SmartThingsTile.control(device).height }
    return 0
  }

  private func roomName(_ device: SmartThingsDevice) -> String? {
    device.roomID.flatMap { r in service.rooms.first { $0.id == r }?.name }
  }

  @ViewBuilder
  private func dotsView(pages: Int, current: Int) -> some View {
    if pages > 12 {
      Text("\(current + 1) / \(pages)")
        .font(Theme.number(13))
        .foregroundStyle(Theme.textSecondary)
    } else {
      dots(pages: pages, current: current)
    }
  }

  private func dots(pages: Int, current: Int) -> some View {
    HStack(spacing: 6) {
      ForEach(0 ..< pages, id: \.self) { i in
        Capsule()
          .fill(i == current ? Theme.textSecondary : Theme.track)
          .frame(width: i == current ? 14 : 6, height: 6)
          .contentShape(Rectangle().inset(by: -8))
          .onTapGesture { pager.select(id, page: i) }
      }
    }
  }

  private var emptyState: some View {
    VStack(spacing: 10) {
      Image(systemName: "square.grid.2x2")
        .font(.system(size: 30, weight: .semibold))
        .foregroundStyle(Theme.textTertiary)
      Text(tr("보여 줄 기기가 없어요", "No devices to show"))
        .font(Theme.text(18, weight: .semibold))
        .foregroundStyle(Theme.textSecondary)
      Text(tr("이 위치에 기기가 없거나, 위젯 설정에서 모두 숨겼어요.", "There are none in this location, or they're all hidden in the widget's settings."))
        .font(Theme.text(14, weight: .medium))
        .foregroundStyle(Theme.textTertiary)
        .multilineTextAlignment(.center)
    }
  }

  private static func slide(_ direction: Int) -> AnyTransition {
    .asymmetric(insertion: .move(edge: direction > 0 ? .trailing : .leading),
                removal: .move(edge: direction > 0 ? .leading : .trailing))
  }
}

// MARK: - Device tile

private struct SmartThingsTile: View {
  let device: SmartThingsDevice
  let roomName: String?
  /// Room kept free at the bottom; at least what this tile's own control needs.
  let footer: CGFloat
  @ObservedObject var service: SmartThingsService

  /// The control drawn over the bottom of a tile.
  enum Control {
    case none, level, setpoint
    var height: CGFloat {
      switch self {
      case .none: return 0
      case .level: return 26
      case .setpoint: return 40
      }
    }
  }

  static func control(_ device: SmartThingsDevice) -> Control {
    guard !device.isOffline else { return .none }
    if device.control == .power, device.level != nil { return .level }
    if device.setpoint?.value != nil { return .setpoint }
    return .none
  }
  /// The action waiting for a second tap, and since when.
  @State private var confirming: SmartThingsAction?

  var body: some View {
    let style = SmartThingsStyle(device)
    let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
    GeometryReader { geo in
      let roomy = geo.size.height >= 168
      ZStack(alignment: .bottom) {
        Button(action: tap) {
          face(style, roomy: roomy)
            .padding(14)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .background(shape.fill(background(style)))
            .overlay(shape.strokeBorder(border(style), lineWidth: confirming == nil ? 1 : 2))
            .contentShape(shape)
        }
        .buttonStyle(PressableStyle())
        .disabled(device.isOffline || device.tapAction == nil)
        switch Self.control(device) {
        case .level:
          SmartThingsLevelBar(level: device.level ?? 0, on: device.isOn == true, tint: style.tint) { level in
            service.perform(.level(level), on: device)
          }
          .padding(.horizontal, 14)
          .padding(.bottom, 8)
        case .setpoint:
          if let setpoint = device.setpoint {
            setpointRow(setpoint)
              .padding(.horizontal, 10)
              .padding(.bottom, 10)
          }
        case .none:
          EmptyView()
        }
      }
    }
    .opacity(device.isOffline ? 0.5 : 1)
    .task(id: confirming) {
      guard confirming != nil else { return }
      try? await Task.sleep(for: .seconds(3))
      confirming = nil
    }
  }

  private func face(_ style: SmartThingsStyle, roomy: Bool) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .top, spacing: 8) {
        Image(systemName: style.symbol)
          .font(.system(size: 21, weight: .semibold))
          .foregroundStyle(style.lit ? style.tint : Theme.textSecondary)
          .frame(width: 44, height: 44)
          .background(Circle().fill(style.lit ? style.tint.opacity(0.18) : Color.white.opacity(0.07)))
        Spacer(minLength: 0)
        if service.busy.contains(device.id) {
          ProgressView().controlSize(.small).padding(.top, 4)
        } else if let battery = device.battery, battery <= 15 {
          Image(systemName: "battery.25")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Theme.warning)
            .padding(.top, 6)
        }
        if let reading = SmartThingsStyle.reading(device) {
          Text(reading)
            .font(Theme.number(device.setpoint == nil ? 26 : 30, weight: .semibold))
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(1)
        }
      }
      Spacer(minLength: 6)
      Text(device.label)
        .font(Theme.text(18, weight: .semibold))
        .foregroundStyle(Theme.textPrimary)
        .lineLimit(roomy && footer < 40 ? 2 : 1)
        .minimumScaleFactor(0.85)
      if let roomName, roomy {
        Text(roomName)
          .font(Theme.text(13, weight: .medium))
          .foregroundStyle(Theme.textTertiary)
          .lineLimit(1)
          .padding(.top, 1)
      }
      Text(confirmText ?? SmartThingsStyle.state(device))
        .font(Theme.text(14.5, weight: .semibold))
        .foregroundStyle(confirming != nil ? Theme.warning : style.lit ? style.tint : Theme.textSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.top, 3)
      // Room for the level bar or the setpoint buttons drawn over the bottom.
      Color.clear.frame(height: max(footer, Self.control(device).height))
    }
  }

  private func setpointRow(_ setpoint: SmartThingsSetpoint) -> some View {
    HStack(spacing: 8) {
      Spacer(minLength: 0)
      stepButton("minus") { service.nudgeSetpoint(device, steps: -1) }
      Text(setpoint.value.map(SmartThingsStyle.degrees) ?? "–")
        .font(Theme.number(18, weight: .semibold))
        .foregroundStyle(Theme.textPrimary)
        .frame(minWidth: 52)
      stepButton("plus") { service.nudgeSetpoint(device, steps: 1) }
    }
  }

  private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 15, weight: .bold))
        .foregroundStyle(Theme.textPrimary)
        .frame(width: 46, height: 36)
        .background(Capsule().fill(Color.white.opacity(0.12)))
        .contentShape(Capsule().inset(by: -4))
    }
    .buttonStyle(PressableStyle())
  }

  private func tap() {
    guard let action = device.tapAction else { return }
    if device.needsConfirmation(action), confirming != action {
      confirming = action
      return
    }
    confirming = nil
    service.perform(action, on: device)
  }

  private var confirmText: String? {
    switch confirming {
    case .lock(false)?: return tr("한 번 더 누르면 열려요", "Tap again to unlock")
    case let .door(open)?: return open ? tr("한 번 더 누르면 열려요", "Tap again to open") : tr("한 번 더 누르면 닫혀요", "Tap again to close")
    case let .valve(open)?: return open ? tr("한 번 더 누르면 열려요", "Tap again to open") : tr("한 번 더 누르면 잠가요", "Tap again to close")
    default: return nil
    }
  }

  private func background(_ style: SmartThingsStyle) -> Color {
    if device.isOffline { return Color.white.opacity(0.03) }
    switch device.emphasis {
    case .on: return style.tint.opacity(0.16)
    case .alert: return Theme.warning.opacity(0.14)
    case .critical: return Theme.critical.opacity(0.22)
    case .off: return Color.white.opacity(0.06)
    }
  }

  private func border(_ style: SmartThingsStyle) -> Color {
    if confirming != nil { return Theme.warning }
    switch device.emphasis {
    case .on: return style.tint.opacity(0.42)
    case .alert: return Theme.warning.opacity(0.45)
    case .critical: return Theme.critical.opacity(0.7)
    case .off: return Theme.cardBorder
    }
  }
}

/// A dimmer's level: tap a point or drag (a short hold first, as for other sliders on the Edge).
/// One command goes out when the finger lifts.
private struct SmartThingsLevelBar: View {
  let level: Int
  let on: Bool
  let tint: Color
  let set: (Int) -> Void
  @State private var dragging: Int?

  var body: some View {
    let shown = dragging ?? level
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(Theme.track)
        if on || dragging != nil {
          Capsule()
            .fill(tint)
            .frame(width: max(10, geo.size.width * CGFloat(shown) / 100))
        }
      }
      .frame(height: 8)
      .frame(maxHeight: .infinity)
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { value in dragging = Self.level(at: value.location.x, width: geo.size.width) }
          .onEnded { value in
            dragging = nil
            set(Self.level(at: value.location.x, width: geo.size.width))
          }
      )
    }
    .frame(height: 26)
    .animation(nil, value: shown)
  }

  /// Whole steps of 5, never below 1 (0 would turn the light off instead).
  static func level(at x: CGFloat, width: CGFloat) -> Int {
    let fraction = min(max(x / max(width, 1), 0), 1)
    return max(1, Int((fraction * 20).rounded()) * 5)
  }
}

// MARK: - Scenes

private struct SmartThingsSceneColumn: View {
  let scenes: [SmartThingsScene]
  @ObservedObject var service: SmartThingsService

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(tr("장면", "Scenes"))
        .font(Theme.text(15, weight: .semibold))
        .foregroundStyle(Theme.textTertiary)
        .padding(.leading, 4)
      ScrollView(.vertical) {
        VStack(spacing: 10) {
          ForEach(scenes) { scene in
            Button { service.run(scene) } label: {
              HStack(spacing: 12) {
                SmartThingsSceneMark(scene: scene, service: service, size: 34)
                Text(scene.name)
                  .font(Theme.text(17, weight: .semibold))
                  .foregroundStyle(Theme.textPrimary)
                  .lineLimit(2)
                  .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
              }
              .padding(.horizontal, 12)
              .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
              .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
              .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(PressableStyle())
          }
        }
        .padding(.bottom, 8)
      }
      .scrollIndicators(.never)
    }
  }
}

private struct SmartThingsSceneTile: View {
  let scene: SmartThingsScene
  let footer: CGFloat
  @ObservedObject var service: SmartThingsService

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
    Button { service.run(scene) } label: {
      VStack(alignment: .leading, spacing: 0) {
        SmartThingsSceneMark(scene: scene, service: service, size: 44)
        Spacer(minLength: 6)
        Text(scene.name)
          .font(Theme.text(18, weight: .semibold))
          .foregroundStyle(Theme.textPrimary)
          .lineLimit(2)
          .multilineTextAlignment(.leading)
        Text(tr("장면 실행", "Run scene"))
          .font(Theme.text(14.5, weight: .semibold))
          .foregroundStyle(Theme.textSecondary)
          .padding(.top, 3)
        Color.clear.frame(height: footer)
      }
      .padding(14)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(shape.fill(Color.white.opacity(0.06)))
      .overlay(shape.strokeBorder(Theme.cardBorder, lineWidth: 1))
      .contentShape(shape)
    }
    .buttonStyle(PressableStyle())
  }
}

/// A sparkle, a spinner while the scene starts, then a tick.
private struct SmartThingsSceneMark: View {
  let scene: SmartThingsScene
  @ObservedObject var service: SmartThingsService
  let size: CGFloat

  var body: some View {
    ZStack {
      Circle().fill(Theme.gpu.opacity(0.18))
      if service.busy.contains(scene.id) {
        ProgressView().controlSize(.small)
      } else {
        Image(systemName: service.ranScene == scene.id ? "checkmark" : "sparkles")
          .font(.system(size: size * 0.44, weight: .bold))
          .foregroundStyle(service.ranScene == scene.id ? Theme.battery : Theme.gpu)
      }
    }
    .frame(width: size, height: size)
  }
}

// MARK: - Pieces

private struct SmartThingsChip: View {
  let title: String
  let selected: Bool
  let action: () -> Void

  private static let font = NSFont(name: "Pretendard-SemiBold", size: 16) ?? .systemFont(ofSize: 16, weight: .semibold)

  var body: some View {
    Button(action: action) {
      Text(title)
        .font(Theme.text(16, weight: .semibold))
        .foregroundStyle(selected ? Theme.background : Theme.textPrimary)
        .lineLimit(1)
        .padding(.horizontal, 16)
        .frame(height: 40)
        .background(Capsule().fill(selected ? Theme.cpu : Color.white.opacity(0.08)))
        .contentShape(Capsule())
    }
    .buttonStyle(PressableStyle())
    .fixedSize()
  }

  static func width(_ title: String) -> CGFloat {
    ceil((title as NSString).size(withAttributes: [.font: font]).width) + 32
  }
}

/// Lays the room chips out in lines, starting a new one when the next chip doesn't fit.
private struct SmartThingsChipFlow: Layout {
  var spacing: CGFloat = 8

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let lines = arrange(subviews, width: proposal.width ?? .infinity)
    return CGSize(width: lines.map(\.frame.maxX).max() ?? 0, height: lines.map(\.frame.maxY).max() ?? 0)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for item in arrange(subviews, width: bounds.width) {
      subviews[item.index].place(at: CGPoint(x: bounds.minX + item.frame.minX, y: bounds.minY + item.frame.minY),
                                 proposal: ProposedViewSize(item.frame.size))
    }
  }

  private func arrange(_ subviews: Subviews, width: CGFloat) -> [(index: Int, frame: CGRect)] {
    var result: [(index: Int, frame: CGRect)] = []
    var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0
    for index in subviews.indices {
      var size = subviews[index].sizeThatFits(.unspecified)
      size.width = min(size.width, width)
      if x > 0, x + size.width > width {
        x = 0
        y += lineHeight + spacing
        lineHeight = 0
      }
      result.append((index, CGRect(origin: CGPoint(x: x, y: y), size: size)))
      x += size.width + spacing
      lineHeight = max(lineHeight, size.height)
    }
    return result
  }
}

private struct SmartThingsCount: View {
  let symbol: String
  let value: Int
  let tint: Color

  var body: some View {
    HStack(spacing: 5) {
      Image(systemName: symbol).font(.system(size: 13, weight: .bold))
      Text("\(value)").font(Theme.number(15, weight: .semibold))
    }
    .foregroundStyle(value > 0 ? tint : Theme.textTertiary)
    .padding(.horizontal, 10)
    .frame(height: 30)
    .background(Capsule().fill((value > 0 ? tint : Color.white).opacity(0.12)))
  }
}

private struct SmartThingsMessage: View {
  let symbol: String
  let title: String
  let detail: String?
  let loading: Bool
  /// Shows a button that opens Settings on the Mac.
  let opensSettings: Bool

  var body: some View {
    VStack(spacing: 12) {
      if loading {
        ProgressView().controlSize(.regular)
      } else {
        Image(systemName: symbol)
          .font(.system(size: 34, weight: .semibold))
          .foregroundStyle(Theme.textSecondary)
      }
      Text(title)
        .font(Theme.text(22, weight: .bold))
        .foregroundStyle(Theme.textPrimary)
      if let detail {
        Text(detail)
          .font(Theme.text(15, weight: .medium))
          .foregroundStyle(Theme.textSecondary)
          .multilineTextAlignment(.center)
          .frame(maxWidth: 520)
      }
      if opensSettings, !loading {
        Button {
          (NSApp.delegate as? AppDelegate)?.showSettings()
        } label: {
          Label(tr("Mac에서 설정 열기", "Open Settings on the Mac"), systemImage: "macwindow")
            .font(Theme.text(15, weight: .semibold))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 18)
            .frame(height: 42)
            .background(Capsule().fill(Color.white.opacity(0.10)))
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .padding(.top, 4)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

/// A short message over the widget; a tap dismisses it and it leaves by itself after a while.
private struct SmartThingsToast: View {
  let problem: SmartThingsAPIError
  @ObservedObject private var service = SmartThingsService.shared

  var body: some View {
    Button { service.problem = nil } label: {
      Text(problem.userMessage)
        .font(Theme.text(14, weight: .semibold))
        .foregroundStyle(Theme.textPrimary)
        .lineLimit(2)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Capsule().fill(Theme.card.opacity(0.95)))
        .overlay(Capsule().strokeBorder(Theme.warning.opacity(0.5), lineWidth: 1))
        .contentShape(Capsule())
    }
    .buttonStyle(PressableStyle())
    .task(id: problem) {
      try? await Task.sleep(for: .seconds(6))
      if service.problem == problem { service.problem = nil }
    }
  }
}

// MARK: - Words and symbols

struct SmartThingsStyle {
  let symbol: String
  let tint: Color
  /// Drawn in its colour (on, locked, open…).
  let lit: Bool

  init(_ d: SmartThingsDevice) {
    let category = d.category.lowercased()
    let lit = !d.isOffline && d.emphasis != .off
    self.lit = lit
    if d.water == "wet" {
      symbol = Self.pick("drop.triangle.fill", "drop.fill")
      tint = Theme.critical
      return
    }
    if d.smoke == "detected" || d.carbonMonoxide == "detected" {
      symbol = Self.pick("smoke.fill", "exclamationmark.triangle.fill")
      tint = Theme.critical
      return
    }
    switch d.control {
    case .lock:
      symbol = d.lockState == "locked" ? "lock.fill" : "lock.open.fill"
      tint = d.lockState == "locked" ? Theme.battery : Theme.warning
    case .door:
      let open = d.doorState != "closed"
      if category.contains("garage") || d.capabilities.contains("garageDoorControl") {
        symbol = Self.pick(open ? "door.garage.open" : "door.garage.closed", "car.fill")
      } else {
        symbol = Self.pick(open ? "door.left.hand.open" : "door.left.hand.closed", "door.left.hand.closed")
      }
      tint = Theme.warning
    case .shade:
      symbol = Self.pick(d.shadeState == "closed" ? "blinds.horizontal.closed" : "blinds.horizontal.open", "rectangle.split.1x2")
      tint = Theme.cpuEfficiency
    case .valve:
      symbol = Self.pick("spigot.fill", "drop.fill")
      tint = Theme.netIn
    case .power:
      let look = Self.powered(category, d)
      symbol = look.0
      tint = look.1
    case .none:
      let look = Self.sensor(category, d)
      symbol = look.0
      tint = look.1
    }
  }

  private static func powered(_ category: String, _ d: SmartThingsDevice) -> (String, Color) {
    let on = d.isOn == true
    if d.setpoint != nil || category.contains("airconditioner") {
      return (pick("air.conditioner.horizontal.fill", "snowflake"), Theme.netIn)
    }
    switch category {
    case let c where c.contains("light"): return (on ? "lightbulb.fill" : "lightbulb", Theme.memory)
    case let c where c.contains("plug") || c.contains("outlet"): return (pick("powerplug.fill", "bolt.fill"), Theme.cpu)
    case let c where c.contains("television") || c.contains("tv"): return ("tv", Theme.gpu)
    case let c where c.contains("speaker") || c.contains("audio"): return ("hifispeaker.fill", Theme.gpu)
    case let c where c.contains("fan"): return (pick("fan.fill", "wind"), Theme.cpu)
    case let c where c.contains("washer"): return (pick("washer.fill", "bubbles.and.sparkles"), Theme.cpuEfficiency)
    case let c where c.contains("dryer"): return (pick("dryer.fill", "wind"), Theme.cpuEfficiency)
    case let c where c.contains("refrigerator"): return (pick("refrigerator.fill", "snowflake"), Theme.netIn)
    case let c where c.contains("camera"): return ("video.fill", Theme.gpu)
    case let c where c.contains("switch"): return (pick(on ? "lightswitch.on" : "lightswitch.off", "switch.2"), Theme.memory)
    default: return (d.level != nil ? (on ? "lightbulb.fill" : "lightbulb") : pick("powerplug.fill", "power"), d.level != nil ? Theme.memory : Theme.cpu)
    }
  }

  private static func sensor(_ category: String, _ d: SmartThingsDevice) -> (String, Color) {
    if d.contact != nil { return (pick(d.contact == "open" ? "door.left.hand.open" : "door.left.hand.closed", "sensor.fill"), Theme.warning) }
    if d.motion != nil { return (pick(d.motion == "active" ? "figure.walk.motion" : "figure.stand", "figure.walk"), Theme.netIn) }
    if d.presence != nil { return (d.presence == "present" ? "person.fill.checkmark" : "person.fill.xmark", Theme.battery) }
    if d.water != nil { return ("drop.fill", Theme.netIn) }
    if d.smoke != nil || d.carbonMonoxide != nil { return (pick("smoke.fill", "flame"), Theme.critical) }
    if d.capabilities.contains("button") { return (pick("button.programmable", "circle.circle"), Theme.cpu) }
    if d.setpoint != nil { return ("thermometer.medium", Theme.heat) }
    if d.temperature != nil { return ("thermometer.medium", Theme.heat) }
    if d.humidity != nil { return (pick("humidity.fill", "drop.fill"), Theme.netIn) }
    if category.contains("hub") { return ("dot.radiowaves.left.and.right", Theme.cpu) }
    return ("sensor.fill", Theme.cpu)
  }

  private static var available: [String: Bool] = [:]

  /// The symbol if this macOS has it, otherwise the fallback.
  static func pick(_ name: String, _ fallback: String) -> String {
    if let known = available[name] { return known ? name : fallback }
    let has = NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
    available[name] = has
    return has ? name : fallback
  }

  /// The figure in the tile's corner: a temperature, or a humidity on its own.
  static func reading(_ d: SmartThingsDevice) -> String? {
    if let t = d.temperature?.number { return degrees(t) }
    if d.control == .none, let h = d.humidity { return "\(Int(h.rounded()))%" }
    return nil
  }

  static func degrees(_ v: Double) -> String {
    abs(v - v.rounded()) < 0.05 ? String(format: "%.0f°", v) : String(format: "%.1f°", v)
  }

  /// One line on the device's state.
  static func state(_ d: SmartThingsDevice) -> String {
    if d.isOffline { return tr("오프라인", "Offline") }
    var parts: [String] = []
    if d.water == "wet" { parts.append(tr("누수 감지!", "Leak detected!")) }
    if d.smoke == "detected" { parts.append(tr("연기 감지!", "Smoke detected!")) }
    if d.carbonMonoxide == "detected" { parts.append(tr("일산화탄소 감지!", "CO detected!")) }
    switch d.control {
    case .power:
      if let on = d.isOn { parts.append(on ? tr("켜짐", "On") : tr("꺼짐", "Off")) }
      if d.isOn == true, let level = d.level { parts.append("\(level)%") }
      if d.setpoint != nil, let mode = d.thermostatMode, d.isOn != false { parts.append(modeText(mode)) }
      if let watts = d.power, watts >= 0.5 { parts.append(String(format: "%.0f W", watts)) }
    case .lock:
      switch d.lockState {
      case "locked": parts.append(tr("잠김", "Locked"))
      case "unlocked", "unlocked with timeout": parts.append(tr("열림", "Unlocked"))
      default: parts.append(tr("알 수 없음", "Unknown"))
      }
    case .door:
      parts.append(motionText(d.doorState))
    case .shade:
      parts.append(d.shadeState == "partially open" ? tr("일부 열림", "Partly open") : motionText(d.shadeState))
    case .valve:
      parts.append(d.valveState == "open" ? tr("열림", "Open") : d.valveState == "closed" ? tr("잠김", "Closed") : tr("알 수 없음", "Unknown"))
    case .none:
      if let c = d.contact { parts.append(c == "open" ? tr("열림", "Open") : tr("닫힘", "Closed")) }
      if let m = d.motion { parts.append(m == "active" ? tr("움직임 있음", "Motion") : tr("움직임 없음", "No motion")) }
      if let p = d.presence { parts.append(p == "present" ? tr("집에 있음", "Home") : tr("외출", "Away")) }
      if d.water == "dry" { parts.append(tr("이상 없음", "Dry")) }
      if d.setpoint != nil {
        switch d.operatingState {
        case "heating": parts.append(tr("난방 중", "Heating"))
        case "cooling": parts.append(tr("냉방 중", "Cooling"))
        default: if let mode = d.thermostatMode { parts.append(modeText(mode)) }
        }
      }
      if d.temperature != nil, let h = d.humidity { parts.append(tr("습도 \(Int(h.rounded()))%", "\(Int(h.rounded()))% humidity")) }
    }
    if parts.isEmpty, let b = d.battery { parts.append(tr("배터리 \(b)%", "Battery \(b)%")) }
    return parts.isEmpty ? "—" : parts.joined(separator: " · ")
  }

  private static func motionText(_ state: String?) -> String {
    switch state {
    case "open": return tr("열림", "Open")
    case "closed": return tr("닫힘", "Closed")
    case "opening": return tr("여는 중", "Opening")
    case "closing": return tr("닫는 중", "Closing")
    default: return tr("알 수 없음", "Unknown")
    }
  }

  private static func modeText(_ mode: String) -> String {
    switch mode.lowercased() {
    case "heat": return tr("난방", "Heat")
    case "cool": return tr("냉방", "Cool")
    case "auto": return tr("자동", "Auto")
    case "off": return tr("꺼짐", "Off")
    case "dry": return tr("제습", "Dry")
    case "wind", "fanonly", "fan": return tr("송풍", "Fan")
    case "emergency heat", "emergencyheat": return tr("비상 난방", "Emergency heat")
    default: return mode.capitalized
    }
  }
}
