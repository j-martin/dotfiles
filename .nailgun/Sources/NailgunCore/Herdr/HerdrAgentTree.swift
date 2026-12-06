/// A row of the agents grouped by space, drawn like `tree`: the space, then its agents on branches.
public enum HerdrTreeRow<Item> {
  /// A space and its agents, the first of them picked when the row is.
  case space(name: String, items: [Item])
  /// An agent of the space above, `branch` drawing it: "├─ " then "└─ " for the last one.
  case item(branch: String, Item)
}

/// Groups agents by space, for the agent picker of `herdr.sendFileReference`.
public enum HerdrAgentTree {
  /// The name of the group of the agents in no space.
  public static let noSpace = "no space"

  /// Returns the rows of `items` grouped by `space`, the groups and the items in each in the order they come first in
  /// `items`, the items in no space (nil) in a group named `noSpace`, each item followed by its `children`, nested.
  public static func rows<Item>(
    _ items: [Item], space: (Item) -> String?, children: (Item) -> [Item] = { _ in [] }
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
      let branches = members.enumerated().flatMap { index, item -> [HerdrTreeRow<Item>] in
        let last = index == members.count - 1
        let nested = children(item)
        let indent = last ? "   " : "│  "
        return [HerdrTreeRow.item(branch: last ? "└─ " : "├─ ", item)]
          + nested.enumerated().map { childIndex, child in
            HerdrTreeRow.item(branch: indent + (childIndex == nested.count - 1 ? "└─ " : "├─ "), child)
          }
      }
      return [.space(name: name, items: members)] + branches
    }
  }
}
