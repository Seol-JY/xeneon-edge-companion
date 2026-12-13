import Foundation
import Testing
@testable import EdgeCore

@Suite struct KMATests {
  private func date(_ text: String) throws -> Date {
    try #require(ISO8601DateFormatter().date(from: text))
  }

  private func reply(_ rows: [String]) -> Data {
    Data(#"{"response":{"header":{"resultCode":"00","resultMsg":"NORMAL_SERVICE"},"body":{"dataType":"JSON","items":{"item":[\#(rows.joined(separator: ","))]},"pageNo":1,"numOfRows":1500,"totalCount":\#(rows.count)}}}"#.utf8)
  }

  private func row(_ category: String, _ day: String, _ time: String, _ value: String) -> String {
    #"{"baseDate":"20261213","baseTime":"1400","category":"\#(category)","fcstDate":"\#(day)","fcstTime":"\#(time)","fcstValue":"\#(value)","nx":60,"ny":127}"#
  }

  @Test func findsGridCells() throws {
    let seoul = try #require(KMA.grid(latitude: 37.5665, longitude: 126.978))
    #expect(seoul == (60, 127))
    let busan = try #require(KMA.grid(latitude: 35.1796, longitude: 129.0756))
    #expect(busan == (98, 76))
    let jeju = try #require(KMA.grid(latitude: 33.4996, longitude: 126.5312))
    #expect(jeju == (53, 38))
    #expect(KMA.grid(latitude: 35.68, longitude: 139.69) == nil)
    #expect(KMA.grid(latitude: 40.71, longitude: -74.01) == nil)
  }

  @Test func picksIssueTimes() throws {
    #expect(KMA.forecastBase(at: try date("2026-12-13T05:30:00Z")) == KMA.Base(date: "20261213", time: "1400"))   // 14:30 KST
    #expect(KMA.forecastBase(at: try date("2026-12-13T05:05:00Z")) == KMA.Base(date: "20261213", time: "1100"))   // 14:05, not served yet
    #expect(KMA.forecastBase(at: try date("2026-12-12T16:00:00Z")) == KMA.Base(date: "20261212", time: "2300"))   // 01:00 on the 13th
    #expect(KMA.dayBase(at: try date("2026-12-13T05:30:00Z")) == KMA.Base(date: "20261213", time: "0200"))
    #expect(KMA.dayBase(at: try date("2026-12-12T16:00:00Z")) == KMA.Base(date: "20261212", time: "2300"))
    #expect(KMA.observationBase(at: try date("2026-12-13T05:30:00Z")) == KMA.Base(date: "20261213", time: "1400"))
    #expect(KMA.observationBase(at: try date("2026-12-13T05:05:00Z")) == KMA.Base(date: "20261213", time: "1300"))
  }

  @Test func buildsRequests() throws {
    let base = KMA.Base(date: "20261213", time: "1400")
    let raw = try #require(KMA.forecastURL(key: " ab+c/d== ", base: base, x: 60, y: 127))
    #expect(raw.host == "apis.data.go.kr")
    #expect(raw.absoluteString.contains("getVilageFcst?serviceKey=ab%2Bc%2Fd%3D%3D&"))
    #expect(raw.absoluteString.contains("base_date=20261213&base_time=1400&nx=60&ny=127"))
    let encoded = try #require(KMA.observationURL(key: "ab%2Bc%2Fd%3D%3D", base: base, x: 60, y: 127))
    #expect(encoded.absoluteString.contains("getUltraSrtNcst?serviceKey=ab%2Bc%2Fd%3D%3D&"))
    #expect(KMA.forecastURL(key: "  ", base: base, x: 60, y: 127) == nil)
  }

  @Test func readsReplies() throws {
    let items = try KMA.items(from: reply([row("TMP", "20261213", "1500", "6"), row("PCP", "20261213", "1500", "강수없음"), row("TMN", "20261214", "0600", "-2.0")]))
    #expect(items.count == 2)
    #expect(items[0] == KMA.Item(category: "TMP", date: try date("2026-12-13T06:00:00Z"), value: 6))
    #expect(items[1].value == -2)
    let observed = try KMA.observation(from: Data(#"{"response":{"header":{"resultCode":"00"},"body":{"items":{"item":[{"category":"T1H","obsrValue":"5.4"},{"category":"PTY","obsrValue":"0"}]}}}}"#.utf8))
    #expect(observed == ["T1H": 5.4, "PTY": 0])
  }

  @Test func tellsRefusalsApart() {
    #expect(throws: KMA.Failure.noData) { try KMA.items(from: Data(#"{"response":{"header":{"resultCode":"03","resultMsg":"NO_DATA"}}}"#.utf8)) }
    #expect(throws: KMA.Failure.key) { try KMA.items(from: Data(#"{"response":{"header":{"resultCode":"30","resultMsg":"SERVICE_KEY_IS_NOT_REGISTERED_ERROR"}}}"#.utf8)) }
    #expect(throws: KMA.Failure.key) {
      try KMA.items(from: Data("<OpenAPI_ServiceResponse><cmmMsgHeader><returnAuthMsg>SERVICE_KEY_IS_NOT_REGISTERED_ERROR</returnAuthMsg></cmmMsgHeader></OpenAPI_ServiceResponse>".utf8))
    }
    #expect(throws: URLError.self) { try KMA.items(from: Data("<html>".utf8)) }
  }

  @Test func buildsAForecast() throws {
    let now = try date("2026-12-13T05:30:00Z")   // 14:30 KST
    let seoul = WeatherPlace(name: "서울", region: "", latitude: 37.57, longitude: 126.98)
    var rows: [String] = []
    // The rest of today, dry and clear; tomorrow overcast with rain through the day.
    for hour in 15...23 {
      rows += [row("TMP", "20261213", String(format: "%02d00", hour), "\(20 - hour)"), row("SKY", "20261213", String(format: "%02d00", hour), "1"),
               row("PTY", "20261213", String(format: "%02d00", hour), "0"), row("POP", "20261213", String(format: "%02d00", hour), "0")]
    }
    for hour in 0...23 {
      rows += [row("TMP", "20261214", String(format: "%02d00", hour), "\(hour % 6)"), row("SKY", "20261214", String(format: "%02d00", hour), "4"),
               row("PTY", "20261214", String(format: "%02d00", hour), hour >= 9 ? "1" : "0"), row("POP", "20261214", String(format: "%02d00", hour), hour >= 9 ? "80" : "20")]
    }
    rows += [row("TMN", "20261214", "0600", "-1.0"), row("TMX", "20261214", "1500", "7.0"), row("TMP", "20261215", "0000", "1")]
    rows += [row("REH", "20261213", "1500", "55"), row("WSD", "20261213", "1500", "2.0")]
    let latest = try KMA.items(from: reply(rows))
    let early = try KMA.items(from: reply([row("TMN", "20261213", "0600", "-3.0"), row("TMX", "20261213", "1500", "8.0")]))

    let forecast = try KMA.forecast(latest: latest, day: early, observed: ["T1H": 6.5, "REH": 60, "WSD": 3, "PTY": 0], place: seoul, now: now)
    #expect(forecast.current.temperature == 6.5)
    #expect(forecast.current.humidity == 60)
    #expect(forecast.current.wind == 10.8)
    #expect(forecast.current.condition == .clear)
    #expect(forecast.current.isDay)
    #expect((forecast.current.apparent ?? 99) < 6.5)
    #expect(forecast.hours.count == 34)
    #expect(forecast.hours.first?.date == (try date("2026-12-13T06:00:00Z")))
    #expect(forecast.hours.first(where: { $0.date == (try? date("2026-12-13T13:00:00Z")) })?.isDay == false)   // 22:00
    // The 15th has a single hour and no low or high, so it is left out.
    #expect(forecast.days.count == 2)
    #expect(forecast.days[0].low == -3 && forecast.days[0].high == 8)
    #expect(forecast.days[0].condition == .clear)
    #expect(forecast.days[1].low == -1 && forecast.days[1].high == 7)
    #expect(forecast.days[1].condition == .rain)
    #expect(forecast.days[1].precipitation == 80)

    // Without the observation or the early forecast, the forecast's own hour stands in.
    let bare = try KMA.forecast(latest: latest, day: [], observed: [:], place: seoul, now: now)
    #expect(bare.current.temperature == 5)
    #expect(bare.days[0].high == 5 && bare.days[0].low == -3)
    #expect(throws: KMA.Failure.noData) { try KMA.forecast(latest: [], day: [], observed: [:], place: seoul, now: now) }
  }
}
