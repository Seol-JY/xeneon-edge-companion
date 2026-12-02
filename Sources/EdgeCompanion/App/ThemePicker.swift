import EdgeCore
import SwiftUI

/// Settings → Color: the dashboard themes as small previews. A click applies one right away.
struct ThemeSection: View {
  @Binding var selection: DashboardTheme.ID

  var body: some View {
    Section {
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 14) {
        ForEach(DashboardTheme.all) { theme in
          ThemeTile(palette: ThemePalette(theme), isSelected: theme.id == selection) { selection = theme.id }
        }
      }
      .padding(.vertical, 4)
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
    let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
    Button(action: select) {
      VStack(spacing: 6) {
        ThemePreview(palette: palette)
          .frame(height: 74)
          .clipShape(shape)
          .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
          .padding(3)
          .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2.5))
        Text(palette.theme.id.title)
          .font(.callout.weight(isSelected ? .semibold : .regular))
          .lineLimit(1)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(palette.theme.id.title)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

/// A clock, a gauge and a few bars in the theme's own colours over its background.
private struct ThemePreview: View {
  let palette: ThemePalette

  var body: some View {
    HStack(spacing: 5) {
      card {
        VStack(alignment: .leading, spacing: 3) {
          Text(verbatim: "10:08")
            .font(.system(size: 11, weight: .bold, design: palette.theme.numberStyle == .rounded ? .rounded : .default))
            .foregroundStyle(palette.textPrimary)
            .lineLimit(1)
            .fixedSize()
          Capsule().fill(palette.textTertiary).frame(width: 24, height: 3)
        }
      }
      card {
        ZStack {
          Circle().stroke(palette.track, lineWidth: 4)
          Circle().trim(from: 0, to: 0.64)
            .stroke(palette.cpu, style: StrokeStyle(lineWidth: 4, lineCap: .round))
            .rotationEffect(.degrees(-90))
        }
        .frame(width: 24, height: 24)
      }
      card {
        VStack(alignment: .leading, spacing: 4) {
          bar(palette.memory, 24)
          bar(palette.gpu, 16)
          bar(palette.netOut, 20)
          bar(palette.battery, 11)
        }
      }
    }
    .padding(7)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(ThemeBackground(palette: palette, maxPixels: 640))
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
