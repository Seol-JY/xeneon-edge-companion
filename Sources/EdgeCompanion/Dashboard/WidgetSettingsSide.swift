import AppKit
import EdgeCore
import SwiftUI

/// The back of a widget: its own settings, then its size and place on the page. The same settings
/// are in the Settings window; changes here apply at once.
struct WidgetSettingsSide: View {
  let slot: WidgetSlot

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
    VStack(spacing: 14) {
      header
      GeometryReader { geo in
        if slot.kind.hasOwnSettings, geo.size.width > 1000 {
          HStack(alignment: .top, spacing: 24) {
            scroll { WidgetOwnSettings(slot: slot) }
            scroll { PlacementSettings(slot: slot) }
          }
        } else {
          scroll {
            if slot.kind.hasOwnSettings { WidgetOwnSettings(slot: slot) }
            PlacementSettings(slot: slot)
          }
        }
      }
    }
    .padding(18)
    .background(shape.fill(Theme.card))
    .clipShape(shape)
    .overlay(shape.strokeBorder(Theme.cardBorder, lineWidth: 1))
    .shadow(color: .black.opacity(0.4), radius: 24, y: 8)
  }

  private var header: some View {
    HStack(spacing: 12) {
      Image(systemName: slot.kind.symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.textSecondary)
      Text(slot.kind.title).font(Theme.text(21, weight: .bold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
      Spacer()
      TouchChip(title: tr("완료", "Done"), selected: true) { WidgetFlip.shared.close() }
    }
  }

  private func scroll<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    ScrollView(.vertical) {
      VStack(alignment: .leading, spacing: 20) { content() }
        .padding(.bottom, 8)
        .frame(maxWidth: 1000)
        .frame(maxWidth: .infinity)
    }
    .scrollIndicators(.visible)
  }
}

extension WidgetKind {
  /// Whether the widget has settings besides its size and place.
  var hasOwnSettings: Bool {
    switch self {
    case .web, .media, .terminal, .launcher, .aiUsage, .discord: return true
    case .clock, .cpu, .gpu, .memory, .network, .sensors, .battery, .system, .timer, .volume, .sleep, .homeTemperature, .spacer: return false
    }
  }
}

private struct WidgetOwnSettings: View {
  let slot: WidgetSlot

  var body: some View {
    switch slot.kind {
    case .web: WebSettings()
    case .media: MediaSettings(slotID: slot.id)
    case .terminal: TerminalSettings()
    case .launcher: LauncherSettings()
    case .aiUsage: UsageSettings()
    case .discord: DiscordSettings()
    default: EmptyView()
    }
  }
}

/// For steps that need a browser, pasted keys or a Mac-sized list.
private struct OpenSettingsButton: View {
  var body: some View {
    TouchButton(title: tr("Mac에서 설정 열기", "Open Settings on the Mac"), symbol: "macwindow") {
      WidgetFlip.releaseKeyboard()
      (NSApp.delegate as? AppDelegate)?.showSettings()
    }
  }
}

// MARK: - Size and place

private struct PlacementSettings: View {
  let slot: WidgetSlot
  @ObservedObject private var store = SettingsStore.shared
  @State private var confirmingRemoval = false

  var body: some View {
    let pages = store.settings.pages
    if let pageIndex = pages.firstIndex(where: { $0.slots.contains { $0.id == slot.id } }),
       let index = pages[pageIndex].slots.firstIndex(where: { $0.id == slot.id }) {
      let page = pages[pageIndex]
      TouchGroup(title: tr("크기와 위치", "Size and place")) {
        sizeStepper(tr("너비", "Width"), slot.size.columns, page) { WidgetSize(columns: slot.size.columns + $0, rows: slot.size.rows) }
        sizeStepper(tr("높이", "Height"), slot.size.rows, page) { WidgetSize(columns: slot.size.columns, rows: slot.size.rows + $0) }
        TouchStepper(title: tr("순서", "Order"), value: "\(index + 1) / \(page.slots.count)", symbols: ("arrow.left", "arrow.right"),
                     less: index > 0 ? { store.settings.shiftWidget(slot.id, by: -1) } : nil,
                     more: index < page.slots.count - 1 ? { store.settings.shiftWidget(slot.id, by: 1) } : nil)
        if pages.count > 1 {
          TouchChoice(title: tr("페이지", "Page"), options: pages.indices.map { ("\($0 + 1)", $0) }, selection: pageIndex,
                      isEnabled: { $0 == pageIndex || pages[$0].hasRoom(for: slot.size) }) { store.settings.moveWidget(slot.id, toPage: $0) }
        }
        TouchButton(title: confirmingRemoval ? tr("한 번 더 눌러 삭제", "Tap again to remove") : tr("위젯 삭제", "Remove widget"),
                    symbol: "trash", tint: Theme.critical, action: remove)
      }
    }
  }

  private func sizeStepper(_ title: String, _ value: Int, _ page: DashboardPage, size: (Int) -> WidgetSize) -> some View {
    func step(_ delta: Int) -> (() -> Void)? {
      let target = size(delta)
      guard page.canResize(slot, to: target) else { return nil }
      return { store.settings.resizeWidget(slot.id, to: target) }
    }
    return TouchStepper(title: title, value: "\(value)", less: step(-1), more: step(1))
  }

  private func remove() {
    guard confirmingRemoval else {
      confirmingRemoval = true
      DispatchQueue.main.asyncAfter(deadline: .now() + 4) { confirmingRemoval = false }
      return
    }
    store.settings.removeWidget(slot.id)
    // A removed media widget's copied file goes too.
    MediaLibrary.prune()
  }
}

private struct RemovableRow: View {
  let title: String
  var detail: String?
  var tint: Color?
  let remove: () -> Void

  var body: some View {
    TouchRow {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).foregroundStyle(tint ?? Theme.textPrimary).lineLimit(1)
        if let detail { Text(detail).font(Theme.text(14)).foregroundStyle(Theme.textSecondary).lineLimit(1) }
      }
      Spacer(minLength: 8)
      Button(action: remove) {
        Image(systemName: "minus")
          .font(.system(size: 17, weight: .bold))
          .foregroundStyle(Theme.critical)
          .frame(width: 46, height: 46)
          .background(Circle().fill(Theme.critical.opacity(0.12)))
          .contentShape(Circle())
      }
      .buttonStyle(PressableStyle())
      .accessibilityLabel(tr("삭제", "Remove"))
    }
  }
}

// MARK: - Web page

private struct WebSettings: View {
  @ObservedObject private var store = SettingsStore.shared
  @State private var draft = ""

  var body: some View {
    let usable = WebWidgetModel.url(from: store.settings.webURL) != nil
    let zoom = store.settings.webZoom
    TouchGroup(title: tr("웹페이지", "Web page")) {
      TouchField(prompt: "https://…", text: $draft, button: tr("적용", "Apply"), submit: apply)
      if !draft.isEmpty, WebWidgetModel.url(from: draft) == nil {
        TouchNote(tr("주소 형식이 올바르지 않아요", "That doesn't look like a web address"), tint: Theme.warning)
      }
      TouchNote(tr("Mac 키보드로 입력해요.", "Type on the Mac's keyboard."))
      TouchStepper(title: tr("확대", "Zoom"), value: "\(Int((zoom * 100).rounded()))%",
                   less: zoom > 0.501 ? { setZoom(zoom - 0.05) } : nil,
                   more: zoom < 1.499 ? { setZoom(zoom + 0.05) } : nil)
      TouchButton(title: tr("새로고침", "Reload"), symbol: "arrow.clockwise") { WebWidgetModel.shared.reload() }
        .disabled(!usable)
      TouchButton(title: tr("Mac에서 로그인", "Sign in on the Mac"), symbol: "macwindow") {
        WidgetFlip.releaseKeyboard()
        WebLoginWindow.shared.show(store.settings.webURL)
      }
      .disabled(!usable)
    }
    .onAppear { draft = store.settings.webURL }
  }

  private func setZoom(_ value: Double) {
    store.settings.webZoom = min(max((value * 20).rounded() / 20, 0.5), 1.5)
  }

  private func apply() {
    let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.isEmpty || WebWidgetModel.url(from: trimmed) != nil else { return }
    draft = trimmed
    store.settings.webURL = trimmed
  }
}

// MARK: - Photo and video

private struct MediaSettings: View {
  let slotID: UUID
  @ObservedObject private var store = SettingsStore.shared

  var body: some View {
    let key = slotID.uuidString
    let item = store.settings.mediaItems[key]
    TouchGroup(title: tr("사진·영상", "Photo & video")) {
      TouchRow {
        Image(systemName: "photo").foregroundStyle(Theme.textSecondary)
        Text(item?.originalName ?? tr("파일 없음", "No file")).lineLimit(1).truncationMode(.middle)
      }
      TouchButton(title: tr("Mac에서 파일 선택…", "Choose a file on the Mac…"), symbol: "macwindow") { MediaLibrary.choose(for: slotID) }
      if let item {
        TouchChoice(title: tr("맞춤", "Fit"), options: [(tr("채우기", "Fill"), true), (tr("맞추기", "Fit"), false)],
                    selection: item.fill) { store.settings.mediaItems[key]?.fill = $0 }
      }
    }
  }
}

// MARK: - Terminal

private struct TerminalSettings: View {
  @ObservedObject private var store = SettingsStore.shared

  var body: some View {
    let size = store.settings.terminalFontSize
    TouchGroup(title: tr("터미널", "Terminal")) {
      TouchStepper(title: tr("글자 크기", "Font size"), value: "\(Int(size)) pt",
                   less: size > 10 ? { store.settings.terminalFontSize = size - 1 } : nil,
                   more: size < 22 ? { store.settings.terminalFontSize = size + 1 } : nil)
      TouchToggle(title: tr("tmux 세션으로 실행", "Run inside tmux"), isOn: $store.settings.terminalUseTmux)
      TouchNote(TerminalSession.findTmux() == nil
        ? tr("tmux가 설치돼 있지 않아서 일반 셸로 실행돼요.", "tmux isn't installed, so a plain shell runs.")
        : tr("앱을 다시 켜도 작업이 유지돼요. 다음에 터미널이 시작될 때 적용돼요.", "Work survives app restarts. Applies the next time the terminal starts."))
    }
  }
}

// MARK: - Launcher

private struct LauncherSettings: View {
  @ObservedObject private var store = SettingsStore.shared

  var body: some View {
    TouchGroup(title: tr("런처", "Launcher")) {
      ForEach(store.settings.launcherItems) { item in
        RemovableRow(title: item.title, detail: item.target) { store.settings.launcherItems.removeAll { $0.id == item.id } }
      }
      TouchButton(title: tr("Mac에서 앱 추가…", "Add apps on the Mac…"), symbol: "plus") { Launcher.addApps() }
    }
  }
}

// MARK: - Linked services

private struct UsageSettings: View {
  @State private var claudeConnected = ClaudeStatusLine.isConnected
  @State private var message: String?

  var body: some View {
    TouchGroup(title: tr("사용량", "Usage limits")) {
      TouchRow {
        Text("Claude Code")
        Spacer(minLength: 8)
        TouchChip(title: claudeConnected ? tr("연결 해제", "Disconnect") : tr("연결", "Connect"), selected: !claudeConnected) {
          message = ClaudeStatusLine.toggle()
          claudeConnected = ClaudeStatusLine.isConnected
        }
      }
      if let message { TouchNote(message, tint: Theme.warning) }
      TouchNote(claudeConnected
        ? tr("응답할 때마다 상태줄이 사용량을 전해 줘요.", "The status line reports usage after each reply.")
        : tr("Claude Code 상태줄에 이 앱을 연결해요 (~/.claude/settings.json을 백업한 뒤 다시 저장해요).", "Adds this app as Claude Code's status line (~/.claude/settings.json is backed up, then rewritten)."))
      TouchRow {
        Text("Codex")
        Spacer(minLength: 8)
        Text(CodexUsage.findBinary() == nil ? tr("마지막 세션 기록", "Last session log") : tr("실시간 조회", "Live")).foregroundStyle(Theme.textSecondary)
      }
    }
  }
}

private struct DiscordSettings: View {
  @ObservedObject private var discord = DiscordController.shared

  var body: some View {
    TouchGroup(title: "Discord") {
      TouchRow {
        Text(tr("상태", "Status"))
        Spacer(minLength: 8)
        Text(discord.linked ? tr("연결됨", "Linked") : tr("기본 모드 (연결 안 됨)", "Basic (not linked)")).foregroundStyle(Theme.textSecondary)
      }
      if discord.linked {
        TouchButton(title: tr("연결 해제", "Unlink"), symbol: "link") { discord.unlink() }
      } else {
        TouchNote(tr("연결하려면 브라우저에서 키를 복사해 와야 해서 Mac에서 설정해요.", "Linking needs keys copied from a browser, so it is set up on the Mac."))
        OpenSettingsButton()
      }
    }
  }
}
