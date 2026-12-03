import EdgeCore
import SwiftUI

/// Settings → Dashboard → Weather: the place, found by name, the unit and the sky.
struct WeatherSection: View {
  @ObservedObject private var store = SettingsStore.shared

  var body: some View {
    Section(tr("날씨", "Weather")) {
      WeatherPlacePicker(place: $store.settings.weatherPlace)
      Picker(tr("온도 단위", "Temperature unit"), selection: $store.settings.weatherUnit) {
        Text(tr("시스템 설정", "System")).tag(WeatherUnit.system)
        Text("°C").tag(WeatherUnit.celsius)
        Text("°F").tag(WeatherUnit.fahrenheit)
      }
      Toggle(tr("하늘 배경", "Sky background"), isOn: $store.settings.weatherSky)
      WeatherSourceNote()
    }
  }
}

/// Settings → Color: the sky as it is now behind the dashboard, in any theme.
struct SkyBackgroundSection: View {
  @Binding var settings: AppSettings

  var body: some View {
    Section(tr("날씨와 시간에 따른 배경", "Weather and time of day background")) {
      Toggle(isOn: $settings.skyBackground) {
        Text(tr("지금 하늘을 배경으로", "Show the sky as it is now"))
        Text(tr("어느 테마에서든 테마의 배경 대신 고른 지역의 하늘을 보여줘요. 해와 달, 노을, 구름, 비, 눈, 안개, 번개가 시간과 날씨를 따라 바뀌어요. 카드와 글자 색은 테마 그대로예요.",
                "In any theme, replaces the theme's background with the sky over a place: sun and moon, dawn and dusk, clouds, rain, snow, fog and lightning, following the time and the weather. Cards and text keep the theme's colors."))
      }
      if settings.skyBackground {
        WeatherPlacePicker(place: $settings.skyPlace, unset: settings.weatherPlace.map {
          tr("위젯과 같게", "Same as the widget") + " · " + WeatherPlacePicker.label($0)
        })
        if settings.activeSkyPlace == nil {
          Text(tr("지역을 고르면 하늘이 나와요.", "The sky appears once a place is set.")).font(.caption).foregroundStyle(.orange)
        }
        WeatherSourceNote()
      }
    }
  }
}

private struct WeatherSourceNote: View {
  var body: some View {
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

private struct WeatherPlacePicker: View {
  @Binding var place: WeatherPlace?
  /// Says what is used without a place; nil for nothing.
  var unset: String?
  @State private var query = ""
  @State private var results: [WeatherPlace] = []
  @State private var message: String?
  @State private var searching = false

  var body: some View {
    LabeledContent(tr("지역", "Place")) {
      if let place {
        Text(Self.label(place)).lineLimit(1)
        Button(tr("지우기", "Clear")) { self.place = nil }
      } else {
        Text(unset ?? tr("선택 안 됨", "Not set")).foregroundStyle(.secondary).lineLimit(1)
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
    self.place = place
    results = []
    query = ""
  }

  nonisolated static func label(_ place: WeatherPlace) -> String {
    place.region.isEmpty ? place.name : "\(place.name) · \(place.region)"
  }
}
