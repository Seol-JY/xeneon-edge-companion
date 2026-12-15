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

  /// Keeps the order in step when the photo at `index` leaves the album: the photo after it isn't
  /// passed over, and a shuffled round goes on without starting again.
  public mutating func removed(at index: Int) {
    if let last, last >= index { self.last = last > 0 ? last - 1 : nil }
    guard deckCount > 0 else { return }
    deck = deck.compactMap { $0 == index ? nil : ($0 > index ? $0 - 1 : $0) }
    deckCount -= 1
  }
}

/// The photos a slideshow has shown, to go back to and forward again like pages in a browser.
public struct SlideshowHistory<ID: Equatable & Sendable>: Sendable {
  public private(set) var items: [ID] = []
  /// Index of the photo on screen; -1 before the first.
  public private(set) var position = -1
  private let limit: Int

  public init(limit: Int = 100) {
    self.limit = max(limit, 1)
  }

  /// The photo shown before the one on screen.
  public var previous: (index: Int, id: ID)? {
    position > 0 ? (position - 1, items[position - 1]) : nil
  }

  /// The photo shown after the one on screen, after going back; nil means drawing a new one.
  public var following: (index: Int, id: ID)? {
    position + 1 < items.count ? (position + 1, items[position + 1]) : nil
  }

  /// Once the photo at `index` (from `previous` or `following`) is on screen.
  public mutating func moved(to index: Int) {
    guard items.indices.contains(index) else { return }
    position = index
  }

  /// Once a newly drawn photo is on screen. Anything that was after the one before it is dropped.
  public mutating func append(_ id: ID) {
    items.removeSubrange(min(position + 1, items.count)...)
    items.append(id)
    if items.count > limit { items.removeFirst(items.count - limit) }
    position = items.count - 1
  }

  /// Forgets the photo at `index`, from `previous` or `following`, that couldn't be shown.
  public mutating func remove(at index: Int) {
    guard items.indices.contains(index) else { return }
    items.remove(at: index)
    if index <= position { position -= 1 }
  }

  /// Forgets every showing of `id`, a photo no longer in the album. When it is the one on screen,
  /// `following` becomes the photo that was after it.
  public mutating func removeAll(_ id: ID) {
    for index in items.indices.reversed() where items[index] == id { remove(at: index) }
  }
}
