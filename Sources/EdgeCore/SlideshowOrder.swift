import Foundation

/// Picks which photo a slideshow shows next. In order, it wraps around at the end; shuffled, every
/// photo comes up once before any repeats.
public struct SlideshowOrder: Sendable {
  private var last: Int?
  /// Shuffled photos still to come, drawn from the end.
  private var deck: [Int] = []
  private var deckCount = 0

  public init() {}

  /// Index of the next photo out of `count`, or nil when there are none. The count may change
  /// between calls, as photos are added to or removed from the album.
  public mutating func next(count: Int, shuffle: Bool) -> Int? {
    guard count > 0 else {
      self = SlideshowOrder()
      return nil
    }
    let index: Int
    if shuffle {
      if deck.isEmpty || deckCount != count {
        deck = Array(0 ..< count).shuffled()
        deckCount = count
        // A new round shouldn't open with the photo already on screen.
        if count > 1, deck.last == last { deck.swapAt(0, count - 1) }
      }
      index = deck.removeLast()
    } else {
      deck = []
      let following = last.map { $0 + 1 } ?? 0
      index = following < count ? following : 0
    }
    last = index
    return index
  }
}
