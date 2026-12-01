import AppKit
import EdgeCore
import SwiftUI

/// AI usage limits, one page per engine (Claude Code, Codex, Grok). Swipe the widget or tap its dots
/// to change engine; each page uses the whole card for that engine's windows, reset times and plan.
/// Engines whose CLI isn't installed have no page, and the page last viewed is remembered.
struct UsageWidget: View {
  let id: UUID
  @ObservedObject private var service = UsageService.shared
  @ObservedObject private var pager = TilePager.shared

  private static let savedKey = "pro.seol.EdgeCompanion.usageEngine"

  private var engines: [UsageEngine] {
    var hidden = Set<UsageEngine>()
    if service.grok == .notInstalled { hidden.insert(.grok) }
    if case .ready = service.codex {} else if CodexUsage.findBinary() == nil { hidden.insert(.codex) }
    return UsagePageModel.engines(hidden: hidden)
  }

  var body: some View {
    let engines = self.engines
    PagedCard(id: id, count: engines.count) { page in
      EnginePage(engine: UsagePageModel.engine(at: page, in: engines), service: service)
    }
    .onAppear {
      service.retain(.aiUsage)
      let saved = UserDefaults.standard.string(forKey: Self.savedKey)
      let index = UsagePageModel.restoredIndex(saved: saved, engines: engines)
      if index > 0 { pager.show(id, page: index) }
    }
    .onDisappear { service.release(.aiUsage) }
    .onChange(of: pager.page(of: id)) { _, page in
      UserDefaults.standard.set(UsagePageModel.engine(at: page, in: engines).rawValue, forKey: Self.savedKey)
    }
    .onChange(of: engines) { old, new in
      // A page appeared or went away: keep the same engine on screen.
      let current = UsagePageModel.engine(at: pager.page(of: id), in: old)
      pager.show(id, page: UsagePageModel.pageKeeping(current, in: new, fallback: pager.page(of: id)))
    }
  }
}

enum AIService {
  case claude, codex, grok

  init(_ engine: UsageEngine) {
    switch engine {
    case .claude: self = .claude
    case .codex: self = .codex
    case .grok: self = .grok
    }
  }

  var name: String {
    switch self {
    case .claude: return "Claude Code"
    case .codex: return "Codex"
    case .grok: return "Grok"
    }
  }

  var tint: Color {
    switch self {
    case .claude: return Color(red: 0.87, green: 0.50, blue: 0.36)
    case .codex: return Color(red: 0.55, green: 0.74, blue: 0.99)
    case .grok: return Color(red: 0.80, green: 0.83, blue: 0.90)
    }
  }

  var fallbackSymbol: String {
    switch self {
    case .claude: return "sparkle"
    case .codex: return "chevron.left.forwardslash.chevron.right"
    case .grok: return "multiply"
    }
  }

  /// Taken at run time from the apps installed on this Mac, so no logo files ship with this project.
  var appPaths: [String] {
    switch self {
    case .claude: return ["/Applications/Claude.app", "\(NSHomeDirectory())/Applications/Claude.app"]
    case .codex: return ["/Applications/Codex.app", "/Applications/ChatGPT.app", "\(NSHomeDirectory())/Applications/ChatGPT.app"]
    case .grok: return ["/Applications/Grok.app", "\(NSHomeDirectory())/Applications/Grok.app"]
    }
  }
}

private enum AppIconCache {
  static var icons: [String: NSImage] = [:]

  static func icon(for service: AIService) -> NSImage? {
    if let cached = icons[service.name] { return cached }
    guard let path = service.appPaths.first(where: { FileManager.default.fileExists(atPath: $0) }) else { return nil }
    let image = NSWorkspace.shared.icon(forFile: path)
    image.size = NSSize(width: 96, height: 96)
    icons[service.name] = image
    return image
  }
}

/// What one page shows: windows to draw as bars, or a status message.
private enum PageContent {
  case windows(UsageSnapshot, fiveHourLabel: String?, weeklyLabel: String)
  case message(title: String, detail: String?)
}

/// One engine's page: its name, plan badge and windows, using the full card.
private struct EnginePage: View {
  let engine: UsageEngine
  @ObservedObject var service: UsageService

  private var ai: AIService { AIService(engine) }

  private var content: PageContent {
    switch engine {
    case .claude: return Self.content(for: service.claude)
    case .codex: return Self.content(for: service.codex)
    case .grok: return Self.grokContent(service.grok)
    }
  }

  private static func content(for state: UsageState) -> PageContent {
    switch state {
    case .waiting: return .message(title: tr("확인 중…", "Checking…"), detail: nil)
    case let .unavailable(message): return .message(title: message, detail: nil)
    case let .ready(snapshot): return .windows(snapshot, fiveHourLabel: tr("5시간", "5 hours"), weeklyLabel: tr("주간", "Weekly"))
    }
  }

  private static func grokContent(_ state: GrokState) -> PageContent {
    switch state {
    case .waiting:
      return .message(title: tr("확인 중…", "Checking…"), detail: nil)
    case .notInstalled:
      return .message(title: tr("Grok CLI를 찾지 못했어요", "Grok CLI not found"), detail: tr("x.ai/cli/install.sh로 설치하세요", "Install it from x.ai/cli/install.sh"))
    case .notSignedIn:
      return .message(title: tr("로그인이 필요해요", "Not signed in"), detail: tr("터미널에서 grok login을 실행하세요", "Run grok login in Terminal"))
    case .notAvailableYet:
      return .message(
        title: tr("사용량은 아직 제공되지 않아요", "Usage not available yet"),
        detail: tr("Grok CLI가 아직 요금제 사용량을 알려주지 않아요. 제공되면 자동으로 표시돼요.",
                   "The Grok CLI can't report plan usage yet. This page fills in on its own once it can."))
    case .managedByTeam:
      return .message(title: tr("사용량 한도는 팀이 관리해요", "Limits managed by your team"), detail: nil)
    case .unrecognized:
      return .message(title: tr("Grok: 알 수 없는 사용량 형식", "Grok: unrecognized usage format"), detail: tr("자세한 내용은 EdgeCompanion 로그에 있어요", "Details are in the EdgeCompanion log"))
    case .failed:
      return .message(title: tr("Grok 사용량을 읽지 못했어요", "Couldn't read Grok usage"), detail: nil)
    case let .ready(snapshot, period):
      let label: String
      switch period {
      case .weekly: label = tr("주간", "Weekly")
      case .monthly: label = tr("월간", "Monthly")
      case nil: label = tr("사용량", "Usage")
      }
      return .windows(snapshot, fiveHourLabel: nil, weeklyLabel: label)
    }
  }

  /// Grok's "not available yet" and friends are shown dimmed so the page reads as inactive.
  private var dimmed: Bool {
    guard engine == .grok else { return false }
    if case .message = content { return true }
    return false
  }

  var body: some View {
    GeometryReader { geo in
      let wide = geo.size.width >= 520
      let stacked = !wide && geo.size.height >= 230
      let large = wide || stacked
      VStack(alignment: .leading, spacing: large ? 18 : 12) {
        Spacer(minLength: 0)
        header(large: large)
        body(for: content, wide: wide, stacked: stacked, large: large)
        Spacer(minLength: 0)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .opacity(dimmed ? 0.7 : 1)
    }
  }

  private func header(large: Bool) -> some View {
    HStack(spacing: 10) {
      ServiceIcon(service: ai).frame(width: large ? 28 : 22, height: large ? 28 : 22)
      Text(ai.name).font(Theme.text(large ? 18 : 14.5, weight: .semibold)).foregroundStyle(Theme.textSecondary).lineLimit(1)
      if case let .windows(snapshot, _, _) = content {
        if let plan = snapshot.plan {
          Text(plan.uppercased())
            .font(Theme.text(10.5, weight: .bold))
            .foregroundStyle(ai.tint)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Capsule().fill(ai.tint.opacity(0.16)))
        }
        if snapshot.fromLog {
          Text(tr("마지막 기록", "Last log")).font(Theme.text(12, weight: .medium)).foregroundStyle(Theme.textTertiary)
        }
      }
      Spacer(minLength: 0)
    }
  }

  @ViewBuilder
  private func body(for content: PageContent, wide: Bool, stacked: Bool, large: Bool) -> some View {
    switch content {
    case let .message(title, detail):
      VStack(alignment: .leading, spacing: 6) {
        Text(title).font(Theme.text(large ? 17 : 14.5, weight: .semibold)).foregroundStyle(Theme.textSecondary).lineLimit(2)
        if let detail {
          Text(detail).font(Theme.text(large ? 14 : 12.5)).foregroundStyle(Theme.textTertiary).lineLimit(3)
        }
      }
    case let .windows(snapshot, fiveHourLabel, weeklyLabel):
      let bars = Group {
        if let fiveHourLabel {
          BarStat(label: fiveHourLabel, window: snapshot.fiveHour?.current(at: service.now), tint: ai.tint, now: service.now, large: large)
        }
        BarStat(label: weeklyLabel, window: snapshot.weekly?.current(at: service.now), tint: ai.tint, now: service.now, large: large)
      }
      if stacked {
        VStack(alignment: .leading, spacing: 18) { bars }
      } else {
        HStack(spacing: wide ? 36 : 16) { bars }
      }
    }
  }
}

private struct ServiceIcon: View {
  let service: AIService

  var body: some View {
    if let image = AppIconCache.icon(for: service) {
      Image(nsImage: image).resizable().interpolation(.high)
    } else {
      RoundedRectangle(cornerRadius: 8, style: .continuous).fill(service.tint.opacity(0.18))
        .overlay(Image(systemName: service.fallbackSymbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(service.tint))
    }
  }
}

private struct BarStat: View {
  let label: String
  let window: UsageWindow?
  let tint: Color
  let now: Date
  var large = false

  var body: some View {
    VStack(alignment: .leading, spacing: large ? 8 : 5) {
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Text(label).font(Theme.text(large ? 15 : 12.5, weight: .semibold)).foregroundStyle(Theme.textSecondary)
        Spacer(minLength: 4)
        HStack(alignment: .firstTextBaseline, spacing: 1) {
          Text(window.map { "\(Int($0.usedPercent.rounded()))" } ?? "—")
            .font(Theme.number(large ? 40 : 24, weight: .bold))
          Text("%").font(Theme.number(large ? 20 : 13, weight: .semibold)).opacity(0.8)
        }
        .foregroundStyle(UsageColors.color(window, tint))
      }
      UsageBar(value: (window?.usedPercent ?? 0) / 100, tint: UsageColors.color(window, tint), height: large ? 12 : 8)
      Text(UsageColors.resetText(window, now: now)).font(Theme.text(large ? 13.5 : 11.5, weight: .medium)).foregroundStyle(Theme.textTertiary).lineLimit(1)
    }
    .frame(maxWidth: .infinity)
  }
}

private enum UsageColors {
  /// The service's colour, turning amber then red as a window nears its limit.
  static func color(_ window: UsageWindow?, _ tint: Color) -> Color {
    guard let used = window?.usedPercent else { return tint }
    return used >= 90 ? Theme.critical : used >= 75 ? Theme.warning : tint
  }

  static func resetText(_ window: UsageWindow?, now: Date) -> String {
    guard let resets = window?.resetsAt else { return " " }
    let minutes = max(0, Int(resets.timeIntervalSince(now) / 60))
    let span: String
    if minutes < 60 {
      span = tr("\(minutes)분", "\(minutes)m")
    } else if minutes < 1440 {
      span = tr("\(minutes / 60)시간 \(minutes % 60)분", "\(minutes / 60)h \(minutes % 60)m")
    } else {
      span = tr("\(minutes / 1440)일 \((minutes % 1440) / 60)시간", "\(minutes / 1440)d \((minutes % 1440) / 60)h")
    }
    return tr("\(span) 후 초기화", "resets in \(span)")
  }
}
