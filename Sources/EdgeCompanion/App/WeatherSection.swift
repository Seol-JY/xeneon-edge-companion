import EdgeCore
import MapKit
import SwiftUI

/// Finding a place: typed with suggestions, or the Mac's own location. Rows for a form section.
struct PlaceRows: View {
  @Binding var place: WeatherPlace?
  @StateObject private var finder = PlaceFinder()
  @State private var query = ""

  var body: some View {
    LabeledContent(tr("지역", "Place")) {
      if let place {
        Text(Self.label(place)).lineLimit(1)
        Button(tr("지우기", "Clear")) { self.place = nil }
      } else {
        Text(tr("선택 안 됨", "Not set")).foregroundStyle(.secondary)
      }
    }
    HStack {
      TextField(tr("지역 찾기", "Find a place"), text: $query, prompt: Text(tr("도시, 구, 동 이름", "City, district or neighborhood")))
        .onChange(of: query) { _, text in finder.suggest(text) }
      Button {
        finder.locate(done: choose)
      } label: {
        Label(tr("현재 위치 사용", "Use current location"), systemImage: "location.fill")
      }
      .disabled(finder.isLocating)
      .fixedSize()
    }
    ForEach(finder.suggestions, id: \.self) { suggestion in
      Button {
        finder.resolve(suggestion, done: choose)
      } label: {
        HStack(spacing: 8) {
          Image(systemName: "mappin.circle.fill").foregroundStyle(.secondary)
          Text(suggestion.title).lineLimit(1)
          Text(suggestion.subtitle).foregroundStyle(.secondary).lineLimit(1)
          Spacer()
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
    }
    if let problem = finder.problem {
      HStack {
        Text(Self.message(problem)).font(.caption).foregroundStyle(.orange)
        if problem == .locationDenied {
          Button(tr("시스템 설정 열기", "Open System Settings")) { Permissions.openLocationSettings() }.controlSize(.small)
        }
      }
    }
  }

  private func choose(_ found: WeatherPlace) {
    var found = found
    if found.name.isEmpty { found.name = tr("현재 위치", "Current location") }
    place = found
    query = ""
  }

  private static func label(_ place: WeatherPlace) -> String {
    place.region.isEmpty ? place.name : "\(place.name) · \(place.region)"
  }

  private static func message(_ problem: PlaceFinder.Problem) -> String {
    switch problem {
    case .search: return tr("지역을 찾지 못했어요. 인터넷 연결을 확인해 주세요.", "Couldn't find the place. Check the internet connection.")
    case .locationDenied: return tr("위치 서비스에서 EdgeCompanion을 허용해 주세요.", "Allow EdgeCompanion in Location Services.")
    case .locationUnavailable: return tr("현재 위치를 알 수 없어요. 지역을 직접 찾아 주세요.", "Couldn't get the current location. Find the place by name.")
    }
  }
}

/// One weather widget's settings: its place and where its forecast comes from. The unit and the
/// KMA key are the same for every weather widget.
struct WeatherSection: View {
  @Binding var place: WeatherPlace?
  @Binding var source: WeatherSource
  @ObservedObject private var store = SettingsStore.shared
  @State private var key = ""
  @State private var hasKey = WeatherKeychain.get(WeatherKeychain.kmaKey) != nil

  var body: some View {
    Section(tr("날씨", "Weather")) {
      PlaceRows(place: $place)
      Picker(tr("예보 출처", "Forecast from"), selection: $source) {
        Text(Self.title(.kma)).tag(WeatherSource.kma)
        Divider()
        ForEach(WeatherSource.allCases.filter { $0 != .kma }, id: \.self) { Text(Self.title($0)).tag($0) }
      }
      if source == .kma { kmaKey }
    }
    Section(tr("모든 날씨 위젯", "Every weather widget")) {
      Picker(tr("온도 단위", "Temperature unit"), selection: $store.settings.weatherUnit) {
        Text(tr("시스템 설정", "System")).tag(WeatherUnit.system)
        Text("°C").tag(WeatherUnit.celsius)
        Text("°F").tag(WeatherUnit.fahrenheit)
      }
      HStack {
        Text(tr("지역은 Apple 지도에서 찾고, 고른 지역의 좌표를 예보 출처로 보내요. Mac의 위치는 현재 위치 사용을 누를 때만 읽어요.",
                "Places are found with Apple Maps, and the chosen place's coordinates are sent to the forecast's source. The Mac's location is read only when you click Use current location."))
          .foregroundStyle(.secondary)
        Spacer()
        if source == .kma {
          Link(tr("날씨 데이터: 기상청", "Weather data by KMA"), destination: URL(string: "https://www.data.go.kr/data/15084084/openapi.do")!)
        } else {
          Link(tr("날씨 데이터: Open-Meteo.com", "Weather data by Open-Meteo.com"), destination: URL(string: "https://open-meteo.com/")!)
        }
      }
      .font(.caption)
    }
  }

  /// The data.go.kr service key for KMA, kept in the keychain.
  @ViewBuilder private var kmaKey: some View {
    LabeledContent(tr("기상청 인증키", "KMA service key")) {
      if hasKey {
        StatusLabel(tr("저장됨", "Saved"), .good)
        Button(tr("지우기", "Remove")) { saveKey(nil) }
      } else {
        SecureField("", text: $key, prompt: Text(tr("공공데이터포털 일반 인증키", "data.go.kr service key")))
          .onSubmit { saveKey(key) }
        Button(tr("저장", "Save")) { saveKey(key) }
          .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }
    HStack {
      Text(tr("한국 지역만, 3일쯤 앞까지 보여 줘요. 공공데이터포털에서 \"기상청_단기예보 조회서비스\" 활용신청을 하면 인증키를 받아요.",
              "Korea only, about three days ahead. The key comes from applying for KMA's short-term forecast service on data.go.kr."))
        .foregroundStyle(.secondary)
      Spacer()
      Link(tr("인증키 받기", "Get a key"), destination: URL(string: "https://www.data.go.kr/data/15084084/openapi.do")!)
    }
    .font(.caption)
  }

  private func saveKey(_ value: String?) {
    WeatherKeychain.set(value?.trimmingCharacters(in: .whitespacesAndNewlines), for: WeatherKeychain.kmaKey)
    hasKey = WeatherKeychain.get(WeatherKeychain.kmaKey) != nil
    key = ""
    WeatherModel.keyChanged()
  }

  private static func title(_ source: WeatherSource) -> String {
    switch source {
    case .kma: return tr("기상청 단기예보 (한국, 인증키 필요)", "KMA short-term forecast (Korea, needs a key)")
    case .auto: return tr("Open-Meteo 자동 (지역에 맞는 모델)", "Open-Meteo automatic (best for the place)")
    case .ecmwf: return tr("ECMWF IFS (유럽)", "ECMWF IFS (Europe)")
    case .gfs: return tr("NOAA GFS (미국)", "NOAA GFS (United States)")
    case .jma: return tr("JMA (일본, 강수 확률 없음)", "JMA (Japan, no chance of rain)")
    case .icon: return tr("DWD ICON (독일)", "DWD ICON (Germany)")
    case .gem: return tr("GEM (캐나다)", "GEM (Canada)")
    }
  }
}
