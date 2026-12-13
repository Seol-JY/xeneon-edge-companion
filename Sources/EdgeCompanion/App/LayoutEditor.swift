import EdgeCore
import SwiftUI
import UniformTypeIdentifiers

/// The widget a hold on the Edge asked to see the settings of; the Settings window turns to it.
final class SettingsFocus: ObservableObject {
  static let shared = SettingsFocus()
  @Published var widget: UUID?
}

/// The dashboard's pages as a scaled picture of the Edge: 7 columns by 2 rows. A click on a widget
/// selects it, a drag moves it to other cells, and a click on a free cell adds a widget there.
struct LayoutEditor: View {
  @ObservedObject var store: SettingsStore
  @Binding var pageIndex: Int
  @Binding var selected: UUID?
  @GestureState private var drag: TileDrag?
  @State private var adding: AddRequest?

  private struct TileDrag: Equatable {
    let id: UUID
    var translation: CGSize
  }

  /// A widget is being chosen for a cell, or for wherever there is room.
  private struct AddRequest: Identifiable {
    let id = UUID()
    var spot: GridSpot?
  }

  /// The page without its padding, as on the Edge.
  private static let page = CGSize(width: 2536, height: 692)

  private var pages: [DashboardPage] { store.settings.pages }
  private var page: DashboardPage? { pages.indices.contains(pageIndex) ? pages[pageIndex] : nil }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        PageTabs(pages: pages.map(\.id), selection: $pageIndex) { store.settings.reorderPage($0, to: $1) }
        Button { addPage() } label: { Image(systemName: "plus") }
          .help(tr("페이지 추가", "Add page"))
        Button { removePage() } label: { Image(systemName: "trash") }
          .disabled(pages.count <= 1)
          .help(tr("이 페이지 삭제", "Delete this page"))
      }

      preview
        .aspectRatio((Self.page.width + 24) / (Self.page.height + 24), contentMode: .fit)

      HStack {
        Button(tr("위젯 추가…", "Add widget…")) { adding = AddRequest() }
          .disabled((page?.freeCells ?? 0) == 0)
        Spacer()
        if let page {
          let total = EdgeGrid.columns * EdgeGrid.rows
          Text(tr("\(total)칸 중 \(total - page.freeCells)칸 사용", "\(total - page.freeCells) of \(total) cells used"))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
      Text(tr("위젯을 누르면 아래에 그 위젯의 설정이 나와요. 끌어서 옮기고, 빈 칸을 눌러 그 자리에 추가해요.",
              "Click a widget to see its settings below. Drag it to move it, and click a free cell to add one there."))
        .font(.caption).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .onChange(of: pages.count) { _, count in pageIndex = min(pageIndex, max(count - 1, 0)) }
    // Removing a media widget frees its copied file.
    .onChange(of: pages) { _, _ in MediaLibrary.prune() }
    .sheet(item: $adding) { request in
      WidgetPicker(pages: pages, pageIndex: pageIndex, spot: request.spot) { kind in
        add(kind, at: request.spot)
        adding = nil
      } cancel: {
        adding = nil
      }
    }
  }

  // MARK: Preview

  private var preview: some View {
    GeometryReader { geo in
      let scale = geo.size.width / (Self.page.width + 24)
      let inset = 12 * scale
      let cells = EdgeGrid.Cells(in: CGSize(width: Self.page.width * scale, height: Self.page.height * scale), gap: Theme.gap * scale)
      ZStack(alignment: .topLeading) {
        RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.85))
        if let page {
          let placements = page.placements
          let moved = drag.flatMap { target(of: $0, in: page, placements, cells) }
          // While a tile is dragged, the others show where they would end up.
          let shown = moved?.result ?? placements
          ForEach(freeSpots(shown), id: \.self) { spot in
            freeCell(spot).frame(cells.frame(spot, .small), inset: inset)
          }
          if let drag, let moved {
            RoundedRectangle(cornerRadius: 6)
              .strokeBorder(moved.result == nil ? Color.red : Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
              .frame(cells.frame(moved.spot, size(of: drag.id, in: page)), inset: inset)
          }
          ForEach(shown, id: \.index) { p in
            let slot = page.slots[p.index]
            let dragged = drag?.id == slot.id
            // The dragged tile follows the pointer from where it was.
            let frame = dragged ? cells.frame(placements.first { $0.index == p.index }?.spot ?? p.spot, p.size) : cells.frame(p.spot, p.size)
            tile(slot)
              .frame(frame, inset: inset)
              .offset(dragged ? drag?.translation ?? .zero : .zero)
              .opacity(dragged ? 0.8 : 1)
              .zIndex(dragged ? 1 : 0)
              .gesture(DragGesture(minimumDistance: 4)
                .updating($drag) { value, state, _ in state = TileDrag(id: slot.id, translation: value.translation) }
                .onEnded { value in
                  guard let end = target(of: TileDrag(id: slot.id, translation: value.translation), in: page, placements, cells), end.result != nil else { return }
                  updatePage { $0.move(slot.id, to: end.spot) }
                  selected = slot.id
                })
          }
          .animation(.easeOut(duration: 0.15), value: shown.map(\.spot))
        }
      }
    }
  }

  /// Where a dragged tile would land, and the page's arrangement if it did; nil result when the
  /// widgets in the way have nowhere to go.
  private func target(of drag: TileDrag, in page: DashboardPage, _ placements: [EdgeGrid.Placement], _ cells: EdgeGrid.Cells)
    -> (spot: GridSpot, result: [EdgeGrid.Placement]?)? {
    guard let index = page.slots.firstIndex(where: { $0.id == drag.id }), let current = placements.first(where: { $0.index == index }) else { return nil }
    let origin = cells.frame(current.spot, current.size).origin
    let spot = cells.spot(nearest: CGPoint(x: origin.x + drag.translation.width, y: origin.y + drag.translation.height), for: current.size)
    return (spot, EdgeGrid.moving(index, of: placements, to: spot))
  }

  private func size(of id: UUID, in page: DashboardPage) -> WidgetSize {
    page.slots.first { $0.id == id }?.size ?? .small
  }

  private func freeSpots(_ placements: [EdgeGrid.Placement]) -> [GridSpot] {
    EdgeGrid.spots(for: .small).filter { EdgeGrid.firstFree(.small, among: placements, near: $0) == $0 }
  }

  private func freeCell(_ spot: GridSpot) -> some View {
    Button { adding = AddRequest(spot: spot) } label: {
      RoundedRectangle(cornerRadius: 6)
        .strokeBorder(Color.white.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        .overlay(Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.white.opacity(0.35)))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(tr("여기에 위젯 추가", "Add a widget here"))
  }

  private func tile(_ slot: WidgetSlot) -> some View {
    let isSelected = slot.id == selected
    return VStack(spacing: 4) {
      Image(systemName: slot.kind.symbol).font(.system(size: 14, weight: .semibold))
      Text(slot.kind.title).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
    }
    .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.8))
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? Color.accentColor.opacity(0.55) : Color(white: 0.24)))
    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 1.5))
    .contentShape(Rectangle())
    .onTapGesture { selected = isSelected ? nil : slot.id }
  }

  // MARK: Edits

  private func updatePage(_ change: (inout DashboardPage) -> Void) {
    guard pages.indices.contains(pageIndex) else { return }
    var all = store.settings.pages
    change(&all[pageIndex])
    store.settings.pages = all
  }

  private func add(_ kind: WidgetKind, at spot: GridSpot?) {
    guard let page else { return }
    var slot = store.settings.newSlot(kind)
    // Its usual size where that fits, its smallest where it doesn't.
    if page.placements(adding: slot.size, at: spot) == nil { slot.size = kind.minimumSize }
    var added = false
    updatePage { added = $0.add(slot, at: spot) }
    if added { selected = slot.id }
  }

  private func addPage() {
    store.settings.pages.append(DashboardPage(slots: []))
    pageIndex = store.settings.pages.count - 1
    selected = nil
  }

  private func removePage() {
    guard pages.count > 1 else { return }
    var all = store.settings.pages
    all.remove(at: pageIndex)
    store.settings.pages = all
    pageIndex = max(0, pageIndex - 1)
    selected = nil
  }
}

private extension View {
  /// An exact frame inside the preview, which is inset like the Edge's page.
  func frame(_ rect: CGRect, inset: CGFloat) -> some View {
    frame(width: rect.width, height: rect.height).offset(x: inset + rect.minX, y: inset + rect.minY)
  }
}

// MARK: - Inspector

/// Everything about the selected widget in one place: its size and page, then its own settings.
struct WidgetInspector: View {
  @ObservedObject var store: SettingsStore
  let slot: WidgetSlot
  @Binding var pageIndex: Int
  @Binding var selected: UUID?
  /// Shows a pane with account-wide settings, such as the Discord link.
  let open: (SettingsPane) -> Void
  @State private var albumSlot: WidgetSlot?

  private var pages: [DashboardPage] { store.settings.pages }
  private var page: DashboardPage? { pages.indices.contains(pageIndex) ? pages[pageIndex] : nil }

  var body: some View {
    Section {
      LabeledContent(tr("크기", "Size")) {
        HStack(spacing: 6) {
          Text(tr("가로", "Width")).foregroundStyle(.secondary)
          step("minus", to: WidgetSize(columns: slot.size.columns - 1, rows: slot.size.rows), enabled: slot.size.columns > 1)
          Text("\(slot.size.columns)").monospacedDigit().frame(width: 16)
          step("plus", to: WidgetSize(columns: slot.size.columns + 1, rows: slot.size.rows), enabled: slot.size.columns < EdgeGrid.columns)
          Text(tr("세로", "Height")).foregroundStyle(.secondary).padding(.leading, 12)
          step("minus", to: WidgetSize(columns: slot.size.columns, rows: slot.size.rows - 1), enabled: slot.size.rows > 1)
          Text("\(slot.size.rows)").monospacedDigit().frame(width: 16)
          step("plus", to: WidgetSize(columns: slot.size.columns, rows: slot.size.rows + 1), enabled: slot.size.rows < EdgeGrid.rows)
        }
      }
      if pages.count > 1 {
        LabeledContent(tr("페이지", "Page")) {
          Menu(tr("\(pageIndex + 1)페이지", "Page \(pageIndex + 1)")) {
            ForEach(pages.indices, id: \.self) { i in
              if i != pageIndex {
                Button(tr("\(i + 1)페이지로 옮기기", "Move to page \(i + 1)")) { moveToPage(i) }
                  .disabled(pages[i].placements(adding: slot.size) == nil)
              }
            }
          }
          .fixedSize()
        }
      }
      LabeledContent(tr("대시보드에서 빼기", "Take off the dashboard")) {
        Button(role: .destructive) { remove() } label: { Image(systemName: "trash") }
      }
    } header: {
      Label(slot.kind.title, systemImage: slot.kind.symbol)
    }

    switch slot.kind {
    case .clock:
      ClockSection(options: option(\.clock, default: ClockOptions()), place: option(\.place))
    case .weather:
      WeatherSection(place: option(\.place), source: option(\.weatherSource, default: .auto))
    case .launcher:
      LauncherSection(items: option(\.launcherItems, default: LauncherItem.defaults))
    case .calendar: CalendarSection(store: store)
    case .web: WebPageSection(store: store)
    case .terminal: TerminalSection(store: store)
    case .media:
      Section(tr("사진·영상", "Photo & video")) { mediaControls(slot) }
        .sheet(item: $albumSlot) { PhotoAlbumPicker(slotID: $0.id) }
    case .discord: link(.discord, tr("Discord 연결", "Discord link"), tr("채널, 참여자, 음소거는 Discord를 연결하면 쓸 수 있어요.", "The channel, members and mute controls need Discord linked."))
    case .aiUsage: link(.usage, tr("사용량 연결", "Usage connections"), tr("Claude Code와 Codex 연결 상태를 봐요.", "See how Claude Code and Codex are connected."))
    default: EmptyView()
    }
  }

  private func step(_ symbol: String, to size: WidgetSize, enabled: Bool) -> some View {
    Button { update { $0.resize(slot.id, to: size) } } label: { Image(systemName: symbol).frame(width: 12, height: 14) }
      .disabled(!enabled || page?.placements(resizing: slot.id, to: size) == nil)
  }

  private func link(_ pane: SettingsPane, _ title: String, _ detail: String) -> some View {
    Section {
      LabeledContent {
        Button(tr("열기", "Open")) { open(pane) }
      } label: {
        SettingLabel(title, detail)
      }
    }
  }

  /// One of this widget's own options; setting it to the default stores it all the same, so the
  /// widget stops following anything else.
  private func option<T>(_ path: WritableKeyPath<WidgetOptions, T?>, default value: T) -> Binding<T> {
    Binding(
      get: { store.settings.slot(slot.id)?.options[keyPath: path] ?? value },
      set: { new in store.settings.updateSlot(slot.id) { $0.options[keyPath: path] = new } })
  }

  private func option<T>(_ path: WritableKeyPath<WidgetOptions, T?>) -> Binding<T?> {
    Binding(
      get: { store.settings.slot(slot.id)?.options[keyPath: path] },
      set: { new in store.settings.updateSlot(slot.id) { $0.options[keyPath: path] = new } })
  }

  private func update(_ change: (inout DashboardPage) -> Void) {
    guard pages.indices.contains(pageIndex) else { return }
    var all = store.settings.pages
    change(&all[pageIndex])
    store.settings.pages = all
  }

  private func remove() {
    update { $0.slots.removeAll { $0.id == slot.id } }
    selected = nil
  }

  private func moveToPage(_ target: Int) {
    var all = store.settings.pages
    guard all.indices.contains(pageIndex), all.indices.contains(target),
          let i = all[pageIndex].slots.firstIndex(where: { $0.id == slot.id }) else { return }
    var moved = all[pageIndex].slots.remove(at: i)
    // The same cells there if they are free, the nearest free ones if not.
    let spot = moved.spot
    moved.spot = nil
    guard all[target].add(moved, at: spot) else { return }
    store.settings.pages = all
    pageIndex = target
  }

  private func mediaControls(_ slot: WidgetSlot) -> some View {
    let key = slot.id.uuidString
    let item = store.settings.mediaItems[key]
    let album = store.settings.photoAlbums[key]
    return VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 10) {
        Image(systemName: album == nil ? "photo" : "photo.stack").foregroundStyle(.secondary)
        Text(album?.title ?? item?.originalName ?? tr("파일 없음", "No file")).lineLimit(1).truncationMode(.middle)
        Button(tr("파일 선택…", "Choose file…")) { MediaLibrary.choose(for: slot.id) }.fixedSize()
        Button(tr("사진 앨범…", "Photos album…")) { albumSlot = slot }.fixedSize()
        if album != nil, let item {
          Button(tr("파일로 돌아가기", "Back to file")) { MediaLibrary.showFile(for: slot.id) }
            .fixedSize()
            .help(item.originalName)
        }
        if item != nil || album != nil {
          Picker(tr("맞춤", "Fit"), selection: Binding(
            get: { store.settings.photoAlbums[key]?.fill ?? store.settings.mediaItems[key]?.fill ?? true },
            set: {
              store.settings.photoAlbums[key]?.fill = $0
              store.settings.mediaItems[key]?.fill = $0
            })) {
            Text(tr("채우기", "Fill")).tag(true)
            Text(tr("맞추기", "Fit")).tag(false)
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          .frame(width: 140)
        }
        Spacer()
      }
      if let album { slideshowControls(key, album) }
    }
  }

  private func slideshowControls(_ key: String, _ album: PhotoAlbumItem) -> some View {
    HStack(spacing: 10) {
      // The label is drawn separately: a grouped Form spreads a control's own label across the row.
      Text(tr("사진 전환", "Change every"))
      Picker(tr("사진 전환", "Change every"), selection: Binding(
        get: { album.interval },
        set: { store.settings.photoAlbums[key]?.interval = $0 })) {
        ForEach(PhotoAlbumItem.intervals, id: \.self) { Text(Self.intervalTitle($0)).tag($0) }
      }
      .labelsHidden()
      .fixedSize()
      Toggle(tr("무작위 순서", "Shuffle"), isOn: Binding(
        get: { album.shuffle },
        set: { store.settings.photoAlbums[key]?.shuffle = $0 }))
        .toggleStyle(.checkbox)
        .fixedSize()
      Spacer()
    }
  }

  private static func intervalTitle(_ seconds: Double) -> String {
    let s = Int(seconds)
    if s < 60 { return tr("\(s)초", "\(s) seconds") }
    if s == 60 { return tr("1분", "1 minute") }
    if s < 3600 { return tr("\(s / 60)분", "\(s / 60) minutes") }
    return tr("1시간", "1 hour")
  }
}

// MARK: - Adding

/// The widgets by family, each saying where it already is.
struct WidgetPicker: View {
  let pages: [DashboardPage]
  let pageIndex: Int
  let spot: GridSpot?
  let choose: (WidgetKind) -> Void
  let cancel: () -> Void

  private static let families: [(title: String, kinds: [WidgetKind])] = [
    (tr("정보", "At a glance"), [.clock, .weather, .calendar, .aiUsage]),
    (tr("시스템", "System"), [.cpu, .gpu, .memory, .network, .sensors, .battery, .system]),
    (tr("미디어", "Media"), [.spotify, .media, .web, .discord, .volume]),
    (tr("도구", "Tools"), [.terminal, .launcher, .timer, .sleep]),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(tr("위젯 추가", "Add a widget")).font(.headline)
      ForEach(Self.families, id: \.title) { family in
        VStack(alignment: .leading, spacing: 6) {
          Text(family.title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
          LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(family.kinds.filter(\.isAvailable)) { kind in entry(kind) }
          }
        }
      }
      HStack {
        Text(tr("같은 위젯을 여러 개 놓을 수 있어요. 터미널과 웹페이지는 하나씩이에요.", "A widget can be placed more than once, except the terminal and the web page."))
          .font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button(tr("취소", "Cancel"), action: cancel).keyboardShortcut(.cancelAction)
      }
    }
    .padding(20)
    .frame(width: 600)
  }

  private func entry(_ kind: WidgetKind) -> some View {
    let places = pages.indices.filter { pages[$0].slots.contains { $0.kind == kind } }
    let note = note(kind, on: places)
    return Button { choose(kind) } label: {
      VStack(spacing: 4) {
        Image(systemName: kind.symbol).font(.system(size: 18, weight: .medium)).frame(height: 22)
        Text(kind.title).font(.callout).lineLimit(1).minimumScaleFactor(0.8)
        Text(note.text)
          .font(.caption2)
          .foregroundStyle(note.blocked ? Color.orange : places.isEmpty ? Color.clear : Color.accentColor)
          .lineLimit(1)
      }
      .frame(maxWidth: .infinity)
      .padding(.vertical, 8)
      .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
      .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(places.isEmpty ? Color.clear : Color.accentColor.opacity(0.5), lineWidth: 1))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(note.blocked)
    .opacity(note.blocked ? 0.5 : 1)
  }

  /// Where the widget already is, or why it can't be added.
  private func note(_ kind: WidgetKind, on places: [Int]) -> (text: String, blocked: Bool) {
    let list = places.map { String($0 + 1) }.joined(separator: "·")
    if kind.isSingle, !places.isEmpty { return (tr("\(list)페이지에 있음 · 하나만", "On page \(list) · only one"), true) }
    if pages.indices.contains(pageIndex), pages[pageIndex].placements(adding: kind.minimumSize, at: spot) == nil {
      return (tr("자리 없음", "No room"), true)
    }
    return (places.isEmpty ? " " : tr("\(list)페이지에 있음", "On page \(list)"), false)
  }
}

extension WidgetKind {
  var symbol: String {
    switch self {
    case .terminal: return "terminal"
    case .clock: return "clock"
    case .cpu: return "cpu"
    case .gpu: return "square.stack.3d.up"
    case .memory: return "memorychip"
    case .network: return "arrow.up.arrow.down"
    case .sensors: return "thermometer.medium"
    case .battery: return "bolt.fill"
    case .launcher: return "square.grid.2x2"
    case .system: return "laptopcomputer"
    case .aiUsage: return "sparkle"
    case .timer: return "timer"
    case .volume: return "speaker.wave.2.fill"
    case .sleep: return "moon.fill"
    case .weather: return "cloud.sun.fill"
    case .discord: return "headphones"
    case .spotify: return "music.note"
    case .homeTemperature: return "thermometer.medium"
    case .calendar: return "calendar"
    case .web: return "globe"
    case .media: return "photo.on.rectangle.angled"
    case .spacer: return "square.dashed"
    }
  }
}
