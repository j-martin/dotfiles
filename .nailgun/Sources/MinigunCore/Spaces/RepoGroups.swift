import Foundation
import Yams

/// A predefined set of repos for a kind of task, e.g. `Infrastructure`.
public struct RepoGroup: Equatable, Sendable, Decodable {
  /// A repo of a group, with how it is added by default.
  public struct Member: Equatable, Sendable, Decodable {
    public var repo: String
    public var kind: SpaceRepoKind

    /// Returns a member.
    public init(repo: String, kind: SpaceRepoKind = .worktree) {
      self.repo = repo
      self.kind = kind
    }

    enum CodingKeys: String, CodingKey {
      case repo, kind
    }

    /// Decodes `<org>/<repo>` or `{repo, kind}`.
    public init(from decoder: Decoder) throws {
      if let repo = try? decoder.singleValueContainer().decode(String.self) {
        self.init(repo: repo)
        return
      }
      let container = try decoder.container(keyedBy: CodingKeys.self)
      self.init(
        repo: try container.decode(String.self, forKey: .repo),
        kind: try container.decodeIfPresent(SpaceRepoKind.self, forKey: .kind) ?? .worktree)
    }
  }

  public var title: String
  public var repos: [Member]
  /// Titles of the groups this one includes.
  public var groups: [String]

  enum CodingKeys: String, CodingKey {
    case title, repos, groups
  }

  /// Returns a group.
  public init(title: String, repos: [Member] = [], groups: [String] = []) {
    self.title = title
    self.repos = repos
    self.groups = groups
  }

  /// Decodes a group, `repos` and `groups` optional.
  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      title: try container.decode(String.self, forKey: .title),
      repos: try container.decodeIfPresent([Member].self, forKey: .repos) ?? [],
      groups: try container.decodeIfPresent([String].self, forKey: .groups) ?? [])
  }
}

/// Expanding, merging and saving repo groups.
public enum RepoGroups {
  /// A repo of the expanded groups, with the group that brought it.
  public struct Expanded: Equatable, Sendable {
    public var repo: String
    public var kind: SpaceRepoKind
    public var group: String
  }

  /// Returns `lists` merged by title, a later list's group replacing an earlier one's of the same title.
  public static func merge(_ lists: [[RepoGroup]]) -> [RepoGroup] {
    var merged: [RepoGroup] = []
    for group in lists.flatMap({ $0 }) {
      if let index = merged.firstIndex(where: { $0.title == group.title }) {
        merged[index] = group
      } else {
        merged.append(group)
      }
    }
    return merged
  }

  /// Returns the repos of the groups titled `titles`, included groups expanded, each repo once with the first group
  /// listing it.
  public static func expand(_ titles: [String], in groups: [RepoGroup]) -> [Expanded] {
    var result: [Expanded] = []
    var visited: Set<String> = []
    func visit(_ title: String, as shown: String) {
      guard !visited.contains(title), let group = groups.first(where: { $0.title == title }) else {
        return
      }
      visited.insert(title)
      for member in group.repos where !result.contains(where: { $0.repo == member.repo }) {
        result.append(Expanded(repo: member.repo, kind: member.kind, group: shown))
      }
      for included in group.groups {
        visit(included, as: shown)
      }
    }
    for title in titles {
      visit(title, as: title)
    }
    return result
  }

  /// Returns `text` (a settings file) with `group` added at the end of `spaces.repoGroups`, creating the keys as
  /// needed and leaving the rest as written.
  public static func append(_ group: RepoGroup, to text: String) -> String {
    var lines = text.components(separatedBy: "\n")
    if text.hasSuffix("\n") {
      lines.removeLast()
    }
    func item(indent: Int) -> [String] {
      let pad = String(repeating: " ", count: indent)
      var block = [pad + "- title: " + SpaceYAML.quote(group.title)]
      if !group.repos.isEmpty {
        block.append(pad + "  repos:")
        for member in group.repos {
          if member.kind == .worktree {
            block.append(pad + "    - " + SpaceYAML.quote(member.repo))
          } else {
            block.append(pad + "    - {repo: \(SpaceYAML.quote(member.repo)), kind: \(member.kind.rawValue)}")
          }
        }
      }
      if !group.groups.isEmpty {
        block.append(pad + "  groups: [" + group.groups.map(SpaceYAML.quote).joined(separator: ", ") + "]")
      }
      return block
    }
    guard let spaces = SpaceYAML.blockRange(of: "spaces", in: lines) else {
      while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
        lines.removeLast()
      }
      lines += ["spaces:", "  repoGroups:"] + item(indent: 4)
      return lines.joined(separator: "\n") + "\n"
    }
    let inline = lines[spaces.lowerBound].dropFirst("spaces:".count).trimmingCharacters(in: .whitespaces)
    if inline.hasPrefix("{}") {
      lines.replaceSubrange(
        spaces.lowerBound..<(spaces.lowerBound + 1), with: ["spaces:", "  repoGroups:"] + item(indent: 4))
      return lines.joined(separator: "\n") + "\n"
    }
    let children = spaces.dropFirst()
    let childIndent =
      children.lazy.map { lines[$0] }.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.hasPrefix("#") }
      .map(indentation) ?? 2
    let pad = String(repeating: " ", count: childIndent)
    guard
      let key = children.first(where: {
        lines[$0].hasPrefix(pad + "repoGroups:") && indentation(lines[$0]) == childIndent
      })
    else {
      lines.insert(contentsOf: [pad + "repoGroups:"] + item(indent: childIndent + 2), at: spaces.upperBound)
      return lines.joined(separator: "\n") + "\n"
    }
    if lines[key].dropFirst(pad.count + "repoGroups:".count).trimmingCharacters(in: .whitespaces).hasPrefix("[]") {
      lines.replaceSubrange(key..<(key + 1), with: [pad + "repoGroups:"] + item(indent: childIndent + 2))
      return lines.joined(separator: "\n") + "\n"
    }
    var end = key + 1
    var itemIndent = childIndent + 2
    var sawItem = false
    while end < spaces.upperBound {
      let line = lines[end]
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed.isEmpty || trimmed.hasPrefix("#") {
        end += 1
        continue
      }
      let indent = indentation(line)
      guard indent > childIndent || (indent == childIndent && trimmed.hasPrefix("- ")) else {
        break
      }
      if !sawItem && trimmed.hasPrefix("- ") {
        itemIndent = indent
        sawItem = true
      }
      end += 1
    }
    while end > key + 1, lines[end - 1].trimmingCharacters(in: .whitespaces).isEmpty {
      end -= 1
    }
    lines.insert(contentsOf: item(indent: itemIndent), at: end)
    return lines.joined(separator: "\n") + "\n"
  }

  static func indentation(_ line: String) -> Int {
    return line.prefix { $0 == " " }.count
  }
}
