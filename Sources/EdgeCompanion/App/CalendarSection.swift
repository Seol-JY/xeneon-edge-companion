import SwiftUI

/// Settings → Dashboard → Calendar widget: access, and which calendars to show.
struct CalendarSection: View {
  @ObservedObject var store: SettingsStore
  @ObservedObject private var model = CalendarModel.shared

  var body: some View {
    Section(tr("캘린더 위젯", "Calendar widget")) {
      if model.access == .allowed {
        ForEach(model.sources) { source in
          Toggle(isOn: shown(source.id)) {
            HStack(spacing: 8) {
              Circle().fill(Color(source.color)).frame(width: 9, height: 9)
              Text(source.title).lineLimit(1)
              Text(source.account).foregroundStyle(.secondary).lineLimit(1)
            }
          }
        }
      } else {
        LabeledContent(tr("캘린더 접근", "Calendar access")) {
          Button(model.access == .denied ? tr("시스템 설정 열기", "Open System Settings") : tr("허용하기…", "Allow…")) { model.requestAccess() }
        }
      }
      Text(tr("캘린더 앱에 있는 계정(iCloud, Google, Exchange 등)의 일정을 읽기만 해요. 계정은 시스템 설정 → 인터넷 계정에서 추가해요.",
              "Reads events from the accounts in the Calendar app (iCloud, Google, Exchange and others) and never changes them. Add accounts in System Settings → Internet Accounts."))
        .font(.caption).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .onAppear { model.loadSources() }
  }

  private func shown(_ id: String) -> Binding<Bool> {
    Binding {
      !store.settings.hiddenCalendars.contains(id)
    } set: { show in
      store.settings.hiddenCalendars.removeAll { $0 == id }
      if !show { store.settings.hiddenCalendars.append(id) }
    }
  }
}
