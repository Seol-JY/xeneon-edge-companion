import Foundation
import Testing
@testable import EdgeCore

@Suite struct ClockTests {
  private func date(_ iso: String) throws -> Date { try #require(ISO8601DateFormatter().date(from: iso)) }
  private func zone(_ id: String) throws -> TimeZone { try #require(TimeZone(identifier: id)) }

  @Test func formatsHours() throws {
    let expected = [(0, "12:05", "00:05"), (9, "9:05", "09:05"), (12, "12:05", "12:05"), (23, "11:05", "23:05")]
    for (hour, twelve, twentyFour) in expected {
      let time = ClockTime(try date("2024-01-01T00:05:09Z").addingTimeInterval(Double(hour) * 3600), timeZone: .gmt)
      #expect(time.text(twelveHour: true) == twelve)
      #expect(time.text(twelveHour: false) == twentyFour)
      #expect(time.secondText == "09")
      #expect(time.isPM == (hour >= 12))
    }
  }

  @Test func followsTheLocaleForSystemHours() {
    #expect(ClockHours.system.isTwelveHour(locale: Locale(identifier: "en_US")))
    #expect(!ClockHours.system.isTwelveHour(locale: Locale(identifier: "de_DE")))
    #expect(ClockHours.twelve.isTwelveHour(locale: Locale(identifier: "de_DE")))
    #expect(!ClockHours.twentyFour.isTwelveHour(locale: Locale(identifier: "en_US")))
  }

  @Test func placesHands() throws {
    let time = ClockTime(try date("2024-01-01T15:30:30Z"), timeZone: .gmt)
    #expect(time.hourAngle == 105)
    #expect(time.minuteAngle == 183)
    #expect(time.secondAngle == 180)
  }

  @Test func splitsDigitsIntoBits() throws {
    let time = ClockTime(try date("2024-01-01T23:59:58Z"), timeZone: .gmt)
    let bits = time.binaryColumns(twelveHour: false, seconds: true).map { $0.map { $0 ? "1" : "0" }.joined() }
    #expect(bits == ["10", "0011", "101", "1001", "101", "1000"])
    #expect(time.binaryColumns(twelveHour: true, seconds: false).count == 4)
  }

  @Test func countsWeeksAndDays() throws {
    #expect(ClockCalendar.week(try date("2021-01-03T12:00:00Z"), timeZone: .gmt) == 53)
    #expect(ClockCalendar.week(try date("2024-12-30T12:00:00Z"), timeZone: .gmt) == 1)
    #expect(ClockCalendar.dayOfYear(try date("2024-12-31T12:00:00Z"), timeZone: .gmt) == (366, 366))
    #expect(ClockCalendar.dayOfYear(try date("2025-03-01T12:00:00Z"), timeZone: .gmt) == (60, 365))
  }

  @Test func describesZones() throws {
    let newYear = try date("2024-01-01T20:00:00Z")
    #expect(ClockCalendar.offset(try zone("Asia/Kolkata"), at: newYear) == "UTC+5:30")
    #expect(ClockCalendar.offset(try zone("America/New_York"), at: newYear) == "UTC\u{2212}5")
    #expect(ClockCalendar.offset(.gmt, at: newYear) == "UTC")
    #expect(ClockCalendar.dayDifference(try zone("Asia/Seoul"), from: try zone("America/New_York"), at: newYear) == 1)
    #expect(ClockCalendar.dayDifference(try zone("America/New_York"), from: try zone("Asia/Seoul"), at: newYear) == -1)
    #expect(ClockCalendar.city("America/Argentina/Buenos_Aires") == "Buenos Aires")
  }

  @Test func findsSunriseAndSunset() throws {
    func check(_ times: SunTimes, _ rise: String, _ set: String) throws {
      guard case let .day(sunrise, sunset) = times else {
        Issue.record("no sunrise")
        return
      }
      #expect(abs(sunrise.timeIntervalSince(try date(rise))) < 150)
      #expect(abs(sunset.timeIntervalSince(try date(set))) < 150)
    }
    let newYork = SunTimes(on: try date("2024-03-20T16:00:00Z"), latitude: 40.7128, longitude: -74.006, timeZone: try zone("America/New_York"))
    try check(newYork, "2024-03-20T10:59:00Z", "2024-03-20T23:08:00Z")
    // Sunrise falls on the previous UTC day.
    let seoul = SunTimes(on: try date("2024-06-21T03:00:00Z"), latitude: 37.5665, longitude: 126.978, timeZone: try zone("Asia/Seoul"))
    try check(seoul, "2024-06-20T20:11:00Z", "2024-06-21T10:57:00Z")
    let oslo = try zone("Europe/Oslo")
    #expect(SunTimes(on: try date("2024-12-21T12:00:00Z"), latitude: 69.65, longitude: 18.96, timeZone: oslo) == .alwaysDown)
    #expect(SunTimes(on: try date("2024-06-21T12:00:00Z"), latitude: 69.65, longitude: 18.96, timeZone: oslo) == .alwaysUp)
  }

  @Test func namesMoonPhases() throws {
    #expect(MoonPhase(at: try date("2024-01-25T17:54:00Z")) == .full)
    #expect(MoonPhase(at: try date("2024-04-08T18:21:00Z")) == .new)
    #expect(MoonPhase(at: try date("2024-05-15T11:48:00Z")) == .firstQuarter)
  }

  @Test func keepsOtherOptionsWhenOneIsUnknown() throws {
    let json = #"{"style":"sundial","analogStyle":"cuckoo","hours":"twelve","details":["moon","tides"],"zones":["Asia/Seoul","Mars/Olympus"]}"#
    let options = try JSONDecoder().decode(ClockOptions.self, from: Data(json.utf8))
    #expect(options.style == .digital)
    #expect(options.analogStyle == .classic)
    #expect(options.hours == .twelve)
    #expect(options.showSeconds)
    #expect(options.details == [.moon])
    #expect(options.zones == ["Asia/Seoul"])
    var all = ClockOptions()
    all.style = .flip
    all.analogStyle = .railway
    all.details = []
    #expect(try JSONDecoder().decode(ClockOptions.self, from: JSONEncoder().encode(all)) == all)
  }

  @Test func keepsTheClassicDialForSettingsSavedBeforeTheOthers() throws {
    let options = try JSONDecoder().decode(ClockOptions.self, from: Data(#"{"style":"analog","showSeconds":false}"#.utf8))
    #expect(options.style == .analog)
    #expect(options.analogStyle == .classic)
    #expect(!options.showSeconds)
  }
}
