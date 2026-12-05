import EdgeCore
import SwiftUI

/// Visual editor for dashboard pages: a scaled preview of the Edge where widgets can be dragged to
/// any cell, tapped to resize or move between pages, and added or removed.
struct LayoutEditor: View {
  @ObservedObject var store: SettingsStore
  @State private var pageIndex = 0
  @State private var selected: UUID?
  /// The tile being dragged. It clears by itself when the drag ends or is interrupted.
  @GestureState private var drag: TileDrag?

  private var pages: [DashboardPage] { store.settings.pages }
  private var page: DashboardPage? { pages.indices.contains(pageIndex) ? pages[pageIndex] : nil }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Picker(tr("페이지", "Page"), selection: $pageIndex) {
          ForEach(pages.indices, id: \.self) { i in Text(tr("\(i + 1)페이지", "Page \(i + 1)")).tag(i) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        Button { addPage() } label: { Image(systemName: "plus") }
          .help(tr("페이지 추가", "Add page"))
        Button { removePage() } label: { Image(systemName: "trash") }
          .disabled(pages.count <= 1)
          .help(tr("이 페이지 삭제", "Delete this page"))
      }

      preview
        .frame(height: 158)

      if let slot = selectedSlot {
        selectionControls(slot)
      } else {
        Text(tr("위젯을 원하는 칸으로 끌어 놓고, 눌러서 크기를 고를 수 있어요.", "Drag widgets to any cell; click one to resize or move it."))
          .font(.caption).foregroundStyle(.secondary)
      }

      Menu(tr("위젯 추가", "Add widget")) {
        ForEach(availableKinds) { kind in
          Button(kind.title) { add(kind) }
            .disabled(startingSize(kind) == nil)
        }
      }
      .disabled(availableKinds.isEmpty)
      .fixedSize()
    }
    .onChange(of: pages.count) { _, count in pageIndex = min(pageIndex, max(count - 1, 0)) }
    // Removing a media widget frees its copied file.
    .onChange(of: pages) { _, _ in MediaLibrary.prune() }
  }

  // MARK: Preview

  private var preview: some View {
    GeometryReader { geo in
      let inset: CGFloat = 3
      let size = CGSize(width: max(0, geo.size.width - inset * 2), height: max(0, geo.size.height - inset * 2))
      let cells = GridLayout.Cells(in: size, gap: Theme.gap * size.width / (2560 - Theme.padding * 2))
      ZStack(alignment: .topLeading) {
        RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.85))
        // The whole grid, so free cells are visible.
        ForEach(0 ..< GridLayout.columns * GridLayout.rows, id: \.self) { i in
          let frame = cells.frame(column: i / GridLayout.rows, row: i % GridLayout.rows)
          RoundedRectangle(cornerRadius: 6)
            .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
            .frame(width: frame.width, height: frame.height)
            .offset(x: inset + frame.minX, y: inset + frame.minY)
        }
        if let page {
          let tiles = Self.arrange(page, drag: drag, cells: cells)
          if let drag, let target = tiles.first(where: { $0.slot.id == drag.id }) {
            let frame = cells.frame(target.placement)
            RoundedRectangle(cornerRadius: 6)
              .fill(Color.accentColor.opacity(0.18))
              .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
              .frame(width: frame.width, height: frame.height)
              .offset(x: inset + frame.minX, y: inset + frame.minY)
          }
          // Identified by widget: the drag belongs to the tile, whatever place it has by now.
          ForEach(tiles, id: \.slot.id) { t in
            let frame = cells.frame(t.placement)
            let origin = t.lifted ?? frame.origin
            tile(t.slot)
              .background(RoundedRectangle(cornerRadius: 6).fill(Color.black))   // hides the cell outlines
              .frame(width: frame.width, height: frame.height)
              .shadow(color: .black.opacity(t.lifted == nil ? 0 : 0.6), radius: 8, y: 3)
              .opacity(t.lifted == nil ? 1 : 0.9)
              .gesture(dragGesture(t.slot.id, cells: cells))
              .offset(x: inset + origin.x, y: inset + origin.y)
              // The others slide out of the way and a dropped tile into place; a held one keeps to the pointer.
              .animation(t.lifted == nil ? .snappy(duration: 0.22) : nil, value: Spot(placement: t.placement, lifted: t.lifted != nil))
              .zIndex(t.lifted == nil ? 0 : 1)
          }
        }
      }
      .coordinateSpace(.named(Self.previewSpace))
    }
  }

  // MARK: Dragging

  private static let previewSpace = "layout preview"

  private struct TileDrag: Equatable {
    let id: UUID
    let translation: CGSize
  }

  private struct Tile {
    let slot: WidgetSlot
    let placement: EdgeCore.GridLayout.Placement
    /// Where the pointer holds the tile.
    var lifted: CGPoint?
  }

  private struct Spot: Equatable {
    let placement: EdgeCore.GridLayout.Placement
    let lifted: Bool
  }

  /// The tiles as they would be if the dragged one were dropped now. Always worked out from the saved
  /// places, so dragging back to the start restores them.
  private static func arrange(_ page: DashboardPage, drag: TileDrag?, cells: EdgeCore.GridLayout.Cells) -> [Tile] {
    let placements = page.placements
    guard let drag, let target = dropTarget(page, drag: drag, cells: cells) else {
      return placements.map { Tile(slot: page.slots[$0.index], placement: $0) }
    }
    return EdgeCore.GridLayout.moving(target.index, of: placements, toColumn: target.column, row: target.row).map {
      Tile(slot: page.slots[$0.index], placement: $0, lifted: $0.index == target.index ? target.origin : nil)
    }
  }

  /// The dragged tile, its corner under the pointer, and that corner as a column and row.
  private static func dropTarget(_ page: DashboardPage, drag: TileDrag, cells: EdgeCore.GridLayout.Cells) -> (index: Int, origin: CGPoint, column: Double, row: Double)? {
    guard let placement = page.placements.first(where: { page.slots[$0.index].id == drag.id }) else { return nil }
    let frame = cells.frame(placement)
    let origin = CGPoint(x: frame.minX + drag.translation.width, y: frame.minY + drag.translation.height)
    let next = cells.frame(column: 1, row: 1).origin   // one cell and gap each way
    guard next.x > 0, next.y > 0 else { return nil }
    return (placement.index, origin, origin.x / next.x, origin.y / next.y)
  }

  /// Measured in the preview, which stays put while the tile moves. The dashboard changes on the drop,
  /// so its terminals and web pages don't follow every step.
  private func dragGesture(_ id: UUID, cells: EdgeCore.GridLayout.Cells) -> some Gesture {
    DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.previewSpace))
      .updating($drag) { value, drag, _ in drag = TileDrag(id: id, translation: value.translation) }
      .onEnded { value in
        guard let page, let target = Self.dropTarget(page, drag: TileDrag(id: id, translation: value.translation), cells: cells) else { return }
        updatePage { $0.arrange(GridLayout.moving(target.index, of: $0.placements, toColumn: target.column, row: target.row)) }
      }
  }

  private func tile(_ slot: WidgetSlot) -> some View {
    let isSelected = slot.id == selected
    return VStack(spacing: 4) {
      Image(systemName: slot.kind.symbol).font(.system(size: 14, weight: .semibold))
      Text(slot.kind.title).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
    }
    .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.8))
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? Color.accentColor.opacity(0.55) : Color.white.opacity(slot.kind == .spacer ? 0.03 : 0.12)))
    .overlay(slot.kind == .spacer && !isSelected ? RoundedRectangle(cornerRadius: 6).strokeBorder(Color.white.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [4, 3])) : nil)
    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 1.5))
    .contentShape(Rectangle())
    .onTapGesture { selected = isSelected ? nil : slot.id }
  }

  // MARK: Selection

  private var selectedSlot: WidgetSlot? {
    guard let selected, let page else { return nil }
    return page.slots.first { $0.id == selected }
  }

  private func selectionControls(_ slot: WidgetSlot) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      sizeControls(slot)
      if slot.kind == .media { mediaControls(slot) }
    }
  }

  private func mediaControls(_ slot: WidgetSlot) -> some View {
    let key = slot.id.uuidString
    let item = store.settings.mediaItems[key]
    return HStack(spacing: 10) {
      Image(systemName: "photo").foregroundStyle(.secondary)
      Text(item?.originalName ?? tr("파일 없음", "No file")).lineLimit(1).truncationMode(.middle)
      Button(tr("파일 선택…", "Choose file…")) { MediaLibrary.choose(for: slot.id) }
      if item != nil {
        Picker(tr("맞춤", "Fit"), selection: Binding(
          get: { store.settings.mediaItems[key]?.fill ?? true },
          set: { store.settings.mediaItems[key]?.fill = $0 })) {
          Text(tr("채우기", "Fill")).tag(true)
          Text(tr("맞추기", "Fit")).tag(false)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 140)
      }
      Spacer()
    }
  }

  private func sizeControls(_ slot: WidgetSlot) -> some View {
    HStack(spacing: 10) {
      Text(slot.kind.title).font(.headline)
      sizeStepper(tr("너비 \(slot.size.columns)", "Width \(slot.size.columns)"), slot) { WidgetSize(columns: slot.size.columns + $0, rows: slot.size.rows) }
      sizeStepper(tr("높이 \(slot.size.rows)", "Height \(slot.size.rows)"), slot) { WidgetSize(columns: slot.size.columns, rows: slot.size.rows + $0) }
      HStack(spacing: 4) {
        stepButton("arrow.left", tr("왼쪽으로", "Move left"), slot, columns: -1)
        stepButton("arrow.right", tr("오른쪽으로", "Move right"), slot, columns: 1)
        stepButton("arrow.up", tr("위로", "Move up"), slot, rows: -1)
        stepButton("arrow.down", tr("아래로", "Move down"), slot, rows: 1)
      }
      if pages.count > 1 {
        Menu {
          ForEach(pages.indices, id: \.self) { i in
            if i != pageIndex {
              Button(tr("\(i + 1)페이지로", "To page \(i + 1)")) { moveToPage(slot.id, i) }
                .disabled(!pages[i].hasRoom(for: slot.size))
            }
          }
        } label: { Image(systemName: "rectangle.portrait.and.arrow.right") }
          .fixedSize()
          .help(tr("다른 페이지로", "Move to another page"))
      }
      Spacer()
      Button(role: .destructive) { remove(slot.id) } label: { Image(systemName: "trash") }.help(tr("삭제", "Remove"))
    }
  }

  /// Grows or shrinks one dimension by a cell; a step the widget or the page has no room for is disabled.
  private func sizeStepper(_ label: String, _ slot: WidgetSlot, size: (Int) -> WidgetSize) -> some View {
    func step(_ delta: Int) -> (() -> Void)? {
      let target = size(delta), minimum = slot.kind.minimumSize
      guard target != slot.size, target.columns >= minimum.columns, target.rows >= minimum.rows,
            page?.hasRoom(for: target, replacing: slot.id) == true else { return nil }
      return { resize(slot.id, target) }
    }
    // The label is drawn separately: a grouped Form spreads a stepper's own label across a full row.
    return HStack(spacing: 4) {
      Text(label).monospacedDigit()
      Stepper(label, onIncrement: step(1), onDecrement: step(-1)).labelsHidden()
    }
    .fixedSize()
  }

  /// Moves the widget to the next spot in a direction; disabled when it can't go further.
  private func stepButton(_ symbol: String, _ help: String, _ slot: WidgetSlot, columns: Int = 0, rows: Int = 0) -> some View {
    let placed = page.flatMap { page in
      page.slots.firstIndex { $0.id == slot.id }.flatMap { GridLayout.stepping($0, of: page.placements, columns: columns, rows: rows) }
    }
    return Button { if let placed { updatePage { $0.arrange(placed) } } } label: { Image(systemName: symbol) }
      .disabled(placed == nil)
      .help(help)
  }

  // MARK: Edits

  private var availableKinds: [WidgetKind] {
    let used = Set(pages.flatMap { $0.slots.map(\.kind) })
    return WidgetKind.allCases.filter { $0.isAvailable && ($0.allowsMultiple || !used.contains($0)) }
  }

  private func updatePage(_ change: (inout DashboardPage) -> Void) {
    guard pages.indices.contains(pageIndex) else { return }
    var all = store.settings.pages
    change(&all[pageIndex])
    store.settings.pages = all
  }

  /// The kind's usual size, or the widest smaller one this page still has room for.
  private func startingSize(_ kind: WidgetKind) -> WidgetSize? {
    guard let page else { return nil }
    let initial = kind.initialSize
    return (kind.minimumSize.columns ... initial.columns).reversed()
      .map { WidgetSize(columns: $0, rows: initial.rows) }
      .first { page.hasRoom(for: $0) }
  }

  private func add(_ kind: WidgetKind) {
    guard let size = startingSize(kind) else { return }
    let slot = WidgetSlot(kind: kind, size: size)
    updatePage { $0.add(slot) }
    selected = slot.id
  }

  private func remove(_ id: UUID) {
    updatePage { page in
      if let i = page.slots.firstIndex(where: { $0.id == id }) { _ = page.remove(at: i) }
    }
    selected = nil
  }

  private func resize(_ id: UUID, _ size: WidgetSize) {
    updatePage { page in
      guard let i = page.slots.firstIndex(where: { $0.id == id }),
            let placed = GridLayout.resizing(i, of: page.placements, to: size) else { return }
      page.arrange(placed)
    }
  }

  private func moveToPage(_ id: UUID, _ target: Int) {
    var all = store.settings.pages
    guard all.indices.contains(pageIndex), all.indices.contains(target),
          let i = all[pageIndex].slots.firstIndex(where: { $0.id == id }),
          all[target].hasRoom(for: all[pageIndex].slots[i].size) else { return }
    let slot = all[pageIndex].remove(at: i)
    all[target].add(slot)
    store.settings.pages = all
    selected = nil
  }

  private func addPage() {
    store.settings.pages.append(DashboardPage(slots: []))
    pageIndex = store.settings.pages.count - 1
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
    case .discord: return "headphones"
    case .homeTemperature: return "thermometer.medium"
    case .web: return "globe"
    case .media: return "photo.on.rectangle.angled"
    case .spacer: return "square.dashed"
    }
  }
}
