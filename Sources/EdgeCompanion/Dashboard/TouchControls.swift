import SwiftUI

/// Controls for settings on the Edge itself. The panel has about 183 points to the inch, so the
/// Mac's own controls are too small for a finger; every row here is at least 8 mm high.
enum TouchMetrics {
  static let row: CGFloat = 58
  static let corner: CGFloat = 12
}

/// A titled block of rows.
struct TouchGroup<Content: View>: View {
  let title: String
  @ViewBuilder var content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title)
        .font(Theme.text(15, weight: .semibold))
        .foregroundStyle(Theme.textTertiary)
        .padding(.leading, 4)
      content
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// The background shared by all rows.
struct TouchRow<Content: View>: View {
  @ViewBuilder var content: Content

  var body: some View {
    HStack(spacing: 12) { content }
      .font(Theme.text(18, weight: .medium))
      .foregroundStyle(Theme.textPrimary)
      .padding(.horizontal, 16)
      .padding(.vertical, 6)
      .frame(maxWidth: .infinity, minHeight: TouchMetrics.row, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: TouchMetrics.corner, style: .continuous).fill(Color.white.opacity(0.05)))
  }
}

/// A switch; the whole row takes the tap.
struct TouchToggle: View {
  let title: String
  var dot: Color?
  @Binding var isOn: Bool

  var body: some View {
    Button { isOn.toggle() } label: {
      TouchRow {
        if let dot { Circle().fill(dot).frame(width: 12, height: 12) }
        Text(title).lineLimit(2)
        Spacer(minLength: 8)
        Capsule()
          .fill(isOn ? Theme.cpu : Theme.track)
          .frame(width: 60, height: 34)
          .overlay(alignment: isOn ? .trailing : .leading) { Circle().fill(Color.white).frame(width: 26, height: 26).padding(4) }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(PressableStyle())
    .accessibilityValue(isOn ? tr("켬", "On") : tr("끔", "Off"))
  }
}

/// A value with minus and plus; a step that isn't possible is nil and its button disabled.
struct TouchStepper: View {
  let title: String
  let value: String
  var symbols = (less: "minus", more: "plus")
  let less: (() -> Void)?
  let more: (() -> Void)?

  var body: some View {
    TouchRow {
      Text(title).lineLimit(1)
      Spacer(minLength: 8)
      button(symbols.less, less)
      Text(value).font(Theme.number(18)).lineLimit(1).frame(minWidth: 56)
      button(symbols.more, more)
    }
  }

  private func button(_ symbol: String, _ action: (() -> Void)?) -> some View {
    Button { action?() } label: {
      Image(systemName: symbol)
        .font(.system(size: 18, weight: .bold))
        .foregroundStyle(action == nil ? Theme.textTertiary.opacity(0.5) : Theme.textPrimary)
        .frame(width: 62, height: 46)
        .background(Capsule().fill(Color.white.opacity(action == nil ? 0.03 : 0.10)))
        .contentShape(Capsule())
    }
    .buttonStyle(PressableStyle())
    .disabled(action == nil)
  }
}

/// One of a few options, as chips that wrap onto as many lines as they need.
struct TouchChoice<Value: Hashable>: View {
  let title: String
  let options: [(title: String, value: Value)]
  let selection: Value?
  var isEnabled: (Value) -> Bool = { _ in true }
  let select: (Value) -> Void

  var body: some View {
    TouchRow {
      VStack(alignment: .leading, spacing: 10) {
        if !title.isEmpty { Text(title) }
        FlowLayout(spacing: 8) {
          ForEach(options, id: \.value) { option in
            TouchChip(title: option.title, selected: option.value == selection) { select(option.value) }
              .disabled(!isEnabled(option.value))
              .opacity(isEnabled(option.value) ? 1 : 0.4)
          }
        }
      }
      .padding(.vertical, 6)
    }
  }
}

extension TouchChoice {
  init(_ title: String, options: [(title: String, value: Value)], selection: Binding<Value>) {
    self.init(title: title, options: options, selection: selection.wrappedValue) { selection.wrappedValue = $0 }
  }
}

struct TouchChip: View {
  let title: String
  var selected = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Text(title)
        .font(Theme.text(17, weight: .semibold))
        .foregroundStyle(selected ? Theme.background : Theme.textPrimary)
        .lineLimit(1)
        .padding(.horizontal, 18)
        .frame(height: 46)
        .background(Capsule().fill(selected ? Theme.cpu : Color.white.opacity(0.08)))
        .contentShape(Capsule())
    }
    .buttonStyle(PressableStyle())
  }
}

/// A full-width button.
struct TouchButton: View {
  let title: String
  var symbol: String?
  var tint: Color?
  let action: () -> Void
  @Environment(\.isEnabled) private var isEnabled

  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        if let symbol { Image(systemName: symbol).font(.system(size: 17, weight: .semibold)) }
        Text(title).font(Theme.text(18, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
      }
      .foregroundStyle(tint ?? Theme.textPrimary)
      .padding(.horizontal, 16)
      .frame(maxWidth: .infinity, minHeight: TouchMetrics.row)
      .background(RoundedRectangle(cornerRadius: TouchMetrics.corner, style: .continuous).fill((tint ?? Color.white).opacity(0.10)))
      .contentShape(Rectangle())
    }
    .buttonStyle(PressableStyle())
    .opacity(isEnabled ? 1 : 0.4)
  }
}

/// Text from the Mac's keyboard: touching the field sends the typing to the Edge, as for the terminal.
struct TouchField: View {
  let prompt: String
  @Binding var text: String
  let button: String
  let submit: () -> Void
  @FocusState private var focused: Bool

  var body: some View {
    HStack(spacing: 8) {
      TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.textTertiary))
        .textFieldStyle(.plain)
        .font(Theme.text(18, weight: .medium))
        .foregroundStyle(Theme.textPrimary)
        .focused($focused)
        .onSubmit(submit)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: TouchMetrics.row)
        .background(RoundedRectangle(cornerRadius: TouchMetrics.corner, style: .continuous).fill(Color.white.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: TouchMetrics.corner, style: .continuous).strokeBorder(focused ? Theme.cpu : .clear, lineWidth: 2))
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
      TouchChip(title: button, action: submit)
    }
    .onChange(of: focused) { _, focused in if focused { WidgetFlip.takeKeyboard() } }
  }
}

/// Small print under a group's rows.
struct TouchNote: View {
  let text: String
  var tint: Color?

  init(_ text: String, tint: Color? = nil) {
    self.text = text
    self.tint = tint
  }

  var body: some View {
    Text(text)
      .font(Theme.text(14.5))
      .foregroundStyle(tint ?? Theme.textSecondary)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 4)
  }
}

/// Lays its views out in lines, starting a new one when the next view doesn't fit.
struct FlowLayout: Layout {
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
