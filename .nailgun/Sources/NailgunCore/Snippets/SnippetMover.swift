import Foundation
import Yams

/// Where a snippet was read from: the public library, the private snippets, or another directory, e.g. the generated
/// snippets.
public enum SnippetVisibility: Equatable, Sendable {
  case `public`, `private`, other

  /// Name shown in the picker, nil for another directory.
  public var label: String? {
    switch self {
    case .public: return "Public"
    case .private: return "Private"
    case .other: return nil
    }
  }
}

/// Moves snippets between the public library and the private snippets, from a group file to the file of the same name
/// in the other directory, and deletes them.
public enum SnippetMover {
  /// Raised when a snippet cannot be moved.
  public struct MoveError: Error, Equatable, CustomStringConvertible {
    public var description: String
  }

  /// Returns where `snippet` was read from, by the directory of its source file, the one of its group file for a file
  /// snippet, e.g. `code/hbash.sh`.
  public static func visibility(of snippet: Snippet, config: SnippetsConfig) -> SnippetVisibility {
    guard let source = snippet.source else {
      return .other
    }
    var directory = (source as NSString).deletingLastPathComponent
    if snippet.sourceIndex == nil {
      directory = (directory as NSString).deletingLastPathComponent
    }
    if directory == config.privateDirectory {
      return .private
    }
    if directory == config.publicDirectory {
      return .public
    }
    return .other
  }

  /// Returns the file `snippet` moves to, its file name in the other one of the public and private directories, nil
  /// for a file snippet or a snippet of another directory.
  public static func destination(of snippet: Snippet, config: SnippetsConfig) -> String? {
    guard let source = snippet.source, snippet.sourceIndex != nil else {
      return nil
    }
    let target: String?
    switch visibility(of: snippet, config: config) {
    case .public: target = config.privateDirectory
    case .private: target = config.publicDirectory
    case .other: target = nil
    }
    return target.map { ($0 as NSString).appendingPathComponent((source as NSString).lastPathComponent) }
  }

  /// Moves `snippet` from its source file to `destination`, appended to it, or to a new file holding the group header of
  /// the source, then removes it from its source. Throws when its source changed since it was read.
  public static func move(_ snippet: Snippet, to destination: String) throws {
    guard let source = snippet.source, let index = snippet.sourceIndex else {
      throw MoveError(description: "only the snippets of a group file can be moved")
    }
    let content = try String(contentsOfFile: source, encoding: .utf8)
    let (group, _) = try SnippetLoader.parse(content, source: source)
    guard group.snippets.indices.contains(index), group.snippets[index].text == snippet.text else {
      throw MoveError(description: "\(source) changed since it was read, try again")
    }
    let original = group.snippets[index]
    if FileManager.default.fileExists(atPath: destination) {
      try SnippetWriter.append(original, to: destination)
    } else {
      try FileManager.default.createDirectory(
        atPath: (destination as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
      try newFile(holding: original, like: group, content: content)
        .write(toFile: destination, atomically: true, encoding: .utf8)
    }
    try SnippetFormatter.removing(at: index, from: content, source: source)
      .write(toFile: source, atomically: true, encoding: .utf8)
  }

  /// Deletes `snippet`: removes it from its group file, keeping the comments around it, or removes its file for a file
  /// snippet. Throws when its source changed since it was read.
  public static func delete(_ snippet: Snippet) throws {
    guard let source = snippet.source else {
      throw MoveError(description: "the snippet has no file")
    }
    guard let index = snippet.sourceIndex else {
      try FileManager.default.removeItem(atPath: source)
      return
    }
    let content = try String(contentsOfFile: source, encoding: .utf8)
    let (group, _) = try SnippetLoader.parse(content, source: source)
    guard group.snippets.indices.contains(index), group.snippets[index].text == snippet.text else {
      throw MoveError(description: "\(source) changed since it was read, try again")
    }
    try SnippetFormatter.removing(at: index, from: content, source: source)
      .write(toFile: source, atomically: true, encoding: .utf8)
  }

  /// Returns a snippet file holding only `snippet`: a list when `content`, the source file, is one, else a group with
  /// the name, aliases, prefix and suffix of `group`.
  static func newFile(holding snippet: Snippet, like group: SnippetGroup, content: String) throws -> String {
    if (try? Yams.compose(yaml: content))??.sequence != nil {
      return try SnippetWriter.listDocument([snippet])
    }
    var header = group
    header.snippets = [snippet]
    return try SnippetWriter.document(header)
  }
}
