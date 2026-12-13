import Testing
@testable import EdgeCore

@Suite struct SlideshowOrderTests {
  @Test func inOrderWrapsAround() {
    var order = SlideshowOrder()
    var shown: [Int?] = []
    for _ in 0 ..< 5 { shown.append(order.next(count: 3, shuffle: false)) }
    #expect(shown == [0, 1, 2, 0, 1])
  }

  @Test func noPhotosGivesNothingThenStartsOver() {
    var order = SlideshowOrder()
    let first = order.next(count: 3, shuffle: false)
    let empty = order.next(count: 0, shuffle: false)
    let emptyShuffled = order.next(count: 0, shuffle: true)
    let again = order.next(count: 3, shuffle: false)
    #expect(first == 0)
    #expect(empty == nil)
    #expect(emptyShuffled == nil)
    #expect(again == 0)
  }

  @Test func shrinkingAlbumStaysInRange() {
    var order = SlideshowOrder()
    for _ in 0 ..< 5 { _ = order.next(count: 5, shuffle: false) }
    let wrapped = order.next(count: 2, shuffle: false)
    #expect(wrapped == 0)
    _ = order.next(count: 50, shuffle: true)
    for _ in 0 ..< 20 {
      let index = order.next(count: 2, shuffle: true)
      #expect(index == 0 || index == 1)
    }
  }

  @Test func shuffleShowsEveryPhotoOncePerRoundWithoutRepeatingAcrossRounds() {
    var order = SlideshowOrder()
    var previous: Int?
    for _ in 0 ..< 200 {
      var round: [Int] = []
      for _ in 0 ..< 4 { if let index = order.next(count: 4, shuffle: true) { round.append(index) } }
      #expect(Set(round) == [0, 1, 2, 3])
      #expect(round.first != previous)
      previous = round.last
    }
  }

  @Test func singlePhotoRepeats() {
    var order = SlideshowOrder()
    for _ in 0 ..< 3 {
      let index = order.next(count: 1, shuffle: true)
      #expect(index == 0)
    }
  }
}
