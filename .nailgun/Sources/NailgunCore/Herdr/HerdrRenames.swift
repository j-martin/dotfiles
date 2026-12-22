import Foundation
import NailgunFoundation

/// Tells which spaces of `~/src/spaces` had their Herdr space renamed, by comparing the names of the local Herdr spaces
/// with the ones seen at the previous check, so only a rename made in Herdr is written to `space.yaml`.
public struct HerdrRenames {
  private var seen: [String: String] = [:]

  public init() {}

  /// Returns the spaces whose Herdr space got a new name since the previous call, with that name. `space` returns the
  /// space at a directory, nil when none is there.
  public mutating func renamed(
    in layout: HerdrLayout, space: (String) -> Space?
  ) -> [(space: Space, name: String)] {
    var renamed: [(space: Space, name: String)] = []
    for herdrSpace in layout.spaces where herdrSpace.machine == nil {
      guard let id = herdrSpace.id, let name = herdrSpace.name, !name.isEmpty, let directory = herdrSpace.directory
      else {
        continue
      }
      let previous = seen.updateValue(name, forKey: id)
      guard let previous, previous != name, let space = space(directory), space.displayName != name else {
        continue
      }
      renamed.append((space, name))
    }
    return renamed
  }
}
