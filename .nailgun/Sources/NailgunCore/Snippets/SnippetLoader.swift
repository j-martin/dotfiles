import Foundation
import Yams

/// Snippet groups read from files, and a message per invalid file or snippet.
public struct LoadedSnippets: Sendable {
  public var groups: [SnippetGroup] = []
  public var errors: [String] = []
}

/// Reads snippet groups from YAML files, JSON being YAML too.
///
/// A file is either a group, `{ name, aliases, prefix, suffix, snippets }`, or a list of snippets, grouped under its
/// file name in title case, e.g. `Github Coworkers` for `github-coworkers.yaml`. The files of a directory named like
/// a group file, e.g. `code/` for `code.yaml`, are file snippets of that group, see `SnippetMatcher.splitHeader`.
public enum SnippetLoader {
  /// Extensions of the snippet files.
  public static let extensions: Set<String> = ["yaml", "yml", "json"]

  private struct GroupHeader: Decodable {
    var name: String?
    var aliases: [String]?
    var prefix: String?
    var suffix: SnippetSuffix?
  }

  /// Returns the group name of `file`, its kebab-case name in title case, e.g. `Github Coworkers` for
  /// `github-coworkers.yaml`.
  public static func groupName(file: String) -> String {
    let name = ((file as NSString).deletingPathExtension).replacingOccurrences(of: "-", with: " ")
    var result = ""
    var startOfWord = true
    for character in name {
      let isWord = character.isLetter || character.isNumber
      result.append(startOfWord && isWord ? Character(character.uppercased()) : character)
      startOfWord = !isWord
    }
    return result
  }

  /// Returns the snippet files of `directory`, sorted by name without their extension, none when it does not exist.
  public static func files(in directory: String) -> [String] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
    return
      names
      .filter { !$0.hasPrefix(".") && extensions.contains(($0 as NSString).pathExtension.lowercased()) }
      .sorted { ($0 as NSString).deletingPathExtension < ($1 as NSString).deletingPathExtension }
  }

  /// Returns the groups of every snippet file of `directories`, in order.
  public static func load(directories: [String]) -> LoadedSnippets {
    var loaded = LoadedSnippets()
    for directory in directories {
      for file in files(in: directory) {
        let path = (directory as NSString).appendingPathComponent(file)
        do {
          var (group, errors) = try loadFile(path: path)
          for index in group.snippets.indices {
            group.snippets[index].source = path
            group.snippets[index].sourceIndex = index
          }
          let fileSnippets = loadFileSnippets(
            directory: (path as NSString).deletingPathExtension, errors: &errors)
          group.snippets += fileSnippets
          loaded.groups.append(group)
          loaded.errors += errors
        } catch {
          loaded.errors.append("\(path): \(error)")
        }
      }
    }
    return loaded
  }

  /// Returns the group of the snippet file at `path`, keeping its valid snippets, and a message per invalid one.
  public static func loadFile(path: String) throws -> (SnippetGroup, [String]) {
    let content = try String(contentsOfFile: path, encoding: .utf8)
    return try parse(content, source: path)
  }

  /// Returns the group of a snippet file `content`, keeping its valid snippets, and a message per invalid one.
  public static func parse(_ content: String, source: String) throws -> (SnippetGroup, [String]) {
    guard let node = try Yams.compose(yaml: content) else {
      return (SnippetGroup(name: groupName(file: (source as NSString).lastPathComponent), snippets: []), [])
    }
    var group: SnippetGroup
    let list: Node.Sequence
    if let sequence = node.sequence {
      group = SnippetGroup(name: groupName(file: (source as NSString).lastPathComponent), snippets: [])
      list = sequence
    } else if let mapping = node.mapping {
      let header = try YAMLDecoder().decode(GroupHeader.self, from: node)
      group = SnippetGroup(
        name: header.name, aliases: header.aliases, prefix: header.prefix, suffix: header.suffix, snippets: [])
      guard let snippets = mapping["snippets"] else {
        return (group, ["\(source): expected a snippets list"])
      }
      guard let sequence = snippets.sequence else {
        return (group, ["\(source): snippets is not a list"])
      }
      list = sequence
    } else {
      return (SnippetGroup(snippets: []), ["\(source): expected a snippet group or a list of snippets"])
    }
    var errors: [String] = []
    for (index, item) in list.enumerated() {
      do {
        let snippet = try YAMLDecoder().decode(Snippet.self, from: item)
        if snippet.text.isEmpty {
          errors.append("\(source): snippet \(index + 1) has no text")
          continue
        }
        group.snippets.append(snippet)
      } catch {
        errors.append("\(source): snippet \(index + 1) is invalid: \(describe(error))")
      }
    }
    return (group, errors)
  }

  /// Returns the file snippets of `directory`, sorted by file name, none when it does not exist.
  static func loadFileSnippets(directory: String, errors: inout [String]) -> [Snippet] {
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory), isDirectory.boolValue else {
      return []
    }
    let names = ((try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? [])
      .filter { !$0.hasPrefix(".") }
      .sorted()
    var snippets: [Snippet] = []
    for name in names {
      let path = (directory as NSString).appendingPathComponent(name)
      var isSubdirectory: ObjCBool = false
      guard FileManager.default.fileExists(atPath: path, isDirectory: &isSubdirectory), !isSubdirectory.boolValue
      else {
        continue
      }
      guard let content = try? String(contentsOfFile: path, encoding: .utf8) else {
        errors.append("\(path): could not be read")
        continue
      }
      guard let (header, text) = SnippetMatcher.splitHeader(content) else {
        errors.append("\(path): expected a # {...} YAML header in the top comment block")
        continue
      }
      do {
        guard case .mapping(var mapping) = try Yams.compose(yaml: header) else {
          errors.append("\(path): expected a YAML mapping")
          continue
        }
        mapping["text"] = Node(text, Tag(.str), .literal)
        var snippet = try YAMLDecoder().decode(Snippet.self, from: Node.mapping(mapping))
        snippet.source = path
        snippets.append(snippet)
      } catch {
        errors.append("\(path): \(describe(error))")
      }
    }
    return snippets
  }

  /// Returns a short description of a decoding error.
  public static func describe(_ error: Error) -> String {
    switch error {
    case DecodingError.keyNotFound(let key, _):
      return "missing \(key.stringValue)"
    case DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context),
      DecodingError.dataCorrupted(let context):
      let path = context.codingPath.map(\.stringValue).joined(separator: ".")
      return path.isEmpty ? context.debugDescription : "\(path): \(context.debugDescription)"
    default:
      return "\(error)"
    }
  }
}
