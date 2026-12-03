import SwiftUI

/// The dashboard pages as a row of tabs: click one to show it, drag it to change its place. The
/// others make room meanwhile. Pages are named by their place, so a held tab reads as it would after
/// a drop; being selected tells it apart.
struct PageTabs: View {
  let pages: [UUID]
  @Binding var selection: Int
  /// Called on a drop with the page's new place.
  let move: (UUID, Int) -> Void
  /// The tab being dragged. It clears by itself when the drag ends or is interrupted.
  @GestureState private var drag: TabDrag?

  private static let space = "page tabs"
  private static let height: CGFloat = 24

  private struct TabDrag: Equatable {
    let id: UUID
    let translation: CGFloat
  }

  private struct Target {
    let from: Int
    let to: Int
    /// Left edge of the held tab, kept inside the row.
    let x: CGFloat
  }

  private struct Spot: Equatable {
    let place: Int
    let held: Bool
  }

  var body: some View {
    GeometryReader { geo in
      let width = geo.size.width / CGFloat(max(pages.count, 1))
      let target = drag.flatMap { drop($0, width: width) }
      ZStack(alignment: .topLeading) {
        RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.07))
        // Identified by page: the drag belongs to the tab, whatever place it has by now.
        ForEach(Array(order(target).enumerated()), id: \.element) { place, id in
          let held = target != nil && id == drag?.id
          tab(place, isSelected: pages.indices.contains(selection) && pages[selection] == id, width: width)
            .shadow(color: .black.opacity(held ? 0.4 : 0), radius: 4, y: 1)
            .onTapGesture { if let i = pages.firstIndex(of: id) { selection = i } }
            .gesture(dragGesture(id, width: width))
            .offset(x: held ? target?.x ?? 0 : width * CGFloat(place))
            // The others slide out of the way and a dropped tab into place; a held one keeps to the pointer.
            .animation(held ? nil : .snappy(duration: 0.22), value: Spot(place: place, held: held))
            .zIndex(held ? 1 : 0)
        }
      }
      .coordinateSpace(.named(Self.space))
    }
    .frame(height: Self.height)
    .help(tr("끌어서 페이지 순서를 바꿔요", "Drag to reorder pages"))
    .accessibilityRepresentation {
      Picker(tr("페이지", "Page"), selection: $selection) {
        ForEach(pages.indices, id: \.self) { i in Text(tr("\(i + 1)페이지", "Page \(i + 1)")).tag(i) }
      }
      .pickerStyle(.segmented)
    }
  }

  private func tab(_ place: Int, isSelected: Bool, width: CGFloat) -> some View {
    Text(width < 56 ? "\(place + 1)" : tr("\(place + 1)페이지", "Page \(place + 1)"))
      .lineLimit(1)
      .foregroundStyle(isSelected ? Color(nsColor: .alternateSelectedControlTextColor) : Color.primary)
      .frame(width: width, height: Self.height)
      .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? Color(nsColor: .selectedContentBackgroundColor) : .clear))
      .contentShape(Rectangle())
  }

  // MARK: Dragging

  private func drop(_ drag: TabDrag, width: CGFloat) -> Target? {
    guard width > 0, let from = pages.firstIndex(of: drag.id) else { return nil }
    let x = min(max(width * CGFloat(from) + drag.translation, 0), width * CGFloat(pages.count - 1))
    return Target(from: from, to: Int((x / width).rounded()), x: x)
  }

  /// The pages as they would be after a drop now. Always worked out from the saved order, so dragging
  /// back to the start restores it.
  private func order(_ target: Target?) -> [UUID] {
    guard let target else { return pages }
    var order = pages
    order.insert(order.remove(at: target.from), at: target.to)
    return order
  }

  /// Measured in the row, which stays put while the tab moves. The dashboard changes on the drop.
  private func dragGesture(_ id: UUID, width: CGFloat) -> some Gesture {
    DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
      .updating($drag) { value, drag, _ in drag = TabDrag(id: id, translation: value.translation.width) }
      .onChanged { _ in if let i = pages.firstIndex(of: id), i != selection { selection = i } }
      .onEnded { value in
        guard let target = drop(TabDrag(id: id, translation: value.translation.width), width: width) else { return }
        move(id, target.to)
        selection = target.to
      }
  }
}
