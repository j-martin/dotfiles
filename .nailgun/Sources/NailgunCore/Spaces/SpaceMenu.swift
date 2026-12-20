import Foundation

/// An entry of the Spaces menu's layout, see `SpaceMenu.layout`.
public indirect enum SpaceMenuEntry: Equatable, Sendable {
  /// The `SpaceCommand` of this id.
  case command(String)
  /// A submenu titled so.
  case submenu(String, [SpaceMenuEntry])
  /// The commands of the `space` CLI group of this name, e.g. `create`, in a submenu titled after it, those running
  /// the same subcommand with other flags gathered in a submenu of their own (`SpaceCommands.byCommand`).
  case group(String)
  /// Every `space` CLI group no `group` entry places, in the CLI's order.
  case otherGroups
  case separator
}

/// An item of the Spaces menu, its layout filled with the commands offered.
public indirect enum SpaceMenuItem: Equatable, Sendable {
  case command(SpaceCommand)
  case submenu(String, [SpaceMenuItem])
  case separator
}

/// How the Spaces menu and hyper + x lay the space commands out: the space's own commands as `layout` places them,
/// the CLI's groups (Repositories, Pull Requests, ...) as the `space` CLI does.
public enum SpaceMenu {
  /// The layout of the Spaces menu, below its Space Commands… entry.
  public static let layout: [SpaceMenuEntry] = [
    .command("cd"),
    .separator,
    .group("create"),
    .submenu(
      "Management",
      [
        .command("status"),
        .submenu("Sync", [.command("sync-all"), .command("sync")]),
        .submenu("Rename", [.command("rename-all"), .command("rename"), .command("rename-directory")]),
        .submenu("Delete", [.command("rm-done"), .command("rm-pick"), .command("rm"), .command("rm-keep")]),
        .submenu(
          "Archive and Snooze",
          [
            .command("restore"), .command("prune"), .submenu("Snooze", [.command("snooze"), .command("snooze-many")]),
            .command("wake"),
          ]),
        .separator,
        .group("repositories"),
        .group("tasks"),
        .group("contexts"),
      ]),
    .command("browse"),
    .separator,
    .otherGroups,
  ]

  /// Returns the items of `layout` holding `commands`, in its order: the entries without any command left out, a
  /// `submenu` of one command replaced by it (not a CLI group's), the separators only between items, and the commands it does not place at
  /// the end.
  public static func items(_ commands: [SpaceCommand], layout: [SpaceMenuEntry] = layout) -> [SpaceMenuItem] {
    let placedGroups = Set(groupNames(in: layout))
    var placed = Set<String>()
    var items = resolve(layout, commands: commands, placedGroups: placedGroups, placed: &placed)
    let rest = commands.filter { !placed.contains($0.id) }
    if !rest.isEmpty {
      items = tidy(items + [.separator] + rest.map(SpaceMenuItem.command))
    }
    return items
  }

  /// Returns each command of `items` with its place, the titles of the submenus holding it joined by ` › `, nil at
  /// the top, e.g. `Management › Sync` for Sync Every Space.
  public static func places(_ items: [SpaceMenuItem]) -> [(command: SpaceCommand, place: String?)] {
    return places(items, path: [])
  }

  private static func places(_ items: [SpaceMenuItem], path: [String]) -> [(command: SpaceCommand, place: String?)] {
    return items.flatMap { item -> [(command: SpaceCommand, place: String?)] in
      switch item {
      case .command(let command):
        return [(command, path.isEmpty ? nil : path.joined(separator: " › "))]
      case .submenu(let title, let children):
        return places(children, path: path + [title])
      case .separator:
        return []
      }
    }
  }

  private static func groupNames(in entries: [SpaceMenuEntry]) -> [String] {
    return entries.flatMap { entry -> [String] in
      switch entry {
      case .group(let name): return [name]
      case .submenu(_, let children): return groupNames(in: children)
      default: return []
      }
    }
  }

  private static func resolve(
    _ entries: [SpaceMenuEntry], commands: [SpaceCommand], placedGroups: Set<String>, placed: inout Set<String>
  ) -> [SpaceMenuItem] {
    var items: [SpaceMenuItem] = []
    for entry in entries {
      switch entry {
      case .command(let id):
        if let command = commands.first(where: { $0.id == id }), !placed.contains(id) {
          placed.insert(id)
          items.append(.command(command))
        }
      case .submenu(let title, let children):
        let resolved = resolve(children, commands: commands, placedGroups: placedGroups, placed: &placed)
        items += submenu(title, resolved)
      case .group(let name):
        items += group(name, commands: commands, placed: &placed)
      case .otherGroups:
        for name in SpaceCommands.groups.map(\.name) where !placedGroups.contains(name) {
          items += group(name, commands: commands, placed: &placed)
        }
      case .separator:
        items.append(.separator)
      }
    }
    return tidy(items)
  }

  /// Returns the submenu of the CLI group `name` holding its `commands`, even one alone as the CLI has it, none
  /// without any.
  private static func group(_ name: String, commands: [SpaceCommand], placed: inout Set<String>) -> [SpaceMenuItem] {
    let members = commands.filter { $0.group == name && !placed.contains($0.id) }
    placed.formUnion(members.map(\.id))
    let children = SpaceCommands.byCommand(members, depth: 1).flatMap { command, members -> [SpaceMenuItem] in
      let items = members.map(SpaceMenuItem.command)
      return command.map { submenu(SpaceCommands.title(ofGroup: $0), items) } ?? items
    }
    return children.isEmpty ? [] : [.submenu(SpaceCommands.title(ofGroup: name), children)]
  }

  /// Returns a submenu titled `title` of `items`, none without items, and the item alone when it is the only one.
  private static func submenu(_ title: String, _ items: [SpaceMenuItem]) -> [SpaceMenuItem] {
    let items = tidy(items)
    if items.count == 1, case .command = items[0] {
      return items
    }
    return items.isEmpty ? [] : [.submenu(title, items)]
  }

  /// Returns `items` with separators only between items, never two in a row.
  private static func tidy(_ items: [SpaceMenuItem]) -> [SpaceMenuItem] {
    var result: [SpaceMenuItem] = []
    for item in items {
      if item == .separator && (result.isEmpty || result.last == .separator) {
        continue
      }
      result.append(item)
    }
    if result.last == .separator {
      result.removeLast()
    }
    return result
  }
}
