import Foundation
import CoreGraphics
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

  @Test func holdFollowsTheRightClickOnce() {
    var g = GestureEngine()
    _ = g.handle(down: true, point: p(50, 50), time: 0)
    #expect(g.tick(now: 0.6) == [.rightClick(p(50, 50))])
    _ = g.handle(down: true, point: p(51, 50), time: 1.9)
    #expect(g.tick(now: 1.95).isEmpty)
    #expect(g.tick(now: 2.05) == [.hold(p(50, 50))])
    _ = g.handle(down: true, point: p(51, 50), time: 2.5)
    #expect(g.tick(now: 2.6).isEmpty)
    #expect(g.handle(down: false, point: p(51, 50), time: 2.7) == [.touchEnded])
  }

  @Test func holdNeedsTheFingerToStay() {
    var g = GestureEngine()
    _ = g.handle(down: true, point: p(50, 50), time: 0)
    _ = g.tick(now: 0.6)
    _ = g.handle(down: true, point: p(90, 50), time: 1.9)
    #expect(g.tick(now: 2.05).isEmpty)
  }

  @Test func holdWorksWithoutTheRightClick() {
    var cfg = GestureConfig()
    cfg.longPressRightClick = false
    var g = GestureEngine(config: cfg)
    _ = g.handle(down: true, point: p(50, 50), time: 0)
    _ = g.handle(down: true, point: p(50, 50), time: 1.9)
    #expect(g.tick(now: 2.05) == [.hold(p(50, 50))])
    // The hold is not followed by a tap.
    #expect(g.handle(down: false, point: p(50, 50), time: 2.2) == [.touchEnded])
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
  private func spot(_ c: Int, _ r: Int) -> GridSpot { GridSpot(column: c, row: r) }
  private func size(_ c: Int, _ r: Int) -> WidgetSize { WidgetSize(columns: c, rows: r) }

  /// No two widgets share a cell and none hangs off the grid.
  private func isSound(_ placements: [P]) -> Bool {
    var taken = Set<GridSpot>()
    for p in placements {
      guard GridLayout.clamped(p.spot, for: p.size) == p.spot else { return false }
      for c in 0 ..< p.size.columns { for r in 0 ..< p.size.rows where !taken.insert(spot(p.spot.column + c, p.spot.row + r)).inserted { return false } }
    }
    return true
  }

  @Test func cellsAreWholePointsOnTheEdge() {
    let cells = GridLayout.Cells(in: CGSize(width: 2536, height: 692), gap: 12)
    #expect(cells.cell == CGSize(width: 352, height: 340))
    #expect(cells.frame(spot(4, 1), size(3, 1)) == CGRect(x: 1456, y: 352, width: 1080, height: 340))
    #expect(cells.spot(at: CGPoint(x: 2535, y: 691)) == spot(6, 1))
    #expect(cells.spot(nearest: CGPoint(x: 2300, y: 300), for: size(2, 2)) == spot(5, 0))
  }

  @Test func sizesKeepTheirOldNames() throws {
    let data = try JSONEncoder().encode([WidgetSize.wide, size(3, 2), .tall])
    #expect(String(data: data, encoding: .utf8) == #"["wide","3x2","tall"]"#)
    #expect(try JSONDecoder().decode([WidgetSize].self, from: data) == [.wide, size(3, 2), .tall])
    #expect(size(12, 5) == size(7, 2))
  }

  @Test func keepsSavedSpotsAndFillsTheRest() {
    let placed = GridLayout.place([.small, .wide, .small, .tall], at: [spot(6, 1), nil, spot(6, 1), spot(9, 0)])
    #expect(placed.overflow.isEmpty)
    // The second claim on a cell and the spot off the grid count as none.
    #expect(placed.placements.map(\.spot) == [spot(6, 1), spot(0, 0), spot(0, 1), spot(2, 0)])
    #expect(isSound(placed.placements))
  }

  @Test func reportsWhatDoesNotFit() {
    let placed = GridLayout.place([size(7, 2), .small], at: [nil, nil])
    #expect(placed.placements.count == 1)
    #expect(placed.overflow == [1])
  }

  @Test func movesOntoFreeCellsWithoutTouchingOthers() throws {
    let page = [P(index: 0, spot: spot(0, 0), size: .small), P(index: 1, spot: spot(1, 0), size: .small)]
    let moved = try #require(GridLayout.moving(0, of: page, to: spot(6, 1)))
    #expect(moved.map(\.spot) == [spot(6, 1), spot(1, 0)])
  }

  @Test func widgetInTheWayStepsToTheNearestFreeCells() throws {
    let page = [P(index: 0, spot: spot(0, 0), size: .wide), P(index: 1, spot: spot(4, 1), size: .wide), P(index: 2, spot: spot(2, 0), size: .small)]
    let moved = try #require(GridLayout.moving(0, of: page, to: spot(4, 1)))
    // Just above is free, so it goes no further than that.
    #expect(moved.map(\.spot) == [spot(4, 1), spot(4, 0), spot(2, 0)])
  }

  @Test func swapsWhenOnlyTheCellsLeftAreFree() throws {
    // A full top row: the two wide widgets can only trade places.
    let page = [P(index: 0, spot: spot(0, 0), size: .wide), P(index: 1, spot: spot(2, 0), size: .wide),
                P(index: 2, spot: spot(4, 0), size: WidgetSize(columns: 3, rows: 1)), P(index: 3, spot: spot(0, 1), size: WidgetSize(columns: 7, rows: 1))]
    let moved = try #require(GridLayout.moving(0, of: page, to: spot(2, 0)))
    #expect(moved.map(\.spot) == [spot(2, 0), spot(0, 0), spot(4, 0), spot(0, 1)])
  }

  @Test func refusesAMoveThatLeavesNoRoom() {
    let page = [P(index: 0, spot: spot(0, 0), size: .small), P(index: 1, spot: spot(1, 0), size: size(6, 2))]
    #expect(GridLayout.moving(0, of: page, to: spot(3, 0)) == nil)
  }

  @Test func resizesInPlaceAndMakesRoom() throws {
    let page = [P(index: 0, spot: spot(5, 0), size: .small), P(index: 1, spot: spot(6, 0), size: .small), P(index: 2, spot: spot(5, 1), size: .small)]
    let resized = try #require(GridLayout.resizing(0, of: page, to: .large))
    #expect(resized[0] == P(index: 0, spot: spot(5, 0), size: .large))
    #expect(isSound(resized))
    // Growing past the edge shifts it back just far enough.
    let wide = try #require(GridLayout.resizing(1, of: page, to: size(3, 1)))
    #expect(wide[1].spot == spot(4, 0))
    #expect(isSound(wide))
    #expect(GridLayout.resizing(0, of: [page[0], P(index: 1, spot: spot(0, 0), size: size(5, 2))], to: size(3, 1)) == nil)
  }

  @Test func addsWhereAskedOrAtTheFirstFreeSpot() throws {
    let page = [P(index: 0, spot: spot(0, 0), size: .large)]
    #expect(try #require(GridLayout.adding(.small, index: 1, to: page))[1].spot == spot(2, 0))
    #expect(try #require(GridLayout.adding(.small, index: 1, at: spot(6, 1), to: page))[1].spot == spot(6, 1))
    // Taken: the nearest free spot instead.
    #expect(try #require(GridLayout.adding(.small, index: 1, at: spot(1, 1), to: page))[1].spot == spot(2, 1))
    #expect(GridLayout.adding(.small, index: 1, to: [P(index: 0, spot: spot(0, 0), size: size(7, 2))]) == nil)
  }

  @Test func addingMovesOthersOnlyWhenItMust() throws {
    // Two free cells, but apart: the small one between them steps aside for a wide widget.
    let page = [P(index: 0, spot: spot(0, 0), size: size(7, 1)), P(index: 1, spot: spot(0, 1), size: size(4, 1)),
                P(index: 2, spot: spot(5, 1), size: .small)]
    let added = try #require(GridLayout.adding(.wide, index: 3, to: page))
    #expect(added.count == 4)
    #expect(isSound(added))
  }
}

@Suite struct LegacyGridTests {
  typealias Item = LegacyGrid.Item
  private func spot(_ c: Int, _ r: Int) -> GridSpot { GridSpot(column: c, row: r) }

  @Test func sevenColumnsStayAsTheyWere() {
    // Wide clock, two small, wide, wide, then six small: seven columns, as on the author's first page.
    let items = [Item(size: .wide), Item(size: .small), Item(size: .small), Item(size: .wide), Item(size: .wide)] + Array(repeating: Item(size: .small), count: 6)
    let pages = LegacyGrid.pages(items, terminalWidth: 1300)
    #expect(pages.count == 1)
    let page = pages[0].sorted { $0.index < $1.index }
    #expect(page.map(\.size) == items.map(\.size))
    #expect(page[0].spot == spot(0, 0))
    #expect(page[1].spot == spot(0, 1))
    #expect(page[3].spot == spot(2, 0))
  }

  @Test func terminalTakesTheNearestColumns() {
    // A 1300 pt terminal, then three columns of about 400 pt.
    let items = [Item(size: .tall, isTerminal: true), Item(size: .small), Item(size: .small), Item(size: .wide), Item(size: .small), Item(size: .small)]
    let page = LegacyGrid.pages(items, terminalWidth: 1300)[0].sorted { $0.index < $1.index }
    #expect(page[0] == GridLayout.Placement(index: 0, spot: spot(0, 0), size: WidgetSize(columns: 4, rows: 2)))
    #expect(page.dropFirst().map(\.spot) == [spot(4, 0), spot(4, 1), spot(5, 0), spot(5, 1), spot(6, 1)])
    #expect(page[3].size == .wide)
  }

  @Test func spacersLeaveTheirGapsBehind() {
    let spacer = Item(size: .small, isSpacer: true)
    let pages = LegacyGrid.pages([spacer, Item(size: .wide)] + Array(repeating: spacer, count: 6), terminalWidth: 1300)
    // Two of five stretched columns is nearest to three of seven.
    #expect(pages == [[GridLayout.Placement(index: 1, spot: spot(0, 1), size: WidgetSize(columns: 3, rows: 1))]])
  }

  @Test func widgetsWithoutRoomContinueOnAnotherPage() {
    // Nine old columns of wide widgets squeeze into seven; what is pushed out goes on.
    let pages = LegacyGrid.pages(Array(repeating: Item(size: .large), count: 9), terminalWidth: 1300)
    #expect(pages.count > 1)
    #expect(pages.flatMap { $0 }.map(\.index).sorted() == Array(0 ..< 9))
  }

  @Test func nothingMakesNoPages() {
    #expect(LegacyGrid.pages([], terminalWidth: 1300).isEmpty)
    #expect(LegacyGrid.pages([Item(size: .small, isSpacer: true)], terminalWidth: 1300).isEmpty)
  }
}
