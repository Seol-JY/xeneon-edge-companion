import SwiftUI

/// Sheet for adding a widget: the families on the left, the widgets of the chosen one on the right.
/// A search looks through all families.
struct WidgetPicker: View {
  /// Widgets on a page already that can't be placed twice.
  let placed: Set<WidgetKind>
  /// Whether the page has room for a widget.
  let fits: (WidgetKind) -> Bool
  let add: (WidgetKind) -> Void
  /// How many new pages it takes to add several widgets at once.
  let newPages: ([WidgetKind]) -> Int
  let addAll: ([WidgetKind]) -> Void

  private enum Shelf: Hashable {
    case all
    case family(WidgetFamily)
  }

  @Environment(\.dismiss) private var dismiss
  @State private var shelf: Shelf? = .all
  @State private var query = ""
  @FocusState private var searching: Bool

  private static let families = WidgetFamily.allCases.filter { !$0.kinds.isEmpty }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        sidebar.frame(width: 190)
        Divider()
        VStack(spacing: 0) {
          searchField.padding(12)
          Divider()
          widgets
        }
      }
      Divider()
      HStack {
        Text(tr("위젯을 누르면 지금 페이지에 추가돼요.", "Click a widget to add it to the current page."))
          .font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button(tr("취소", "Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
      }
      .padding(12)
    }
    .frame(width: 640, height: 540)
    .onAppear { searching = true }
    .onChange(of: query) { _, query in if !query.isEmpty { shelf = .all } }
    .onChange(of: shelf) { _, shelf in if case .family = shelf { query = "" } }
  }

  // MARK: Families

  private var sidebar: some View {
    List(selection: $shelf) {
      row(tr("모든 위젯", "All widgets"), "square.grid.2x2", Self.families.reduce(0) { $0 + $1.kinds.count })
        .tag(Shelf.all)
      Section(tr("종류", "Families")) {
        ForEach(Self.families) { family in
          row(family.title, family.symbol, family.kinds.count).tag(Shelf.family(family))
        }
      }
    }
    .listStyle(.sidebar)
  }

  private func row(_ title: String, _ symbol: String, _ count: Int) -> some View {
    HStack {
      Label(title, systemImage: symbol).lineLimit(1)
      Spacer()
      Text("\(count)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
    }
  }

  // MARK: Widgets

  private var searchField: some View {
    HStack(spacing: 6) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      TextField(tr("모든 위젯에서 검색", "Search all widgets"), text: $query)
        .textFieldStyle(.plain)
        .focused($searching)
      if !query.isEmpty {
        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
          .buttonStyle(.plain).foregroundStyle(.secondary)
          .accessibilityLabel(tr("검색어 지우기", "Clear search"))
      }
    }
    .padding(.horizontal, 8).padding(.vertical, 6)
    .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
  }

  /// The families to list, each with its matching widgets.
  private var sections: [(family: WidgetFamily, kinds: [WidgetKind])] {
    let shown: [WidgetFamily]
    if case .family(let family) = shelf { shown = [family] } else { shown = Self.families }
    return shown.map { ($0, $0.kinds.filter { $0.matches(query) }) }.filter { !$0.1.isEmpty }
  }

  private var widgets: some View {
    let sections = sections
    return ScrollView {
      LazyVStack(alignment: .leading, spacing: 2) {
        ForEach(sections, id: \.family) { section in
          Section {
            ForEach(section.kinds) { kind in
              WidgetRow(kind: kind, placed: placed.contains(kind), fits: fits(kind)) {
                add(kind)
                dismiss()
              }
            }
          } header: {
            header(section.family)
          }
        }
      }
      .padding(.horizontal, 8).padding(.bottom, 10)
    }
    .id(shelf)   // a family starts at its top
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .overlay { if sections.isEmpty { ContentUnavailableView.search(text: query) } }
  }

  /// The family's name and a button adding all its widgets that aren't placed yet. A search lists
  /// only some of them, so there is no button then.
  private func header(_ family: WidgetFamily) -> some View {
    let kinds = family.kinds.filter { !placed.contains($0) }
    return HStack {
      Text(family.title)
        .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
        .accessibilityAddTraits(.isHeader)
      Spacer()
      if query.isEmpty, kinds.count > 1 {
        let pages = newPages(kinds)
        if pages > 0 {
          Text(pages == 1 ? tr("새 페이지에", "On a new page") : tr("새 페이지 \(pages)개에", "On \(pages) new pages"))
            .font(.caption).foregroundStyle(.secondary)
        }
        Button(kinds.count == family.kinds.count
          ? tr("\(kinds.count)개 모두 추가", "Add all \(kinds.count)")
          : tr("나머지 \(kinds.count)개 추가", "Add the other \(kinds.count)")) {
          addAll(kinds)
          dismiss()
        }
        .controlSize(.small)
        .accessibilityLabel(tr("\(family.title) 위젯 모두 추가", "Add all \(family.title) widgets"))
      }
    }
    .padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 2)
  }
}

private struct WidgetRow: View {
  let kind: WidgetKind
  let placed: Bool
  let fits: Bool
  let add: () -> Void
  @State private var hovering = false

  var body: some View {
    let canAdd = fits && !placed
    Button(action: add) {
      HStack(spacing: 12) {
        Image(systemName: kind.symbol)
          .font(.system(size: 15, weight: .semibold))
          .frame(width: 34, height: 34)
          .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.08)))
        VStack(alignment: .leading, spacing: 2) {
          Text(kind.title)
          Text(kind.summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer(minLength: 8)
        if !canAdd {
          Text(placed ? tr("이미 있음", "Placed") : tr("자리 없음", "No room")).font(.caption).foregroundStyle(.secondary)
        } else if hovering {
          Image(systemName: "plus.circle.fill").foregroundStyle(Color.accentColor)
        }
      }
      .padding(.horizontal, 8).padding(.vertical, 6)
      .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(hovering && canAdd ? 0.06 : 0)))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!canAdd)
    .onHover { hovering = $0 }
    .help(placed ? tr("이 위젯은 하나만 놓을 수 있어요.", "This widget can be placed only once.")
      : fits ? kind.summary : tr("이 페이지에 자리가 없어요.", "This page has no room for it."))
  }
}
