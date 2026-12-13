import EdgeCore
import SwiftUI

/// One clock widget's settings: the face, 12 or 24 hours, and what else it shows.
struct ClockSection: View {
  @Binding var options: ClockOptions
  /// For the weather and the sun times.
  @Binding var place: WeatherPlace?

  var body: some View {
    Section(tr("시계", "Clock")) {
      ClockStylePicker(selection: $options.style, analogStyle: options.analogStyle)
      if options.style == .analog {
        AnalogStylePicker(selection: $options.analogStyle)
      }
      Picker(tr("시간 형식", "Hours"), selection: $options.hours) {
        Text(tr("시스템 설정", "System")).tag(ClockHours.system)
        Text(tr("12시간", "12-hour")).tag(ClockHours.twelve)
        Text(tr("24시간", "24-hour")).tag(ClockHours.twentyFour)
      }
      .pickerStyle(.segmented)
      Toggle(tr("초 표시", "Show seconds"), isOn: $options.showSeconds)
      Toggle(tr("날짜 표시", "Show the date"), isOn: $options.showDate)
      ForEach(ClockDetail.allCases, id: \.self) { detail in
        Toggle(detail.title, isOn: shows(detail))
      }
      if options.details.contains(.weather) || options.details.contains(.sun) {
        PlaceRows(place: $place)
        if place == nil {
          Text(tr("날씨와 일출·일몰은 지역을 고르면 나와요.", "Weather, sunrise and sunset appear once a place is chosen."))
            .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
    Section(tr("세계 시계", "World clocks")) {
      ForEach(options.zones, id: \.self) { id in
        HStack {
          Image(systemName: "globe").foregroundStyle(.secondary)
          Text(ClockCalendar.city(id))
          Text(id).font(.caption).foregroundStyle(.secondary).lineLimit(1)
          Spacer()
          Button { options.zones.removeAll { $0 == id } } label: { Image(systemName: "minus.circle") }
            .buttonStyle(.borderless)
            .help(tr("삭제", "Remove"))
        }
      }
      Menu(tr("세계 시계 추가", "Add world clock")) {
        ForEach(Self.regions, id: \.name) { region in
          Menu(region.name) {
            ForEach(region.zones, id: \.self) { id in
              Button(Self.menuTitle(id)) { options.zones.append(id) }
                .disabled(options.zones.contains(id))
            }
          }
        }
      }
      .fixedSize()
      .disabled(options.zones.count >= ClockOptions.zoneLimit)
      Text(tr("세계 시계는 \(ClockOptions.zoneLimit)개까지 추가할 수 있어요. 작은 위젯에는 들어가는 만큼만 나와요.",
              "Up to \(ClockOptions.zoneLimit) world clocks. A small widget shows as many lines as fit."))
        .font(.caption).foregroundStyle(.secondary)
    }
  }

  private func shows(_ detail: ClockDetail) -> Binding<Bool> {
    Binding(
      get: { options.details.contains(detail) },
      set: { on in
        if on { options.details.insert(detail) } else { options.details.remove(detail) }
      })
  }

  /// "Region/City" identifiers grouped by region; the rest are old abbreviations.
  private static let regions: [(name: String, zones: [String])] = {
    let zones = TimeZone.knownTimeZoneIdentifiers.filter { $0.contains("/") }
    return Dictionary(grouping: zones) { String($0.prefix { $0 != "/" }) }
      .map { (name: $0.key, zones: $0.value.sorted()) }
      .sorted { $0.name < $1.name }
  }()

  private static func menuTitle(_ id: String) -> String {
    id.drop { $0 != "/" }.dropFirst().replacingOccurrences(of: "_", with: " ")
  }
}

extension ClockStyle {
  var title: String {
    switch self {
    case .digital: return tr("디지털", "Digital")
    case .analog: return tr("아날로그", "Analog")
    case .flip: return tr("플립", "Flip")
    case .binary: return tr("이진", "Binary")
    }
  }
}

private extension ClockDetail {
  var title: String {
    switch self {
    case .week: return tr("주차", "Week number")
    case .dayOfYear: return tr("올해의 며칠째", "Day of the year")
    case .timeZone: return tr("시간대", "Time zone")
    case .weather: return tr("현재 날씨", "Current weather")
    case .sun: return tr("일출·일몰", "Sunrise and sunset")
    case .moon: return tr("달의 모양", "Moon phase")
    }
  }
}
