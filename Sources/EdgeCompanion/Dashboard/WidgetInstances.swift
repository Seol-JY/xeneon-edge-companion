import Foundation

/// One model per placed widget. Turning dashboard pages comes back to the same state, and two
/// widgets of a kind don't share it.
@MainActor final class WidgetInstances<Model> {
  private(set) var all: [UUID: Model] = [:]

  func of(_ id: UUID, make: () -> Model) -> Model {
    if let existing = all[id] { return existing }
    let new = make()
    all[id] = new
    return new
  }

  /// Forgets widgets that are no longer on any page and returns their models.
  @discardableResult
  func keep(_ placed: Set<UUID>) -> [Model] {
    let gone = all.filter { !placed.contains($0.key) }
    gone.keys.forEach { all[$0] = nil }
    return Array(gone.values)
  }
}
