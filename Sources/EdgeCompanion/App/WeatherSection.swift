import EdgeCore
import SwiftUI

/// Settings → Dashboard → Weather: the place, found by name, the unit and the sky.
struct WeatherSection: View {
  @ObservedObject private var store = SettingsStore.shared
  @State private var query = ""
  @State private var results: [WeatherPlace] = []
  @State private var message: String?
  @State private var searching = false

  var body: some View {
    Section(tr("날씨", "Weather")) {
      LabeledContent(tr("지역", "Place")) {
        if let place = store.settings.weatherPlace {
          Text(Self.label(place)).lineLimit(1)
          Button(tr("지우기", "Clear")) { store.settings.weatherPlace = nil }
        } else {
          Text(tr("선택 안 됨", "Not set")).foregroundStyle(.secondary)
        }
      }
      HStack {
        TextField(tr("도시 검색", "Find a city"), text: $query, prompt: Text(tr("도시 이름이나 우편번호", "City name or postal code")))
          .onSubmit(search)
        Button(tr("검색", "Search"), action: search)
          .disabled(searching || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
      ForEach(results, id: \.self) { place in
        HStack {
          Text(Self.label(place)).lineLimit(1)
          Spacer()
          Button(tr("선택", "Choose")) { choose(place) }
        }
      }
      if let message { Text(message).font(.caption).foregroundStyle(.orange) }
      Picker(tr("온도 단위", "Temperature unit"), selection: $store.settings.weatherUnit) {
        Text(tr("시스템 설정", "System")).tag(WeatherUnit.system)
        Text("°C").tag(WeatherUnit.celsius)
        Text("°F").tag(WeatherUnit.fahrenheit)
      }
      Toggle(tr("하늘 배경", "Sky background"), isOn: $store.settings.weatherSky)
      HStack {
        Text(tr("검색어와 고른 지역의 좌표를 Open-Meteo로 보내요. Mac의 위치는 쓰지 않아요.",
                "Your search and the chosen place's coordinates are sent to Open-Meteo. The Mac's location isn't used."))
          .foregroundStyle(.secondary)
        Spacer()
        Link(tr("날씨 데이터: Open-Meteo.com", "Weather data by Open-Meteo.com"), destination: URL(string: "https://open-meteo.com/")!)
      }
      .font(.caption)
    }
  }

  private func search() {
    let name = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, !searching else { return }
    searching = true
    message = nil
    results = []
    Task { @MainActor in
      defer { searching = false }
      do {
        results = try await WeatherModel.search(name)
        if results.isEmpty { message = tr("찾은 지역이 없어요", "No places found") }
      } catch {
        message = tr("검색하지 못했어요. 인터넷 연결을 확인해 주세요.", "Couldn't search. Check the internet connection.")
      }
    }
  }

  private func choose(_ place: WeatherPlace) {
    store.settings.weatherPlace = place
    results = []
    query = ""
  }

  private static func label(_ place: WeatherPlace) -> String {
    place.region.isEmpty ? place.name : "\(place.name) · \(place.region)"
  }
}
