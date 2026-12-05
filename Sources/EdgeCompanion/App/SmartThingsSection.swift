import AppKit
import EdgeCore
import SwiftUI

/// The SmartThings account (shared by every SmartThings widget) and this widget's location, scenes
/// and devices.
struct SmartThingsSection: View {
  @ObservedObject var store: SettingsStore
  @Binding var options: WidgetOptions
  @ObservedObject private var service = SmartThingsService.shared

  enum Method: Hashable { case app, token }

  @State private var method = Method.app
  @State private var clientID = ""
  @State private var secret = ""
  @State private var redirect = ""
  @State private var pasted = ""
  @State private var personalToken = ""
  @State private var showSteps = false
  @State private var showDevices = false

  static let cliInstall = "brew install smartthingscommunity/smartthings/smartthings"
  static let cliCreate = "smartthings smartapps:create"
  static let plansPage = URL(string: "https://developer.smartthings.com/console/service-integrations/manage-plans")!
  static let tokensPage = URL(string: "https://account.smartthings.com/tokens")!

  var body: some View {
    Section("SmartThings") {
      Text(tr("집의 SmartThings 기기를 타일로 보여 줘요. 눌러서 조명과 플러그를 켜고 끄고, 도어락을 잠그고, 밝기와 온도를 바꾸고, 장면을 실행해요. 기기 상태는 위젯이 화면에 있을 때만 1분마다 SmartThings 클라우드에서 읽어요.",
              "Shows the house's SmartThings devices as tiles: tap to switch lights and plugs, lock doors, set brightness and temperature, and run scenes. Device states are read from the SmartThings cloud once a minute, only while the widget is on screen."))
        .font(.caption).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      LabeledContent(tr("상태", "Status")) { Text(status).foregroundStyle(statusColor).multilineTextAlignment(.trailing) }
      switch service.connection {
      case .connected:
        HStack {
          Spacer()
          Button(tr("새로고침", "Refresh")) { service.refreshNow() }
          Button(tr("연결 해제", "Disconnect")) { service.disconnect() }
        }
      case .waitingForCode:
        pasteStep
      case .connecting:
        EmptyView()
      case .off, .failed:
        Picker(tr("연결 방법", "Sign in with"), selection: $method) {
          Text(tr("내 SmartThings API 앱 (Developer Plan 필요)", "Your SmartThings API app (needs a Developer Plan)")).tag(Method.app)
          Text(tr("개인 액세스 토큰", "Personal access token")).tag(Method.token)
        }
        if method == .app { appFields } else { tokenFields }
      }
    }
    .onAppear {
      clientID = store.settings.smartThingsClientID
      redirect = store.settings.smartThingsRedirectURI
      service.refreshIfStale()
    }
    if service.isConnected { widgetSection }
  }

  // MARK: Sign in with an app

  @ViewBuilder
  private var appFields: some View {
    field("Client ID") {
      TextField("", text: $clientID, prompt: Text(tr("OAuth Client Id", "OAuth Client Id")))
    }
    field("Client Secret") {
      SecureField("", text: $secret, prompt: Text(service.hasClientSecret ? tr("저장됨 · 바꿀 때만 입력", "Saved · enter only to change") : "OAuth Client Secret"))
    }
    field(tr("리디렉션 URI", "Redirect URI")) {
      TextField("", text: $redirect, prompt: Text(SmartThingsOAuth.defaultRedirectURI))
    }
    HStack {
      Text(tr("Client Secret과 토큰은 로그인 키체인에 저장돼요.", "The Client Secret and tokens are kept in the login keychain."))
        .font(.caption).foregroundStyle(.secondary)
      Spacer()
      Button(tr("SmartThings 연결", "Connect SmartThings")) {
        store.settings.smartThingsClientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let uri = redirect.trimmingCharacters(in: .whitespacesAndNewlines)
        store.settings.smartThingsRedirectURI = uri.isEmpty ? SmartThingsOAuth.defaultRedirectURI : uri
        service.beginAuthorization(secret: secret.trimmingCharacters(in: .whitespacesAndNewlines))
        secret = ""
      }
      .disabled(clientID.trimmingCharacters(in: .whitespaces).isEmpty || (secret.isEmpty && !service.hasClientSecret))
    }
    DisclosureGroup(tr("앱 만드는 방법", "How to make the app"), isExpanded: $showSteps) {
      VStack(alignment: .leading, spacing: 10) {
        step(1, tr("2026년 11월부터 API 앱을 만들려면 SmartThings 계정에 유료 Developer Plan이 있어야 해요. 요금제 페이지에서 먼저 골라요. 한 달에 API 호출 10만 번까지이고, 이 위젯은 계속 켜 둬도 그 절반이 안 돼요.",
                   "Since November 2026, making an API app needs a paid Developer Plan on the SmartThings account. Choose one on the plans page first. It allows 100,000 API calls a month; this widget uses under half of that even if left on screen."))
        Button(tr("요금제 페이지 열기", "Open the plans page")) { NSWorkspace.shared.open(Self.plansPage) }
        step(2, tr("SmartThings CLI를 설치해요.", "Install the SmartThings CLI."))
        command(Self.cliInstall)
        step(3, tr("아래 명령을 실행해 API Access 앱을 만들어요. 이름과 설명은 아무거나 괜찮고, URL 칸은 비워 둬요. 처음 실행하면 브라우저에서 SmartThings 로그인을 해요.",
                   "Run the command below to make an API Access app. Any name and description work; leave the URL fields empty. The first run signs you in to SmartThings in the browser."))
        command(Self.cliCreate)
        step(4, tr("권한(scope)은 다음을 모두 골라요: \(SmartThingsOAuth.scopes.joined(separator: ", "))",
                   "For scopes, pick all of: \(SmartThingsOAuth.scopes.joined(separator: ", "))"))
        step(5, tr("Redirect URI에는 위의 리디렉션 URI를 그대로 넣어요 (기본값 \(SmartThingsOAuth.defaultRedirectURI)).",
                   "For the redirect URI, enter the one above exactly (by default \(SmartThingsOAuth.defaultRedirectURI))."))
        step(6, tr("마지막에 나오는 OAuth Client Id와 Client Secret을 위에 붙여 넣어요. Secret은 이때 한 번만 보여요.",
                   "Paste the OAuth Client Id and Client Secret it prints at the end into the fields above. The secret is shown only this once."))
        step(7, tr("SmartThings 연결을 누르고 브라우저에서 위치를 골라 허용한 뒤, 도착한 페이지의 주소를 복사해 여기에 붙여 넣어요.",
                   "Click Connect SmartThings, pick your location and allow access in the browser, then copy the address of the page it lands on and paste it here."))
        Text(tr("httpbin.org는 받은 주소를 그대로 보여 주기만 해요. 주소 안의 코드는 한 번만 쓸 수 있고 Client Secret 없이는 쓸모가 없어요. 직접 관리하는 다른 https 주소를 써도 돼요.",
                "httpbin.org only shows the address back. The code in it works once and is useless without the Client Secret. Any other https address you control works too."))
          .font(.caption).foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(.top, 6)
    }
  }

  private var pasteStep: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(tr("브라우저에서 허용하면 리디렉션 주소로 이동해요. 주소창의 주소 전체(또는 httpbin이 보여 주는 내용)를 복사해 붙여 넣어요.",
              "After you allow access, the browser goes to the redirect address. Copy the whole address from the address bar (or what httpbin shows) and paste it here."))
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
      HStack {
        TextField("", text: $pasted, prompt: Text(SmartThingsOAuth.defaultRedirectURI + "?code=…&state=…"))
          .textFieldStyle(.roundedBorder)
          .font(.system(.body, design: .monospaced))
          .onSubmit(finish)
        Button(tr("완료", "Finish"), action: finish)
          .disabled(pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        Button(tr("취소", "Cancel")) {
          pasted = ""
          service.cancelAuthorization()
        }
      }
    }
  }

  private func finish() {
    service.finish(pasted: pasted)
    pasted = ""
  }

  // MARK: Sign in with a token

  @ViewBuilder
  private var tokenFields: some View {
    field(tr("토큰", "Token")) {
      SecureField("", text: $personalToken, prompt: Text(tr("account.smartthings.com/tokens에서 만든 토큰", "From account.smartthings.com/tokens")))
    }
    HStack {
      Button(tr("토큰 페이지 열기", "Open the tokens page")) { NSWorkspace.shared.open(Self.tokensPage) }
      Spacer()
      Button(tr("연결", "Connect")) {
        service.connect(personalToken: personalToken)
        personalToken = ""
      }
      .disabled(personalToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    Text(tr("토큰을 만들 때 기기(목록, 보기, 제어), 위치(보기), 장면(보기, 실행) 권한을 골라요. 2024년 12월 30일 이후에 만든 토큰은 24시간 뒤 만료돼서 매일 새로 붙여 넣어야 해요. SmartThings는 토큰을 테스트용으로 안내하니, 계속 쓰려면 앱으로 연결해요.",
            "When making the token, tick Devices (list, see, control), Locations (see) and Scenes (see, control). Tokens made since December 30, 2024 expire after 24 hours, so you'd paste a new one daily. SmartThings means tokens for testing; connect with an app for a lasting link."))
      .font(.caption).foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
  }

  // MARK: This widget

  private var widgetSection: some View {
    let location = options.smartThingsLocation.isEmpty ? nil : options.smartThingsLocation
    let devices = SmartThingsBoard.devices(service.devices, rooms: service.rooms, location: location, room: nil, hidden: [])
    let shown = devices.filter { !options.smartThingsHidden.contains($0.id) }.count
    return Section(tr("이 위젯", "This widget")) {
      if service.locations.count > 1 {
        Picker(tr("위치", "Location"), selection: $options.smartThingsLocation) {
          Text(tr("모든 위치", "All locations")).tag("")
          ForEach(service.locations) { Text($0.name).tag($0.id) }
        }
      }
      Toggle(tr("장면 보여 주기", "Show scenes"), isOn: $options.smartThingsScenes)
      DisclosureGroup(tr("보여 줄 기기 (\(devices.count)개 중 \(shown)개)", "Devices shown (\(shown) of \(devices.count))"), isExpanded: $showDevices) {
        if devices.isEmpty {
          Text(service.loaded ? tr("기기가 없어요", "No devices") : tr("불러오는 중…", "Loading…"))
            .font(.caption).foregroundStyle(.secondary)
        }
        ForEach(devices) { device in
          Toggle(isOn: visible(device.id)) {
            HStack {
              Text(device.label)
              if let room = device.roomID.flatMap({ r in service.rooms.first { $0.id == r }?.name }) {
                Text(room).font(.caption).foregroundStyle(.secondary)
              }
            }
          }
        }
        if !devices.isEmpty {
          HStack {
            Spacer()
            Button(tr("모두 보이기", "Show all")) { options.smartThingsHidden = [] }
              .disabled(options.smartThingsHidden.isEmpty)
          }
        }
      }
    }
  }

  private func visible(_ id: String) -> Binding<Bool> {
    Binding(
      get: { !options.smartThingsHidden.contains(id) },
      set: { show in
        options.smartThingsHidden.removeAll { $0 == id }
        if !show { options.smartThingsHidden.append(id) }
      })
  }

  // MARK: Pieces

  private func field<Field: View>(_ label: String, @ViewBuilder field: () -> Field) -> some View {
    HStack(spacing: 10) {
      Text(label)
        .font(.callout.weight(.medium))
        .frame(width: 110, alignment: .leading)
      field()
        .textFieldStyle(.roundedBorder)
        .font(.system(.body, design: .monospaced))
        .labelsHidden()
    }
    .padding(10)
    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
  }

  private func command(_ text: String) -> some View {
    HStack {
      Text(text).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
      Spacer()
      Button(tr("복사", "Copy")) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
      }
    }
    .padding(.leading, 22)
  }

  private func step(_ n: Int, _ text: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Text("\(n)").font(.caption.bold()).foregroundStyle(.secondary).frame(width: 14)
      Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
    }
  }

  private var status: String {
    switch service.connection {
    case .off: return tr("연결 안 됨", "Not connected")
    case .waitingForCode: return tr("브라우저에서 허용한 뒤 주소를 붙여 넣어 주세요", "Allow access in the browser, then paste the address")
    case .connecting: return tr("연결하는 중…", "Connecting…")
    case .connected:
      let how = service.usesPersonalToken ? tr("토큰", "token") : tr("앱", "app")
      let places = service.locations.map(\.name).filter { !$0.isEmpty }.joined(separator: ", ")
      return places.isEmpty ? tr("연결됨 (\(how))", "Connected (\(how))") : tr("연결됨 (\(how)) · \(places)", "Connected (\(how)) · \(places)")
    case let .failed(message): return tr("연결 실패: \(message)", "Failed: \(message)")
    }
  }

  private var statusColor: Color {
    switch service.connection {
    case .connected: return .green
    case .failed: return .orange
    default: return .secondary
    }
  }
}
