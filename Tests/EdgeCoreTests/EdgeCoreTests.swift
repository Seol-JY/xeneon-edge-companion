import CoreGraphics
import Foundation
import Testing
@testable import EdgeCore

@Suite struct TouchReportTests {
  @Test func parsesWithReportID() {
    let r = TouchReport.parse([0x07, 0x01, 0xFF, 0x3F, 0x7F, 0x25, 0x00])
    #expect(r == TouchReport(isDown: true, x: 16383, y: 9599))
  }

  @Test func parsesWithoutReportID() {
    let r = TouchReport.parse([0x00, 0x10, 0x00, 0x20, 0x00, 0x00])
    #expect(r == TouchReport(isDown: false, x: 16, y: 32))
  }

  @Test func rejectsOtherReports() {
    #expect(TouchReport.parse([0x0D, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]) == nil)
    #expect(TouchReport.parse([0x07, 0x01]) == nil)
  }
}

@Suite struct CoordinateMapperTests {
  let bounds = CGRect(x: -2560, y: 1692, width: 2560, height: 720)

  @Test func mapsCornersInsideBounds() {
    let m = CoordinateMapper(displayBounds: bounds)
    #expect(m.map(x: 0, y: 0) == CGPoint(x: -2560, y: 1692))
    let far = m.map(x: 16383, y: 9599)
    #expect(far == CGPoint(x: -1, y: 2411))
    #expect(bounds.contains(far))
  }

  @Test func clampsOutOfRange() {
    let m = CoordinateMapper(displayBounds: bounds)
    #expect(bounds.contains(m.map(x: 20000, y: 12000)))
  }

  @Test func rotation180() {
    let m = CoordinateMapper(displayBounds: CGRect(x: 0, y: 0, width: 101, height: 11), rotation: 180)
    #expect(m.map(x: 0, y: 0) == CGPoint(x: 100, y: 10))
  }

  @Test func calibrationSolve() throws {
    let cal = try #require(TouchCalibration.solve(
      expected: CGPoint(x: 0.1, y: 0.1), touched: CGPoint(x: 0.12, y: 0.08),
      expected: CGPoint(x: 0.9, y: 0.9), touched: CGPoint(x: 0.92, y: 0.88)))
    let (x, y) = cal.apply(0.12, 0.08)
    #expect(abs(x - 0.1) < 1e-9)
    #expect(abs(y - 0.1) < 1e-9)
  }
}

@Suite struct GestureEngineTests {
  func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

  @Test func tapProducesClick() {
    var g = GestureEngine()
    #expect(g.handle(down: true, point: p(10, 10), time: 0) == [.touchBegan(p(10, 10))])
    #expect(g.handle(down: true, point: p(12, 11), time: 0.02).isEmpty)
    #expect(g.handle(down: false, point: p(12, 11), time: 0.05) == [.click(p(10, 10), clickCount: 1), .touchEnded])
  }

  @Test func doubleTap() {
    var g = GestureEngine()
    _ = g.handle(down: true, point: p(10, 10), time: 0)
    _ = g.handle(down: false, point: p(10, 10), time: 0.05)
    _ = g.handle(down: true, point: p(14, 12), time: 0.2)
    #expect(g.handle(down: false, point: p(14, 12), time: 0.25).first == .click(p(14, 12), clickCount: 2))
  }

  @Test func verticalMoveScrollsWithMomentum() {
    var g = GestureEngine()
    _ = g.handle(down: true, point: p(100, 100), time: 0)
    let began = g.handle(down: true, point: p(100, 130), time: 0.016)
    #expect(began == [.scroll(at: p(100, 100), dx: 0, dy: 30, phase: .began)])
    #expect(g.handle(down: true, point: p(100, 160), time: 0.032) == [.scroll(at: p(100, 160), dx: 0, dy: 30, phase: .changed)])
    let end = g.handle(down: false, point: p(100, 160), time: 0.04)
    #expect(end.contains(.scroll(at: p(100, 160), dx: 0, dy: 0, phase: .ended)))
    #expect(end.contains(.momentum(at: p(100, 160), dx: 0, dy: 0, phase: .began)))
    #expect(g.needsTick)
    var t = 0.04
    var ended = false
    for _ in 0 ..< 600 {
      t += 1.0 / 60
      if g.tick(now: t).contains(where: { if case .momentum(_, _, _, .ended) = $0 { return true } else { return false } }) {
        ended = true
        break
      }
    }
    #expect(ended)
    #expect(!g.needsTick)
  }

  @Test func horizontalMoveDragsWhenEnabled() {
    var cfg = GestureConfig()
    cfg.horizontalMoveDrags = true
    var g = GestureEngine(config: cfg)
    _ = g.handle(down: true, point: p(100, 100), time: 0)
    let a = g.handle(down: true, point: p(140, 102), time: 0.02)
    #expect(a == [.pointerDown(p(100, 100), clickCount: 1), .pointerDrag(p(140, 102))])
    #expect(g.handle(down: false, point: p(150, 102), time: 0.05) == [.pointerUp(p(150, 102), clickCount: 1), .touchEnded])
  }

  @Test func horizontalMoveScrollsByDefault() {
    var g = GestureEngine()
    _ = g.handle(down: true, point: p(100, 100), time: 0)
    #expect(g.handle(down: true, point: p(140, 102), time: 0.02) == [.scroll(at: p(100, 100), dx: 40, dy: 2, phase: .began)])
  }

  @Test func holdThenMoveDrags() {
    var g = GestureEngine()
    _ = g.handle(down: true, point: p(100, 100), time: 0)
    _ = g.handle(down: true, point: p(101, 100), time: 0.35)
    #expect(g.handle(down: true, point: p(140, 100), time: 0.4).first == .pointerDown(p(100, 100), clickCount: 1))
  }

  @Test func longPressRightClicksOnce() {
    var g = GestureEngine()
    _ = g.handle(down: true, point: p(50, 50), time: 0)
    #expect(g.tick(now: 0.3).isEmpty)
    _ = g.handle(down: true, point: p(51, 50), time: 0.5)
    #expect(g.tick(now: 0.6) == [.rightClick(p(50, 50))])
    #expect(g.handle(down: true, point: p(80, 50), time: 0.7).isEmpty)
    #expect(g.handle(down: false, point: p(80, 50), time: 0.8) == [.touchEnded])
  }

  /// Feeds a finger resting near `point`, sampled every 10 ms, and returns what it caused with the times.
  private func rest(_ g: inout GestureEngine, at point: CGPoint, from start: Double = 0, to end: Double) -> [(Double, GestureAction)] {
    var out: [(Double, GestureAction)] = []
    for i in Int(start * 100) ... Int(end * 100) {
      let t = Double(i) / 100
      out += g.handle(down: true, point: point, time: t).map { (t, $0) }
      out += g.tick(now: t + 0.005).map { (t, $0) }
    }
    return out
  }

  @Test func restingTwoSecondsHoldsOnceAfterTheRightClick() {
    var g = GestureEngine()
    let out = rest(&g, at: p(50, 50), to: 4)
    #expect(out.map(\.1) == [.touchBegan(p(50, 50)), .rightClick(p(50, 50)), .hold(p(50, 50))])
    #expect(abs((out.last?.0 ?? 0) - 2) < 0.02)
    #expect(g.handle(down: false, point: p(50, 50), time: 4.1) == [.touchEnded])
  }

  @Test func liftingBeforeTwoSecondsIsNoHold() {
    var g = GestureEngine()
    #expect(!rest(&g, at: p(50, 50), to: 1.9).contains { $0.1 == .hold(p(50, 50)) })
    #expect(g.handle(down: false, point: p(50, 50), time: 1.95) == [.touchEnded])
    #expect(g.tick(now: 2.5).isEmpty)
  }

  @Test func driftingIsStillAHoldButMovingAwayIsNot() {
    var g = GestureEngine()
    _ = rest(&g, at: p(50, 50), to: 1)
    #expect(rest(&g, at: p(70, 50), from: 1.01, to: 2.5).map(\.1) == [.hold(p(50, 50))])
    _ = g.handle(down: false, point: p(70, 50), time: 2.6)

    g = GestureEngine()
    _ = rest(&g, at: p(50, 50), to: 1)
    #expect(rest(&g, at: p(100, 50), from: 1.01, to: 3).isEmpty)
  }

  /// Without the right-click, touches on other apps can still click or drag after resting.
  @Test func holdLeavesTheTouchAloneWithoutRightClick() {
    var cfg = GestureConfig()
    cfg.longPressRightClick = false
    var g = GestureEngine(config: cfg)
    #expect(rest(&g, at: p(50, 50), to: 3).map(\.1) == [.touchBegan(p(50, 50)), .hold(p(50, 50))])
    #expect(g.handle(down: false, point: p(50, 50), time: 3.1) == [.click(p(50, 50), clickCount: 1), .touchEnded])
  }

  @Test func scrollingAndDraggingNeverHold() {
    var g = GestureEngine()
    _ = g.handle(down: true, point: p(50, 50), time: 0)
    _ = g.handle(down: true, point: p(50, 90), time: 0.05)
    #expect(rest(&g, at: p(50, 90), from: 0.06, to: 3).isEmpty)

    g = GestureEngine()
    _ = g.handle(down: true, point: p(50, 50), time: 0)
    _ = g.handle(down: true, point: p(90, 50), time: 0.4)
    #expect(rest(&g, at: p(90, 50), from: 0.41, to: 3).isEmpty)
  }

  @Test func watchdogReleasesDragWithoutClick() {
    var cfg = GestureConfig()
    cfg.horizontalMoveDrags = true
    var g = GestureEngine(config: cfg)
    _ = g.handle(down: true, point: p(0, 0), time: 0)
    _ = g.handle(down: true, point: p(50, 0), time: 0.02)
    let out = g.tick(now: 2)
    #expect(out == [.pointerUp(p(50, 0), clickCount: 1), .touchEnded])
  }

  @Test func watchdogDropsPendingTapSilently() {
    var g = GestureEngine()
    var cfg = GestureConfig()
    cfg.longPressRightClick = false
    g.config = cfg
    _ = g.handle(down: true, point: p(0, 0), time: 0)
    #expect(g.tick(now: 2) == [.touchEnded])
  }
}

@Suite struct DDCTests {
  @Test func setPacketMatchesKnownGood() {
    // Verified on the panel: writing blue gain 55 read back as 140/255.
    let pkt = DDCPacket.setVCP(0x1A, value: 55)
    var chk: UInt8 = 0x6E ^ 0x51
    for b in [UInt8(0x84), 0x03, 0x1A, 0x00, 55] { chk ^= b }
    #expect(pkt == [0x84, 0x03, 0x1A, 0x00, 55, chk])
  }

  @Test func getPacket() {
    let pkt = DDCPacket.getVCP(0x14)
    #expect(pkt.prefix(3) == [0x82, 0x01, 0x14])
  }

  @Test func parsesReply() {
    var reply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x16, 0x00, 0x00, 0xFF, 0x00, 0x97, 0]
    var c: UInt8 = 0x50
    for i in 0 ..< 10 { c ^= reply[i] }
    reply[10] = c
    #expect(DDCPacket.parseReply(reply, expecting: 0x16) == .success(.init(vcp: 0x16, current: 151, maximum: 255)))
    reply[10] ^= 1
    #expect(DDCPacket.parseReply(reply, expecting: 0x16) == .failure(.badChecksum))
  }

  @Test func whiteBalanceReadback() {
    #expect(WhiteBalance.fromReadback(red: 151, green: 127, blue: 139) == WhiteBalance(red: 59, green: 50, blue: 55))
    #expect(WhiteBalance(red: 150, green: -3, blue: 50) == WhiteBalance(red: 100, green: 0, blue: 50))
  }

  @Test func keepBrightnessPreset() {
    #expect(WhiteBalance.d65KeepBrightness == WhiteBalance(red: 62, green: 50, blue: 43))
    #expect(abs(WhiteBalance.d65KeepBrightness.luma - WhiteBalance.factory.luma) < 1)
  }

  @Test func scalingCapsAtFullGain() {
    #expect(WhiteBalance(red: 80, green: 40, blue: 20).scaled(by: 2) == WhiteBalance(red: 100, green: 50, blue: 25))
  }

}

@Suite struct PointerMathTests {
  // This Mac: 6K main on top, built-in to its upper left, Edge below the main display.
  let main = CGRect(x: 0, y: 0, width: 3008, height: 1692)
  let builtIn = CGRect(x: -1710, y: 0, width: 1710, height: 1107)
  let edge = CGRect(x: 273, y: 1692, width: 2560, height: 720)
  var all: [CGRect] { [main, builtIn, edge] }

  @Test func fenceClampsJustOutsideNearestEdge() {
    let p = PointerMath.fenceClamp(CGPoint(x: 400, y: 1700), fenced: edge, lastOutside: CGPoint(x: 380, y: 1650), displays: all, fallback: main)
    #expect(p == CGPoint(x: 400, y: 1691))
  }

  @Test func fenceDeepPointStillReturnsToNeighbour() {
    let p = PointerMath.fenceClamp(CGPoint(x: 1500, y: 2300), fenced: edge, lastOutside: nil, displays: all, fallback: main)
    #expect(p == CGPoint(x: 1500, y: 1691))
  }

  @Test func fenceFallsBackToMainCentre() {
    let lonely = CGRect(x: 5000, y: 5000, width: 100, height: 100)
    let p = PointerMath.fenceClamp(CGPoint(x: 5050, y: 5050), fenced: lonely, lastOutside: nil, displays: [main, lonely], fallback: main)
    #expect(p == CGPoint(x: main.midX, y: main.midY))
  }

  @Test func dockClampKeepsPointerOffEdgeBottom() {
    #expect(PointerMath.dockClamp(CGPoint(x: 1000, y: 2411), displays: all, blocked: [edge], edge: .bottom) == CGPoint(x: 1000, y: 2408))
    #expect(PointerMath.dockClamp(CGPoint(x: 1000, y: 2300), displays: all, blocked: [edge], edge: .bottom) == nil)
  }

  @Test func dockClampLeavesOtherDisplaysAlone() {
    // The Dock may still go to the built-in or the main display.
    #expect(PointerMath.dockClamp(CGPoint(x: -800, y: 1106), displays: all, blocked: [edge], edge: .bottom) == nil)
    #expect(PointerMath.dockClamp(CGPoint(x: 100, y: 1691), displays: all, blocked: [edge], edge: .bottom) == nil)
  }

  @Test func dockTriggerUsesLongestFreeStretchOfMainBottom() {
    // Main's bottom is shared with the Edge from x 273 to 2833; free stretches are 0–273 and 2833–3008.
    let p = PointerMath.dockTriggerPoint(on: main, edge: .bottom, displays: all)
    #expect(p?.y == 1691)
    #expect((p?.x ?? -1) > 100 && (p?.x ?? -1) < 180)
  }

  @Test func dockTriggerNilWhenEdgeFullyShared() {
    let top = CGRect(x: 0, y: 0, width: 100, height: 100)
    let below = CGRect(x: -50, y: 100, width: 200, height: 100)
    #expect(PointerMath.dockTriggerPoint(on: top, edge: .bottom, displays: [top, below]) == nil)
  }

  @Test func dockClampSkipsSharedEdges() {
    // The built-in's right edge touches the main display: crossing must stay possible.
    #expect(PointerMath.dockClamp(CGPoint(x: -1, y: 500), displays: all, blocked: [builtIn], edge: .right) == nil)
    // Its left edge is free, so a left Dock is kept off it.
    #expect(PointerMath.dockClamp(CGPoint(x: -1710, y: 500), displays: all, blocked: [builtIn], edge: .left) == CGPoint(x: -1707, y: 500))
  }
}

@Suite struct GridLayoutTests {
  typealias P = GridLayout.Placement

  private func size(_ columns: Int, _ rows: Int) -> WidgetSize { WidgetSize(columns: columns, rows: rows) }

  @Test func smallWidgetsFillColumnByColumn() throws {
    let p = try #require(GridLayout.pack([.small, .small, .small, .small]))
    #expect(p.map { [$0.column, $0.row] } == [[0, 0], [0, 1], [1, 0], [1, 1]])
  }

  @Test func grownPlacementCoversTheOriginalInsideTheGrid() throws {
    for target in [size(1, 1), size(3, 2), size(8, 2)] {
      for columns in 1 ... 8 { for rows in 1 ... 2 { for column in 0 ... 8 - columns { for row in 0 ... 2 - rows {
        let cell = P(index: 0, column: column, row: row, columns: columns, rows: rows)
        let grown = cell.grown(to: target)
        #expect(grown.columns >= target.columns && grown.rows >= target.rows)
        #expect(grown.column >= 0 && grown.column + grown.columns <= 8 && grown.row >= 0 && grown.row + grown.rows <= 2)
        #expect(grown.column <= column && grown.column + grown.columns >= column + columns)
        #expect(grown.row <= row && grown.row + grown.rows >= row + rows)
      } } } }
    }
  }

  @Test func sixteenSmallWidgetsFillThePage() throws {
    let p = try #require(GridLayout.pack(Array(repeating: .small, count: 16)))
    #expect(Set(p.map { [$0.column, $0.row] }).count == 16)
    for row in 0 ..< 2 { #expect(p.filter { $0.row == row }.map(\.column) == Array(0 ..< 8)) }
    #expect(GridLayout.pack(Array(repeating: .small, count: 17)) == nil)
  }

  @Test func tallTakesWholeColumn() throws {
    let p = try #require(GridLayout.pack([.tall, .small, .small]))
    #expect(p[0] == P(index: 0, column: 0, row: 0, columns: 1, rows: 2))
    #expect(p[1].column == 1 && p[2].column == 1)
  }

  @Test func wideAndLarge() throws {
    let p = try #require(GridLayout.pack([.small, .wide, .large, .small]))
    // small at (0,0); wide fits under it at (0,1); the last small takes the gap at (1,0).
    #expect(p[0] == P(index: 0, column: 0, row: 0, columns: 1, rows: 1))
    #expect(p[1] == P(index: 1, column: 0, row: 1, columns: 2, rows: 1))
    #expect(p[2] == P(index: 2, column: 2, row: 0, columns: 2, rows: 2))
    #expect(p[3] == P(index: 3, column: 1, row: 0, columns: 1, rows: 1))
  }

  @Test func widgetsCanSpanTheWholePage() {
    #expect(GridLayout.pack([size(8, 2)]) == [P(index: 0, column: 0, row: 0, columns: 8, rows: 2)])
    #expect(GridLayout.pack([size(8, 1), size(8, 1)])?.map(\.row) == [0, 1])
    #expect(GridLayout.pack([size(8, 2), .small]) == nil)
    // Enough free cells, but no row with five in a line left.
    #expect(GridLayout.pack([size(5, 1), size(5, 1), size(5, 1)]) == nil)
  }

  @Test func earlierWidgetsMakeRoomForLaterOnes() throws {
    // First-fit puts the 5×2 right after the first 2×1, leaving no two free cells in a row for the
    // last one; moving the 5×2 over by one column makes room.
    let sizes: [WidgetSize] = [.small, .wide, size(5, 2), .wide]
    let p = try #require(GridLayout.pack(sizes))
    #expect(p.map { [$0.column, $0.row] } == [[0, 0], [0, 1], [3, 0], [1, 0]])
    var cells = Set<[Int]>()
    for q in p { for c in 0 ..< q.columns { for r in 0 ..< q.rows { #expect(cells.insert([q.column + c, q.row + r]).inserted) } } }
    #expect(cells.allSatisfy { $0[0] < 8 && $0[1] < 2 })
    #expect(p.map { [$0.columns, $0.rows] } == sizes.map { [$0.columns, $0.rows] })
  }

  @Test func orderNeverDecidesWhetherAPageFits() {
    var rng = SystemRandomNumberGenerator()
    for _ in 0 ..< 300 {
      let sizes = (0 ..< Int.random(in: 1 ... 9, using: &rng)).map { _ in size(.random(in: 1 ... 5, using: &rng), .random(in: 1 ... 2, using: &rng)) }
      let fits = GridLayout.pack(sizes) != nil
      #expect((GridLayout.pack(sizes.shuffled(using: &rng)) != nil) == fits)
      if fits { #expect(GridLayout.pack(Array(sizes.dropFirst())) != nil) }
    }
  }

  @Test func emptyPage() {
    #expect(GridLayout.pack([]) == [])
    #expect(GridLayout.paginate([]) == [])
  }

  @Test func overflowContinuesOnTheNextPage() {
    #expect(GridLayout.paginate(Array(repeating: .small, count: 16)) == [0 ..< 16])
    #expect(GridLayout.paginate(Array(repeating: .small, count: 35)) == [0 ..< 16, 16 ..< 32, 32 ..< 35])
    #expect(GridLayout.paginate([.small, size(8, 2), .small]) == [0 ..< 1, 1 ..< 2, 2 ..< 3])
  }

  @Test func cellsAreEqualAndCoverThePage() {
    let cells = GridLayout.Cells(in: CGSize(width: 2532, height: 692), gap: 12)
    #expect(cells.width == 306 && cells.height == 340)
    #expect(cells.frame(column: 7, row: 1) == CGRect(x: 2226, y: 352, width: 306, height: 340))
    #expect(cells.frame(column: 0, row: 0, columns: 8, rows: 2) == CGRect(x: 0, y: 0, width: 2532, height: 692))
  }
}

@Suite struct WidgetSizeTests {
  private func decode(_ json: String) throws -> WidgetSize {
    try JSONDecoder().decode([WidgetSize].self, from: Data("[\(json)]".utf8))[0]
  }

  @Test func roundTrips() throws {
    for columns in 1 ... 8 {
      for rows in 1 ... 2 {
        let size = WidgetSize(columns: columns, rows: rows)
        #expect(try JSONDecoder().decode([WidgetSize].self, from: JSONEncoder().encode([size])) == [size])
      }
    }
  }

  @Test func readsNamesFromEarlierVersions() throws {
    #expect(try decode("\"small\"") == .small)
    #expect(try decode("\"wide\"") == .wide)
    #expect(try decode("\"tall\"") == .tall)
    #expect(try decode("\"large\"") == .large)
  }

  @Test func clampsToTheGridAndRejectsGarbage() throws {
    #expect(try decode("\"12x5\"") == WidgetSize(columns: 8, rows: 2))
    #expect(try decode("\"0x0\"") == .small)
    for bad in ["\"huge\"", "\"3x\"", "\"1x2x3\"", "3"] { #expect(throws: (any Error).self) { try decode(bad) } }
  }
}
