import Foundation
import Testing
@testable import EdgeCore

@Suite struct WidgetOptionsTests {
  /// Reads the app's saved settings the way it does on launch.
  private struct Settings: Decodable {
    let shared: WidgetOptions?
    init(from decoder: Decoder) throws { shared = WidgetOptions.shared(in: decoder) }
  }

  private func shared(_ json: String) throws -> WidgetOptions? {
    try JSONDecoder().decode(Settings.self, from: Data(json.utf8)).shared
  }

  @Test func settingsFromEarlierVersionsAreTakenOver() throws {
    let options = try #require(try shared("""
    {"language": "en", "pages": [{"slots": [{"kind": "web", "size": "2x2"}]}],
     "terminalFontSize": 17, "terminalUseTmux": false, "webURL": "example.com/page", "webZoom": 0.8,
     "launcherItems": [{"id": "6F9619FF-8B86-D011-B42D-00C04FC964FF", "title": "Mail", "target": "com.apple.mail"}]}
    """))
    #expect(options.terminalFontSize == 17)
    #expect(options.terminalUseTmux == false)
    #expect(options.webURL == "example.com/page")
    #expect(options.webZoom == 0.8)
    #expect(options.launcherItems.map(\.target) == ["com.apple.mail"])
    // The session the one terminal had so far.
    #expect(options.terminalSession == "edge")
    #expect(options.smartThingsLocation.isEmpty && options.smartThingsHidden.isEmpty && options.smartThingsScenes)
  }

  @Test func anEmptiedLauncherStaysEmpty() throws {
    #expect(try #require(try shared(#"{"launcherItems": []}"#)).launcherItems.isEmpty)
  }

  @Test func settingsOfPlacedWidgetsAreNotSharedOnes() throws {
    #expect(try shared(#"{"language": "en", "pages": [{"slots": [{"kind": "launcher", "options": {"launcherItems": []}}]}]}"#) == nil)
  }

  @Test func missingAndUnreadableFieldsKeepTheirDefaults() throws {
    let options = try JSONDecoder().decode(WidgetOptions.self, from: Data(#"{"webURL": "example.com", "webZoom": "big"}"#.utf8))
    #expect(options.webURL == "example.com")
    #expect(options.webZoom == 1)
    #expect(options.launcherItems.count == 4)
  }

  @Test func optionsSurviveSaving() throws {
    var options = WidgetOptions()
    options.webURL = "example.com"
    options.terminalSession = "edge-2"
    options.launcherItems.removeLast()
    options.smartThingsLocation = "loc1"
    options.smartThingsHidden = ["d-light"]
    options.smartThingsScenes = false
    #expect(try JSONDecoder().decode(WidgetOptions.self, from: JSONEncoder().encode(options)) == options)
  }
}
