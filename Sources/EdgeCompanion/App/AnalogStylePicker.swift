import EdgeCore
import SwiftUI

/// The analog dials as small previews. A click applies one right away.
struct AnalogStylePicker: View {
  @Binding var selection: AnalogStyle

  var body: some View {
    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 14) {
      ForEach(AnalogStyle.allCases, id: \.self) { style in
        AnalogStyleTile(style: style, isSelected: style == selection) { selection = style }
      }
    }
    .padding(.vertical, 4)
  }
}

private struct AnalogStyleTile: View {
  let style: AnalogStyle
  let isSelected: Bool
  let select: () -> Void

  /// 10:08:36, where no hand covers another.
  private static let time = ClockTime(Date(timeIntervalSince1970: 36516), timeZone: .gmt)

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
    Button(action: select) {
      VStack(spacing: 6) {
        AnalogDial(style: style, time: Self.time, showSeconds: true)
          .padding(8)
          .frame(maxWidth: .infinity)
          .frame(height: 96)
          .background(Theme.card)
          .clipShape(shape)
          .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
          .padding(3)
          .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2.5))
        Text(style.title)
          .font(.callout.weight(isSelected ? .semibold : .regular))
          .lineLimit(1)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(style.title)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

extension AnalogStyle {
  var title: String {
    switch self {
    case .classic: return tr("클래식", "Classic")
    case .minimal: return tr("미니멀", "Minimal")
    case .railway: return tr("기차역", "Railway")
    case .roman: return tr("로마 숫자", "Roman")
    case .pilot: return tr("파일럿", "Pilot")
    case .diver: return tr("다이버", "Diver")
    case .sunburst: return tr("선버스트", "Sunburst")
    case .rings: return tr("링", "Rings")
    }
  }
}
