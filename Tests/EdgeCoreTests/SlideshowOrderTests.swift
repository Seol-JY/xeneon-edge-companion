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

  @Test func removingThePhotoOnScreenGoesOnWithTheOneAfterIt() {
    var order = SlideshowOrder()
    for _ in 0 ..< 3 { _ = order.next(count: 5, shuffle: false) }
    order.removed(at: 2)
    #expect(order.next(count: 4, shuffle: false) == 2)
  }

  @Test func removingAnEarlierPhotoKeepsThePlace() {
    var order = SlideshowOrder()
    for _ in 0 ..< 3 { _ = order.next(count: 5, shuffle: false) }
    order.removed(at: 0)
    #expect(order.next(count: 4, shuffle: false) == 2)
  }

  @Test func removingALaterPhotoChangesNothing() {
    var order = SlideshowOrder()
    for _ in 0 ..< 2 { _ = order.next(count: 5, shuffle: false) }
    order.removed(at: 4)
    #expect(order.next(count: 4, shuffle: false) == 2)
  }

  @Test func removingTheFirstPhotoOnScreenStartsFromTheTop() {
    var order = SlideshowOrder()
    _ = order.next(count: 3, shuffle: false)
    order.removed(at: 0)
    #expect(order.next(count: 2, shuffle: false) == 0)
  }

  @Test func shuffledRoundGoesOnAfterARemoval() {
    for _ in 0 ..< 50 {
      var order = SlideshowOrder()
      let first = order.next(count: 5, shuffle: true)!
      let second = order.next(count: 5, shuffle: true)!
      order.removed(at: second)
      // The rest of the round is the photos not yet shown, renumbered for the album without `second`.
      let seen = first > second ? first - 1 : first
      var rest: [Int] = []
      for _ in 0 ..< 3 { if let index = order.next(count: 4, shuffle: true) { rest.append(index) } }
      #expect(Set(rest) == Set(0 ..< 4).subtracting([seen]))
    }
  }
}

@Suite struct SlideshowHistoryTests {
  @Test func goesBackAndForward() {
    var history = SlideshowHistory<String>()
    #expect(history.previous == nil)
    for id in ["a", "b", "c"] { history.append(id) }
    #expect(history.previous?.id == "b")
    #expect(history.following == nil)
    history.moved(to: history.previous!.index)
    history.moved(to: history.previous!.index)
    #expect(history.previous == nil)
    #expect(history.following?.id == "b")
    history.moved(to: history.following!.index)
    #expect(history.following?.id == "c")
  }

  @Test func newPhotoAfterGoingBackDropsWhatCameAfter() {
    var history = SlideshowHistory<String>()
    for id in ["a", "b", "c"] { history.append(id) }
    history.moved(to: 0)
    history.append("d")
    #expect(history.items == ["a", "d"])
    #expect(history.previous?.id == "a")
  }

  @Test func keepsTheLatestUpToTheLimit() {
    var history = SlideshowHistory<Int>(limit: 3)
    for id in 0 ..< 5 { history.append(id) }
    #expect(history.items == [2, 3, 4])
    #expect(history.position == 2)
  }

  @Test func photoThatCantBeShownIsSkipped() {
    var history = SlideshowHistory<String>()
    for id in ["a", "b", "c"] { history.append(id) }
    history.remove(at: history.previous!.index)
    #expect(history.items == ["a", "c"])
    #expect(history.previous?.id == "a")
  }

  @Test func removedPhotoOnScreenLeavesTheOnesAroundIt() {
    var history = SlideshowHistory<String>()
    for id in ["a", "b", "a", "c"] { history.append(id) }
    history.moved(to: 2)
    history.removeAll("a")
    #expect(history.items == ["b", "c"])
    #expect(history.following?.id == "c")
    history.moved(to: history.following!.index)
    #expect(history.previous?.id == "b")
  }

  @Test func removingTheOnlyPhotoLeavesNothing() {
    var history = SlideshowHistory<String>()
    history.append("a")
    history.removeAll("a")
    #expect(history.items.isEmpty)
    #expect(history.previous == nil)
    #expect(history.following == nil)
  }
}
