import AppKit
import EdgeCore
import SwiftUI

/// Settings as a sidebar of panes: the app's own, then one per widget that has something to set.
struct SettingsView: View {
  let app: AppDelegate
  @ObservedObject var store: SettingsStore
  @ObservedObject var model: AppModel
  @ObservedObject var touch: TouchController
  @ObservedObject var color: ColorService
  @ObservedObject var kiosk: KioskController
  @State private var pane: SettingsPane? = .general

  static let size = CGSize(width: 920, height: 720)

  var body: some View {
    HStack(spacing: 0) {
      List(selection: $pane) {
        Section {
          row(.general)
          row(.touch)
          row(.color)
        }
        Section(tr("대시보드", "Dashboard")) {
          row(.layout)
          row(.notifications)
        }
        Section(tr("위젯", "Widgets")) {
          // Widgets on the dashboard first; the rest can be set up ahead of placing them.
          ForEach(SettingsPane.widgets.filter(placed.contains) + SettingsPane.widgets.filter { !placed.contains($0) }) { kind in
            row(.widget(kind), dimmed: !placed.contains(kind))
          }
        }
        Section {
          row(.diagnostics)
        }
      }
      .listStyle(.sidebar)
      .frame(width: 210)
      Divider()
      detail.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .frame(width: Self.size.width, height: Self.size.height)
  }

  private var placed: Set<WidgetKind> { Set(store.settings.pages.flatMap { $0.slots.map(\.kind) }) }

  private func row(_ pane: SettingsPane, dimmed: Bool = false) -> some View {
    Label(pane.title, systemImage: pane.symbol)
      .foregroundStyle(dimmed ? .secondary : .primary)
      .tag(pane)
  }

  @ViewBuilder private var detail: some View {
    switch pane ?? .general {
    case .general: GeneralTab(app: app, store: store, model: model)
    case .touch: TouchTab(app: app, store: store, touch: touch)
    case .color: ColorTab(store: store, model: model, color: color)
    case .layout:
      Form {
        Section(tr("위젯 배치", "Widget layout")) {
          LayoutEditor(store: store) { pane = .widget($0) }
        }
      }
      .formStyle(.grouped)
    case .notifications:
      Form { NotificationSection(store: store) }.formStyle(.grouped)
    case let .widget(kind):
      Form {
        switch kind {
        case .clock: ClockSection(store: store)
        case .weather: WeatherSection()
        case .calendar: CalendarSection(store: store)
        case .aiUsage: UsageSection()
        case .web: WebPageSection(store: store)
        case .discord: DiscordSection(store: store)
        case .launcher: LauncherSection(store: store)
        case .terminal: TerminalSection(store: store)
        default: EmptyView()
        }
        if !placed.contains(kind) {
          Section {
            LabeledContent {
              Button(tr("배치 열기", "Open layout")) { pane = .layout }
            } label: {
              SettingLabel(tr("아직 대시보드에 없어요", "Not on the dashboard yet"),
                           tr("위젯 배치에서 추가하면 Edge에 나와요.", "Add it in the widget layout to show it on the Edge."))
            }
          }
        }
      }
      .formStyle(.grouped)
      // Each widget's section keeps its own state, so one pane's drafts don't leak into the next.
      .id(kind)
    case .diagnostics: DiagnosticsTab(model: model, touch: touch).padding(20)
    }
  }
}

enum SettingsPane: Hashable {
  case general, touch, color, layout, notifications, diagnostics
  case widget(WidgetKind)

  /// The widgets with settings of their own, in the order they are listed.
  static let widgets: [WidgetKind] = [.clock, .weather, .calendar, .aiUsage, .web, .discord, .launcher, .terminal]

  var title: String {
    switch self {
    case .general: return tr("일반", "General")
    case .touch: return tr("터치", "Touch")
    case .color: return tr("색상", "Color")
    case .layout: return tr("위젯 배치", "Widget layout")
    case .notifications: return tr("알림", "Notifications")
    case .diagnostics: return tr("진단", "Diagnostics")
    case let .widget(kind): return kind.title
    }
  }

  var symbol: String {
    switch self {
    case .general: return "gearshape"
    case .touch: return "hand.point.up.left"
    case .color: return "paintpalette"
    case .layout: return "rectangle.split.3x1"
    case .notifications: return "bell"
    case .diagnostics: return "stethoscope"
    case let .widget(kind): return kind.symbol
    }
  }
}

// MARK: - Shared pieces

/// A setting's name with a line under it saying what it does, in place of one long label.
struct SettingLabel: View {
  let title: String
  let detail: String

  init(_ title: String, _ detail: String) {
    self.title = title
    self.detail = detail
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title)
      Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }
}

/// How something stands, the same way everywhere: a dot in the state's colour and a few words.
struct StatusLabel: View {
  enum State { case good, attention, idle }

  let text: String
  let state: State

  init(_ text: String, _ state: State) {
    self.text = text
    self.state = state
  }

  var body: some View {
    HStack(spacing: 6) {
      Circle().fill(tint).frame(width: 8, height: 8)
      Text(text).foregroundStyle(state == .idle ? .secondary : .primary).lineLimit(2)
    }
  }

  private var tint: Color {
    switch state {
    case .good: return .green
    case .attention: return .orange
    case .idle: return Color.secondary.opacity(0.6)
    }
  }
}

// MARK: - General

private struct GeneralTab: View {
  let app: AppDelegate
  @ObservedObject var store: SettingsStore
  @ObservedObject var model: AppModel
  @State private var launchAtLogin = false

  var body: some View {
    Form {
      Section("XENEON EDGE") {
        LabeledContent(tr("상태", "Status")) { StatusLabel(edgeStatus, edgeState) }
        if let d = model.edgeState.display {
          LabeledContent(tr("시리얼", "Serial"), value: d.serial ?? tr("알 수 없음", "Unknown"))
          LabeledContent(tr("배치", "Arrangement"), value: "\(Int(d.bounds.minX)), \(Int(d.bounds.minY))  ·  \(Int(d.bounds.width))×\(Int(d.bounds.height)) pt")
        }
      }
      Section(tr("Edge 모드", "Edge mode")) {
        Picker(tr("Edge 모드", "Edge mode"), selection: $store.settings.dashboardEnabled) {
          Text(tr("대시보드", "Dashboard")).tag(true)
          Text(tr("일반 모니터", "Regular display")).tag(false)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        Text(store.settings.dashboardEnabled
          ? tr("Edge를 대시보드 전용으로 써요.", "Uses the Edge as a dedicated dashboard.")
          : tr("Edge를 일반 모니터로 써요.", "Uses the Edge as a regular display."))
          .font(.caption).foregroundStyle(.secondary)
        if store.settings.dashboardEnabled {
          Toggle(tr("마우스 커서가 Edge로 못 들어가게", "Keep the mouse pointer off the Edge"), isOn: $store.settings.mouseFenceEnabled)
          Toggle(isOn: $store.settings.fenceBypassWithOption) {
            SettingLabel(tr("Option 키로 들여보내기", "Let it in with Option"),
                         tr("Option을 누른 채 들어가면 나올 때까지 커서가 자유로워요.", "Entering with Option held lets the pointer roam until it leaves."))
          }
          .disabled(!store.settings.mouseFenceEnabled)
          .padding(.leading, 18)
          Toggle(tr("Edge로 간 다른 앱 창을 메인 화면으로 옮기기", "Move other apps' windows off the Edge"), isOn: $store.settings.evictWindows)
        }
      }
      Section(tr("디스플레이", "Display")) {
        Toggle(tr("Dock이 Edge로 가지 않게", "Keep the Dock off the Edge"), isOn: $store.settings.dockLockEnabled)
        Toggle(tr("연결될 때 2560×720 기본 해상도 유지", "Keep the native 2560×720 resolution on connect"), isOn: $store.settings.ensureNativeResolution)
      }
      Section(tr("권한", "Permissions")) {
        PermissionRow(title: tr("입력 모니터링", "Input Monitoring"), detail: tr("터치 장치를 읽는 데 필요해요", "Needed to read the touch controller"), granted: model.canListen) {
          Permissions.requestListen()
          Permissions.openInputMonitoringSettings()
        }
        PermissionRow(title: tr("손쉬운 사용", "Accessibility"), detail: tr("다른 앱 터치, 마우스 차단, 창 이동에 필요해요", "Needed for touching other apps, the pointer guard and moving windows"), granted: model.canPostEvents) {
          Permissions.requestAccessibility()
          Permissions.openAccessibilitySettings()
        }
      }
      Section(tr("앱", "App")) {
        Toggle(tr("로그인 시 실행", "Launch at login"), isOn: Binding(get: { launchAtLogin }, set: { app.launchAtLogin = $0; launchAtLogin = app.launchAtLogin }))
        Picker(tr("언어", "Language"), selection: $store.settings.language) {
          Text(tr("시스템 설정", "System")).tag(AppLanguage.system)
          Text("English").tag(AppLanguage.en)
          Text("한국어").tag(AppLanguage.ko)
        }
      }
    }
    .formStyle(.grouped)
    .onAppear { launchAtLogin = app.launchAtLogin }
  }

  private var edgeState: StatusLabel.State {
    switch model.edgeState {
    case .disconnected: return .attention
    case .connected: return .good
    case .suspended: return .idle
    }
  }

  private var edgeStatus: String {
    switch model.edgeState {
    case .disconnected: return tr("연결 안 됨", "Not connected")
    case let .connected(d, _): return tr("연결됨", "Connected") + " · \(Int(d.pixelSize.width))×\(Int(d.pixelSize.height)) px"
    case .suspended: return tr("대기 중 (잠자기 또는 잠금)", "Idle (asleep or locked)")
    }
  }
}

private struct PermissionRow: View {
  let title: String
  let detail: String
  let granted: Bool
  let request: () -> Void

  var body: some View {
    HStack {
      SettingLabel(title, detail)
      Spacer()
      StatusLabel(granted ? tr("허용됨", "Allowed") : tr("필요해요", "Needed"), granted ? .good : .attention)
      if !granted { Button(tr("허용하기…", "Allow…"), action: request) }
    }
  }
}

// MARK: - Touch

private struct TouchTab: View {
  let app: AppDelegate
  @ObservedObject var store: SettingsStore
  @ObservedObject var touch: TouchController

  var body: some View {
    Form {
      Section(tr("터치", "Touch")) {
        Toggle(tr("터치 사용", "Enable touch"), isOn: $store.settings.touchEnabled)
        LabeledContent(tr("상태", "Status")) { StatusLabel(status, statusState) }
        if touch.availability == .active || touch.reportRate > 0 {
          LabeledContent(tr("리포트 속도", "Report rate"), value: "\(Int(touch.reportRate)) Hz")
        }
        if let p = touch.lastTouchPoint {
          LabeledContent(tr("마지막 터치", "Last touch"), value: "\(Int(p.x)), \(Int(p.y))")
        }
        HStack {
          Button(tr("터치 테스트 열기", "Open touch test")) { app.openTouchTest() }
            .disabled(touch.availability != .active && touch.availability != .needsAccessibility)
          Button(tr("터치 장치 다시 연결", "Reconnect touch controller")) { app.reacquireTouch() }
        }
      }
      Section(tr("제스처", "Gestures")) {
        Toggle(tr("길게 누르면 우클릭", "Long press to right-click"), isOn: $store.settings.longPressRightClick)
        Toggle(isOn: $store.settings.horizontalMoveDrags) {
          SettingLabel(tr("가로로 끌면 드래그", "Horizontal drag presses"),
                       tr("슬라이더를 움직일 때 써요. 끄면 가로로 스크롤해요.", "For moving sliders. Off, it scrolls sideways."))
        }
        Toggle(tr("관성 스크롤", "Momentum scrolling"), isOn: $store.settings.momentumScrolling)
        LabeledContent(tr("스크롤 속도", "Scroll speed")) {
          Slider(value: $store.settings.scrollSpeed, in: 0.5 ... 3, step: 0.1)
            .frame(width: 220)
          Text(String(format: "%.1f×", store.settings.scrollSpeed)).monospacedDigit().frame(width: 44)
        }
        Toggle(tr("다른 앱을 터치한 뒤 커서를 원래 자리로", "Return the cursor after touching other apps"), isOn: $store.settings.restoreCursorAfterTouch)
      }
      Section {
        Text(tr(
          "멀티터치는 macOS에서 패널 펌웨어가 켜 주지 않아서 지원하지 않아요. 대신 한 손가락으로 끌면 스크롤, 길게 누르면 우클릭이에요. 잠깐 누르고 있다가 끌면 드래그가 돼요.",
          "Multi-touch isn't available because the panel firmware doesn't enable it on macOS. Drag with one finger to scroll, long press to right-click, and hold briefly before moving to drag."
        ))
        .font(.callout)
        .foregroundStyle(.secondary)
      }
    }
    .formStyle(.grouped)
  }

  private var statusState: StatusLabel.State {
    switch touch.availability {
    case .active: return .good
    case .disabled, .noDisplay, .waiting: return .idle
    case .needsInputMonitoring, .needsAccessibility, .busy, .failed: return .attention
    }
  }

  private var status: String {
    switch touch.availability {
    case .disabled: return tr("꺼짐", "Off")
    case .noDisplay: return tr("Edge 디스플레이 없음", "No Edge display")
    case .needsInputMonitoring: return tr("입력 모니터링 권한이 필요해요", "Needs Input Monitoring permission")
    case .needsAccessibility: return tr("대시보드만 터치 가능 (손쉬운 사용 권한 필요)", "Dashboard only (needs Accessibility permission)")
    case .busy: return tr("다른 앱이 터치 장치를 쓰고 있어요", "Another app is using the touch controller")
    case .waiting: return tr("장치를 기다리는 중", "Waiting for the device")
    case .active: return tr("동작 중", "Active")
    case let .failed(msg): return tr("오류", "Error") + ": \(msg)"
    }
  }
}

// MARK: - Color

private struct ColorTab: View {
  @ObservedObject var store: SettingsStore
  @ObservedObject var model: AppModel
  @ObservedObject var color: ColorService
  @State private var red = 50.0
  @State private var green = 41.0
  @State private var blue = 35.0

  var body: some View {
    Form {
      if let d = model.edgeState.display {
        Section(tr("패널 화이트 밸런스 (DDC 하드웨어 게인)", "Panel white balance (DDC hardware gains)")) {
          LabeledContent(tr("현재 패널 값", "Panel now"), value: panelText)
          gainSlider(tr("빨강", "Red"), $red, .red)
          gainSlider(tr("초록", "Green"), $green, .green)
          gainSlider(tr("파랑", "Blue"), $blue, .blue)
          HStack {
            Button(tr("적용", "Apply")) { save(d, WhiteBalance(red: Int(red), green: Int(green), blue: Int(blue))) }
              .keyboardShortcut(.defaultAction)
            Spacer()
            statusView
          }
        }
        Section(tr("프리셋", "Presets")) {
          HStack {
            Button("D65") { save(d, .tunedD65) }
            Button(tr("공장 초기값", "Factory")) {
              let original = store.profile(for: d.profileKey).originalWhiteBalance ?? .factory
              store.updateProfile(for: d.profileKey) { $0.whiteBalance = original }
              load(d)
              color.restoreOriginal()
            }
          }
          Toggle(tr("Edge가 연결될 때마다 이 값 적용", "Apply these values whenever the Edge connects"), isOn: Binding(
            get: { store.profile(for: d.profileKey).applyColorOnConnect },
            set: { v in store.updateProfile(for: d.profileKey) { $0.applyColorOnConnect = v } }
          ))
        }
      } else {
        Text(tr("XENEON EDGE가 연결되면 조절할 수 있어요.", "Available when the XENEON EDGE is connected.")).foregroundStyle(.secondary)
      }
    }
    .formStyle(.grouped)
    .onAppear {
      if let d = model.edgeState.display {
        load(d)
        color.syncFromPanel()
      }
    }
  }

  private var panelText: String {
    guard let b = color.panelBalance else { return tr("읽는 중…", "Reading…") }
    let preset = color.panelPreset.map { $0 == EdgeVCP.userPreset ? "User 1" : tr("프리셋", "Preset") + " \($0)" } ?? "?"
    return "R\(b.red) G\(b.green) B\(b.blue) · \(preset)"
  }

  @ViewBuilder private var statusView: some View {
    switch color.status {
    case .idle, .applied: EmptyView()
    case .working: ProgressView().controlSize(.small)
    case let .failed(msg): Label(msg, systemImage: "xmark.octagon").foregroundStyle(.red).lineLimit(1)
    }
  }

  private func gainSlider(_ title: String, _ value: Binding<Double>, _ tint: Color) -> some View {
    LabeledContent(title) {
      Slider(value: value, in: 0 ... 100, step: 1).tint(tint).frame(width: 300)
      Text("\(Int(value.wrappedValue))").monospacedDigit().frame(width: 32, alignment: .trailing)
    }
  }

  private func load(_ d: EdgeDisplay) {
    let wb = store.profile(for: d.profileKey).whiteBalance
    red = Double(wb.red)
    green = Double(wb.green)
    blue = Double(wb.blue)
  }

  private func save(_ d: EdgeDisplay, _ wb: WhiteBalance) {
    store.updateProfile(for: d.profileKey) { $0.whiteBalance = wb }
    load(d)
    color.apply(wb)
  }
}

// MARK: - Dashboard

private struct TerminalSection: View {
  @ObservedObject var store: SettingsStore

  var body: some View {
    Section(tr("터미널", "Terminal")) {
      Text(tr("배치 편집기에서 터미널 위젯을 하나 추가할 수 있어요. 높이는 전체 높이로 고정되며, 너비는 여기서 조절해요.", "Add one terminal widget in the layout editor. Its height fills the dashboard; adjust its width here."))
        .font(.caption).foregroundStyle(.secondary)
      LabeledContent(tr("너비", "Width")) {
        Slider(value: $store.settings.terminalWidth, in: 600 ... 1900, step: 20).frame(width: 260)
        Text("\(Int(store.settings.terminalWidth)) pt").monospacedDigit().frame(width: 64)
      }
      LabeledContent(tr("글자 크기", "Font size")) {
        Stepper(value: $store.settings.terminalFontSize, in: 10 ... 22, step: 1) {
          Text("\(Int(store.settings.terminalFontSize)) pt").monospacedDigit()
        }
      }
      Toggle(isOn: $store.settings.terminalUseTmux) {
        SettingLabel(tr("tmux 세션으로 실행", "Run inside tmux"), tr("앱을 다시 켜도 작업이 이어져요.", "Work survives restarting the app."))
      }
      if store.settings.terminalUseTmux, TerminalSession.findTmux() != nil {
        LabeledContent(tr("다른 터미널에서 붙기", "Attach from another terminal")) {
          Text(TerminalSession.attachCommand).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
        }
      }
      if TerminalSession.findTmux() == nil {
        Text(tr("tmux가 설치돼 있지 않아서 일반 셸로 실행돼요. `brew install tmux`로 설치할 수 있어요.", "tmux isn't installed, so a plain shell runs. Install it with `brew install tmux`."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }
}

private struct NotificationSection: View {
  @ObservedObject var store: SettingsStore

  var body: some View {
    Section(tr("알림", "Notifications")) {
      Toggle(tr("Mac 알림을 Edge에 띄우기", "Show Mac notifications on the Edge"), isOn: $store.settings.notificationsEnabled)
      Text(tr("알림 배너가 뜨면 이를 인식해 표시해요. Mac의 설정에 따라 실제로 Mac에 배너가 뜨는 경우에만 연동돼요.",
              "When a notification banner appears, it is shown on the Edge too. Only banners macOS actually shows are picked up, following your Mac's notification settings."))
        .font(.caption).foregroundStyle(.secondary)
      if store.settings.notificationsEnabled, !Permissions.canPostEvents {
        Text(tr("손쉬운 사용 권한이 필요해요. 일반에서 허용해 주세요.", "Needs Accessibility; allow it under General."))
          .font(.caption).foregroundStyle(.orange)
      }
    }
  }
}

private struct LauncherSection: View {
  @ObservedObject var store: SettingsStore

  var body: some View {
    Section(tr("런처", "Launcher")) {
      ForEach(store.settings.launcherItems) { item in
        HStack {
          Text(item.title)
          Text(item.target).font(.caption).foregroundStyle(.secondary).lineLimit(1)
          Spacer()
          Button { store.settings.launcherItems.removeAll { $0.id == item.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
        }
      }
      Button(tr("앱 추가…", "Add app…")) { addApp() }
    }
  }

  private func addApp() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.application]
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    panel.allowsMultipleSelection = true
    guard panel.runModal() == .OK else { return }
    for url in panel.urls {
      let bundle = Bundle(url: url)
      let title = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
        ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
        ?? url.deletingPathExtension().lastPathComponent
      store.settings.launcherItems.append(LauncherItem(title: title, target: bundle?.bundleIdentifier ?? url.path))
    }
  }
}

extension WidgetKind {
  var title: String {
    switch self {
    case .terminal: return tr("터미널", "Terminal")
    case .clock: return tr("시계", "Clock")
    case .cpu: return "CPU"
    case .gpu: return "GPU"
    case .memory: return tr("메모리", "Memory")
    case .network: return tr("네트워크·디스크", "Network & disk")
    case .sensors: return tr("온도", "Thermals")
    case .battery: return tr("전원", "Power")
    case .launcher: return tr("런처", "Launcher")
    case .system: return tr("시스템", "System")
    case .aiUsage: return tr("AI 사용량", "AI usage")
    case .timer: return tr("타이머", "Timer")
    case .volume: return tr("볼륨", "Volume")
    case .sleep: return tr("잠자기", "Sleep")
    case .weather: return tr("날씨", "Weather")
    case .discord: return "Discord"
    case .spotify: return "Spotify"
    case .homeTemperature: return tr("실내 온도", "Room temperature")
    case .calendar: return tr("캘린더", "Calendar")
    case .web: return tr("웹페이지", "Web page")
    case .media: return tr("사진·영상", "Photo & video")
    case .spacer: return tr("빈 공간", "Empty space")
    }
  }
}

// MARK: - Web page widget

private struct WebPageSection: View {
  @ObservedObject var store: SettingsStore
  @State private var draft = ""

  var body: some View {
    Section(tr("웹페이지 위젯", "Web page widget")) {
      HStack {
        TextField(tr("주소", "Address"), text: $draft, prompt: Text("https://…"))
          .onSubmit(apply)
        Button(tr("적용", "Apply"), action: apply)
          .disabled(draft == store.settings.webURL)
      }
      if !draft.isEmpty, WebWidgetModel.url(from: draft) == nil {
        Text(tr("주소 형식이 올바르지 않아요", "That doesn't look like a web address")).font(.caption).foregroundStyle(.orange)
      }
      LabeledContent(tr("확대", "Zoom")) {
        Slider(value: $store.settings.webZoom, in: 0.5 ... 1.5, step: 0.05).frame(width: 260)
        Text("\(Int((store.settings.webZoom * 100).rounded()))%").monospacedDigit().frame(width: 48)
      }
      HStack {
        Text(tr("메인 화면에서 창을 엽니다 (로그인이 필요한 경우 사용)", "Opens a window on the main display (use it when you need to sign in)"))
          .font(.caption).foregroundStyle(.secondary)
        Spacer()
        Button(tr("확인하기", "Open")) { WebLoginWindow.shared.show(store.settings.webURL) }
          .disabled(WebWidgetModel.url(from: store.settings.webURL) == nil)
        Button(tr("새로고침", "Reload")) { WebWidgetModel.shared.reload() }
          .disabled(WebWidgetModel.url(from: store.settings.webURL) == nil)
      }
    }
    .onAppear { draft = store.settings.webURL }
  }

  private func apply() {
    let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.isEmpty || WebWidgetModel.url(from: trimmed) != nil else { return }
    draft = trimmed
    store.settings.webURL = trimmed
  }
}

// MARK: - Discord

/// Basic mode needs nothing. Linking the user's own Discord application (RPC is only open to an
/// app's own testers) adds the channel, members, speaking and Discord's mute controls.
private struct DiscordSection: View {
  @ObservedObject var store: SettingsStore
  @ObservedObject private var discord = DiscordController.shared
  @State private var clientID = ""
  @State private var secret = ""
  @State private var showSteps = false

  var body: some View {
    Section("Discord") {
      Text(tr("설정 없이도 Discord가 마이크를 쓰면 통화 중으로 표시해요. 아래에서 연결하면 채널, 참여자, 말하는 사람을 보여 주고 음소거, 헤드셋 음소거, 나가기를 다룰 수 있어요.",
              "Without setup, the widget shows a call whenever Discord uses the microphone. Link below to see the channel, members and who is speaking, and to mute, deafen or leave."))
        .font(.caption).foregroundStyle(.secondary)
      LabeledContent(tr("상태", "Status")) { StatusLabel(status, statusState) }
      if discord.linked {
        HStack {
          Spacer()
          Button(tr("연결 해제", "Unlink")) { discord.unlink() }
        }
      } else {
        DisclosureGroup(tr("연결 방법", "How to link"), isExpanded: $showSteps) {
          VStack(alignment: .leading, spacing: 10) {
            step(1, tr("Discord 개발자 페이지에서 New Application을 눌러 앱을 만들어요. 이름은 아무거나 괜찮아요.",
                       "On the Discord developer portal, click New Application. Any name works."))
            HStack {
              Spacer()
              Button(tr("개발자 페이지 열기", "Open developer portal")) {
                NSWorkspace.shared.open(URL(string: "https://discord.com/developers/applications")!)
              }
            }
            step(2, tr("왼쪽 OAuth2 메뉴의 Redirects에 아래 주소를 추가하고 저장해요.",
                       "Under OAuth2 → Redirects, add the address below and save."))
            HStack {
              Text(DiscordController.redirectURI).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
              Spacer()
              Button(tr("복사", "Copy")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(DiscordController.redirectURI, forType: .string)
              }
            }
            step(3, tr("같은 화면에서 Client ID를 복사하고, Reset Secret을 눌러 Client Secret을 복사해요.",
                       "On the same page, copy the Client ID, then click Reset Secret and copy the Client Secret."))
            credentialField("Client ID") {
              TextField("", text: $clientID, prompt: Text(tr("숫자로 된 ID", "A numeric ID")))
            }
            credentialField("Client Secret") {
              SecureField("", text: $secret, prompt: Text(discord.hasCredentials ? tr("저장됨 · 바꿀 때만 입력", "Saved · enter only to change") : tr("Reset Secret으로 받은 값", "From Reset Secret")))
            }
            step(4, tr("연결을 누르면 Discord 앱에 승인 창이 떠요. 승인하면 끝이에요.",
                       "Click Link and approve the prompt in the Discord app."))
            Text(tr("Client Secret과 토큰은 로그인 키체인에 저장돼요. macOS가 EdgeCompanion의 키체인 접근을 물으면 \"항상 허용\"을 눌러 주세요. 그러면 다음부터는 묻지 않아요.",
                    "The Client Secret and tokens are kept in the login keychain. If macOS asks whether EdgeCompanion may use it, click \"Always Allow\" so it won't ask again."))
              .font(.caption).foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
            HStack {
              Spacer()
              Button(tr("연결", "Link")) {
                discord.link(clientID: clientID, secret: secret)
                secret = ""
              }
              .disabled(clientID.trimmingCharacters(in: .whitespaces).isEmpty || (secret.isEmpty && !discord.hasCredentials) || !discord.running)
            }
            if !discord.running {
              Text(tr("Discord 앱을 먼저 켜 주세요.", "Open the Discord app first."))
                .font(.caption).foregroundStyle(.orange)
            }
          }
          .padding(.top, 6)
        }
      }
    }
    .onAppear {
      clientID = store.settings.discordClientID
      discord.retain()
    }
    .onDisappear { discord.release() }
  }

  /// A labelled, bordered field so the keys stand apart from the instructions around them.
  private func credentialField<Field: View>(_ label: String, @ViewBuilder field: () -> Field) -> some View {
    HStack(spacing: 10) {
      Text(label)
        .font(.callout.weight(.medium))
        .frame(width: 96, alignment: .leading)
      field()
        .textFieldStyle(.roundedBorder)
        .font(.system(.body, design: .monospaced))
        .labelsHidden()
    }
    .padding(10)
    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
  }

  private func step(_ n: Int, _ text: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Text("\(n)").font(.caption.bold()).foregroundStyle(.secondary).frame(width: 14)
      Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
    }
  }

  private var status: String {
    switch discord.link {
    case .off: return tr("기본 모드 (연결 안 됨)", "Basic (not linked)")
    case .connecting: return tr("연결하는 중…", "Connecting…")
    case .authorizing: return tr("Discord 앱에서 승인을 기다리는 중", "Waiting for approval in Discord")
    case let .ready(user): return user.isEmpty ? tr("연결됨", "Linked") : tr("연결됨 · \(user)", "Linked · \(user)")
    case let .failed(message): return tr("연결 실패: \(message)", "Failed: \(message)")
    }
  }

  private var statusState: StatusLabel.State {
    switch discord.link {
    case .ready: return .good
    case .failed: return .attention
    default: return .idle
    }
  }
}

// MARK: - Diagnostics

private struct DiagnosticsTab: View {
  @ObservedObject var model: AppModel
  @ObservedObject var touch: TouchController
  @State private var lines: [String] = Log.recentLines()

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(tr("최근 로그", "Recent log")).font(.headline)
        Spacer()
        Button(tr("새로고침", "Refresh")) { lines = Log.recentLines() }
        Button(tr("복사", "Copy")) {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        }
      }
      ScrollView {
        Text(lines.joined(separator: "\n"))
          .font(.system(size: 11, design: .monospaced))
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .background(Color(nsColor: .textBackgroundColor))
      .clipShape(RoundedRectangle(cornerRadius: 6))
    }
  }
}

// MARK: - Usage connections

private struct UsageSection: View {
  @State private var claudeConnected = ClaudeStatusLine.isConnected
  @State private var message: String?

  var body: some View {
    Section(tr("사용량", "Usage limits")) {
      HStack {
        SettingLabel("Claude Code", claudeConnected
          ? tr("응답할 때마다 상태줄이 사용량을 전해 줘요.", "The status line reports usage after each reply.")
          : tr("Claude Code 상태줄에 이 앱을 연결해요. ~/.claude/settings.json을 백업한 뒤 다시 저장해요.", "Adds this app as Claude Code's status line. ~/.claude/settings.json is backed up, then rewritten."))
        Spacer()
        StatusLabel(claudeConnected ? tr("연결됨", "Connected") : tr("연결 안 됨", "Not connected"), claudeConnected ? .good : .idle)
        Button(claudeConnected ? tr("연결 해제", "Disconnect") : tr("연결", "Connect")) { toggleClaude() }
      }
      if let message { Text(message).font(.caption).foregroundStyle(.orange) }
      HStack {
        SettingLabel("Codex", CodexUsage.findBinary().map { tr("Codex CLI로 실시간 조회해요.", "Read live through the Codex CLI.") + " \($0)" }
          ?? tr("Codex CLI를 찾지 못했어요. 마지막 세션 기록을 보여 줘요.", "Codex CLI not found; showing the last session log."))
        Spacer()
        StatusLabel(CodexUsage.findBinary() != nil ? tr("연결됨", "Connected") : tr("기록만", "Log only"), CodexUsage.findBinary() != nil ? .good : .idle)
      }
    }
  }

  private func toggleClaude() {
    message = nil
    do {
      if claudeConnected { try ClaudeStatusLine.disconnect() } else { try ClaudeStatusLine.connect() }
    } catch ClaudeStatusLine.ConnectError.notInstalled {
      message = tr("Applications 폴더에 설치된 앱에서만 연결할 수 있어요 (scripts/build-app.sh --install).", "Connect from the app installed in Applications (scripts/build-app.sh --install).")
    } catch ClaudeStatusLine.ConnectError.otherStatusLine(let command) {
      message = tr("이미 다른 상태줄이 설정돼 있어서 바꾸지 않았어요: ", "A different status line is already set, so nothing was changed: ") + command
    } catch {
      message = "\(error)"
    }
    claudeConnected = ClaudeStatusLine.isConnected
    Task { @MainActor in UsageService.shared.reloadClaude() }
  }
}

// MARK: - Apple Home temperature

private struct HomeTemperatureSection: View {
  @ObservedObject var store: SettingsStore
  @ObservedObject private var model = HomeTemperatureModel.shared
  @State private var shortcut = ""
  @State private var label = ""

  var body: some View {
    Section(tr("실내 온도 위젯", "Room temperature widget")) {
      Toggle(tr("온도 자동 측정", "Automatically refresh temperature"), isOn: $store.settings.homeTemperatureAutoRefresh)
      Text(tr("Apple 홈의 온도를 읽는 단축어를 연결해요. 1분마다 측정하고 최근 24시간의 변화를 그래프로 보여줘요.",
              "Connect a shortcut that reads an Apple Home temperature. Readings are collected every minute, with a graph of the last 24 hours."))
        .font(.caption).foregroundStyle(.secondary)
      TextField(tr("단축어 이름", "Shortcut name"), text: $shortcut)
        .textFieldStyle(.roundedBorder)
      TextField(tr("표시 이름", "Display name"), text: $label, prompt: Text(tr("실내 온도", "Room temperature")))
        .textFieldStyle(.roundedBorder)
      HStack {
        Button(tr("단축어 열기", "Open Shortcuts")) {
          if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.shortcuts") {
            NSWorkspace.shared.open(url)
          }
        }
        Spacer()
        Button(model.isLoading ? tr("확인 중…", "Checking…") : tr("연결 확인", "Test connection")) {
          let name = shortcut.trimmingCharacters(in: .whitespacesAndNewlines)
          store.settings.homeTemperatureShortcut = name
          store.settings.homeTemperatureLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
          model.configure(shortcut: name, enabled: store.settings.homeTemperatureAutoRefresh && store.settings.dashboardEnabled && store.settings.pages.contains { $0.slots.contains { $0.kind == .homeTemperature } })
          model.refresh()
        }
        .disabled(shortcut.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isLoading)
      }
      if let error = model.error {
        Text(error).font(.caption).foregroundStyle(.orange)
      } else if let value = model.latest {
        LabeledContent(tr("마지막 측정", "Last reading")) {
          Text(String(format: "%.1f °C", value.celsius)).monospacedDigit()
          Text(value.date, style: .time).foregroundStyle(.secondary)
        }
      }
      DisclosureGroup(tr("단축어 설정 방법", "Set up the shortcut")) {
        Text(tr("단축어에서 ‘홈’의 ‘상태 가져오기’를 추가하고 온도 센서의 ‘현재 온도’를 선택해 주세요. 마지막 동작에서 온도 값을 반환하면 돼요. 처음에는 단축어 앱에서 실행해 접근을 허용한 뒤, 위에 이름을 입력하고 연결을 확인해 주세요.",
                "In Shortcuts, add Home’s Get State action and choose your temperature sensor’s Current Temperature. Return that value as the final output. Run it in Shortcuts first to allow access, then enter its name above and test the connection."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    .onAppear { shortcut = store.settings.homeTemperatureShortcut; label = store.settings.homeTemperatureLabel }
  }
}
