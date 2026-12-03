import EdgeCore
import SwiftUI

/// Settings → Color: the dashboard themes as small previews, one family at a time. A click applies
/// one right away.
struct ThemeSection: View {
  @Binding var selection: DashboardTheme.ID
  @Binding var isLive: Bool
  @State private var family: DashboardTheme.Family

  init(selection: Binding<DashboardTheme.ID>, isLive: Binding<Bool>) {
    _selection = selection
    _isLive = isLive
    _family = State(initialValue: DashboardTheme.family(of: selection.wrappedValue))
  }

  var body: some View {
    Section {
      Picker(tr("테마 종류", "Theme family"), selection: $family) {
        ForEach(DashboardTheme.Family.allCases) { Text($0.title).tag($0) }
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 12) {
        ForEach(family.themes) { theme in
          ThemeTile(palette: ThemePalette(theme), isSelected: theme.id == selection) { selection = theme.id }
        }
      }
      .padding(.vertical, 4)
      LabeledContent(tr("사용 중", "In use"), value: "\(DashboardTheme.family(of: selection).title) · \(selection.title)")
      Toggle(isOn: $isLive) {
        Text(tr("움직이는 배경", "Moving backgrounds"))
        Text(tr("▶ 표시가 있는 테마에만 있어요. GPU를 조금 쓰고, 저전력 모드이거나 macOS의 ‘동작 줄이기’가 켜져 있으면 멈춘 그림을 보여줘요.",
                "For the themes marked ▶. They use a little of the GPU, and stand still in Low Power Mode or with macOS's Reduce Motion on."))
      }
      Text(tr("배경, 위젯과 터미널 색, 글자, 카드 모양이 함께 바뀌어요.", "Sets the background, the widget and terminal colors, the text and the card style."))
        .font(.caption).foregroundStyle(.secondary)
    } header: {
      Text(tr("대시보드 테마", "Dashboard theme"))
    }
  }
}

private struct ThemeTile: View {
  let palette: ThemePalette
  let isSelected: Bool
  let select: () -> Void

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 9, style: .continuous), isLive = palette.theme.live != nil
    Button(action: select) {
      VStack(spacing: 6) {
        ThemePreview(palette: palette)
          .frame(height: 66)
          .clipShape(shape)
          .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
          .overlay(alignment: .bottomTrailing) {
            if isLive {
              Image(systemName: "play.fill")
                .font(.system(size: 6))
                .foregroundStyle(.white)
                .padding(4)
                .background(Circle().fill(.black.opacity(0.6)))
                .padding(3)
            }
          }
          .padding(3)
          .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2.5))
        Text(palette.theme.id.title)
          .font(.caption.weight(isSelected ? .semibold : .regular))
          .lineLimit(1)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(palette.theme.id.title + (isLive ? ", " + tr("움직이는 배경", "moving background") : ""))
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

/// A clock, a gauge and a few bars in the theme's own colours over its background.
private struct ThemePreview: View {
  let palette: ThemePalette

  var body: some View {
    HStack(spacing: 4) {
      card {
        VStack(alignment: .leading, spacing: 3) {
          Text(verbatim: "10:08")
            .font(.system(size: 9, weight: .bold, design: palette.theme.numberStyle == .rounded ? .rounded : .default))
            .foregroundStyle(palette.textPrimary)
            .lineLimit(1)
            .fixedSize()
          Capsule().fill(palette.textTertiary).frame(width: 18, height: 3)
        }
      }
      card {
        ZStack {
          Circle().stroke(palette.track, lineWidth: 3.5)
          Circle().trim(from: 0, to: 0.64)
            .stroke(palette.cpu, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            .rotationEffect(.degrees(-90))
        }
        .frame(width: 21, height: 21)
      }
      card {
        VStack(alignment: .leading, spacing: 4) {
          bar(palette.memory, 21)
          bar(palette.gpu, 14)
          bar(palette.netOut, 18)
          bar(palette.battery, 10)
        }
      }
    }
    .padding(6)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(ThemeBackground(palette: palette, maxPixels: 480))
  }

  private func bar(_ color: Color, _ width: CGFloat) -> some View {
    Capsule().fill(color).frame(width: width, height: 4)
  }

  private func card(@ViewBuilder _ content: () -> some View) -> some View {
    // The panel's radius, scaled down to the preview's cards.
    let shape = RoundedRectangle(cornerRadius: palette.theme.cornerRadius * 0.36, style: .continuous)
    return content()
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(shape.fill(palette.card))
      .overlay(shape.strokeBorder(palette.cardBorder, lineWidth: 1))
  }
}
