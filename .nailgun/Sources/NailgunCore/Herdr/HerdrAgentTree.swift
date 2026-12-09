/// Where a row sits in a tree drawn with lines, like `tree`: for each level above its own, whether a line goes on
/// down past it (the ancestor at that level has more siblings below), and whether it is the last of its siblings.
public struct TreeGuide: Equatable, Sendable {
  public var continuing: [Bool]
  public var last: Bool

  /// Its level, 1 for a child of a row with no guide.
  public var depth: Int {
    return continuing.count + 1
  }

  public init(continuing: [Bool], last: Bool) {
    self.continuing = continuing
    self.last = last
  }
}

/// A row of the agents grouped by space, nested like `tree`: the space, its agents, then what each holds.
public enum HerdrTreeRow<Item> {
  /// A space and its agents, the first of them picked when the row is.
  case space(name: String, items: [Item])
  /// An agent of the space above, or a row of the agent above, `guide` placing it in the tree.
  case item(guide: TreeGuide, Item)
}

/// Groups agents by space, for the agent picker of `herdr.sendFileReference`.
public enum HerdrAgentTree {
  /// The name of the group of the agents in no space.
  public static let noSpace = "no space"

  /// Returns the rows of `items` grouped by `space`, the groups and the items in each in the order they come first in
  /// `items`, the items in no space (nil) in a group named `noSpace`, each item followed by its `children`, nested.
  /// `collapsing`, a space holding a single item without children is its row alone, the item not repeated under it.
  public static func rows<Item>(
    _ items: [Item], space: (Item) -> String?, collapsing: Bool = false, children: (Item) -> [Item] = { _ in [] }
  ) -> [HerdrTreeRow<Item>] {
    var order: [String] = []
    var groups: [String: [Item]] = [:]
    for item in items {
      let name = space(item) ?? noSpace
      if groups[name] == nil {
        order.append(name)
      }
      groups[name, default: []].append(item)
    }
    return order.flatMap { name -> [HerdrTreeRow<Item>] in
      let members = groups[name] ?? []
      if collapsing, members.count == 1, children(members[0]).isEmpty {
        return [.space(name: name, items: members)]
      }
      let nested = members.enumerated().flatMap { index, item -> [HerdrTreeRow<Item>] in
        let last = index == members.count - 1
        let below = children(item)
        return [HerdrTreeRow.item(guide: TreeGuide(continuing: [], last: last), item)]
          + below.enumerated().map { childIndex, child in
            HerdrTreeRow.item(
              guide: TreeGuide(continuing: [!last], last: childIndex == below.count - 1), child)
          }
      }
      return [.space(name: name, items: members)] + nested
    }
  }

  /// Returns the rows to show of a tree filtered by a query, in order: the rows matching it (`matches`), the rows above
  /// them for context (their space, their agent), and the rows under a matching one, each with its guide redrawn for
  /// the rows shown (nil for a row with no parent) and whether it shows only for context. `parents` gives the index of
  /// the parent of each row, nil for a top row, e.g. a space.
  public static func filter(parents: [Int?], matches: [Bool]) -> [(index: Int, guide: TreeGuide?, context: Bool)] {
    var shown = matches
    for index in parents.indices where matches[index] {
      var parent = parents[index]
      while let above = parent {
        shown[above] = true
        parent = parents[above]
      }
    }
    for index in parents.indices {
      var parent = parents[index]
      while let above = parent, !shown[index] {
        if matches[above] {
          shown[index] = true
        }
        parent = parents[above]
      }
    }
    let visible = parents.indices.filter { shown[$0] }
    let isLast = { (index: Int) -> Bool in
      !visible.contains { $0 > index && parents[$0] == parents[index] }
    }
    return visible.map { index in
      guard parents[index] != nil else {
        return (index, nil, !matches[index])
      }
      var continuing: [Bool] = []
      var above = parents[index]
      while let parent = above, parents[parent] != nil {
        continuing.insert(!isLast(parent), at: 0)
        above = parents[parent]
      }
      return (index, TreeGuide(continuing: continuing, last: isLast(index)), !matches[index])
    }
  }
}
