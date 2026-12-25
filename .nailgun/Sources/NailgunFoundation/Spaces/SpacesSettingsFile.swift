import Foundation
import Yams

/// Edits of a settings file (`nailgun.yaml`) that keep the rest as written.
public enum SpacesSettingsFile {
  /// Returns `text` with the item `makeItem` returns (given its indentation) added at the end of `<root>.<key>`,
  /// `spaces.<key>` by default, creating the keys as needed.
  public static func append(
    to key: String, under root: String = "spaces", in text: String, item makeItem: (String) -> [String]
  ) -> String {
    var lines = text.components(separatedBy: "\n")
    if text.hasSuffix("\n") {
      lines.removeLast()
    }
    func item(indent: Int) -> [String] {
      return makeItem(String(repeating: " ", count: indent))
    }
    guard let spaces = SpaceYAML.blockRange(of: root, in: lines) else {
      while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
        lines.removeLast()
      }
      lines += ["\(root):", "  \(key):"] + item(indent: 4)
      return lines.joined(separator: "\n") + "\n"
    }
    let inline = lines[spaces.lowerBound].dropFirst("\(root):".count).trimmingCharacters(in: .whitespaces)
    if inline.hasPrefix("{}") {
      lines.replaceSubrange(
        spaces.lowerBound..<(spaces.lowerBound + 1), with: ["\(root):", "  \(key):"] + item(indent: 4))
      return lines.joined(separator: "\n") + "\n"
    }
    let children = spaces.dropFirst()
    let childIndent =
      children.lazy.map { lines[$0] }.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.hasPrefix("#") }
      .map(indentation) ?? 2
    let pad = String(repeating: " ", count: childIndent)
    guard
      let keyLine = children.first(where: {
        lines[$0].hasPrefix(pad + "\(key):") && indentation(lines[$0]) == childIndent
      })
    else {
      lines.insert(contentsOf: [pad + "\(key):"] + item(indent: childIndent + 2), at: spaces.upperBound)
      return lines.joined(separator: "\n") + "\n"
    }
    if lines[keyLine].dropFirst(pad.count + "\(key):".count).trimmingCharacters(in: .whitespaces).hasPrefix("[]") {
      lines.replaceSubrange(keyLine..<(keyLine + 1), with: [pad + "\(key):"] + item(indent: childIndent + 2))
      return lines.joined(separator: "\n") + "\n"
    }
    var end = keyLine + 1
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
    while end > keyLine + 1, lines[end - 1].trimmingCharacters(in: .whitespaces).isEmpty {
      end -= 1
    }
    lines.insert(contentsOf: item(indent: itemIndent), at: end)
    return lines.joined(separator: "\n") + "\n"
  }

  static func indentation(_ line: String) -> Int {
    return line.prefix { $0 == " " }.count
  }

  /// Returns `text` with `spaces.<key>` holding `values` only, a block list, removed when they are none.
  public static func setList(_ key: String, to values: [String], in text: String) -> String {
    var lines = text.components(separatedBy: "\n")
    if text.hasSuffix("\n") {
      lines.removeLast()
    }
    if let spaces = SpaceYAML.blockRange(of: "spaces", in: lines) {
      let children = spaces.dropFirst()
      if let keyLine = children.first(where: { lines[$0].trimmingCharacters(in: .whitespaces).hasPrefix("\(key):") }) {
        let childIndent = indentation(lines[keyLine])
        var end = keyLine + 1
        while end < spaces.upperBound {
          let trimmed = lines[end].trimmingCharacters(in: .whitespaces)
          let indent = indentation(lines[end])
          guard !trimmed.isEmpty, indent > childIndent || (indent == childIndent && trimmed.hasPrefix("- ")) else {
            break
          }
          end += 1
        }
        lines.removeSubrange(keyLine..<end)
      }
    }
    var result = lines.joined(separator: "\n") + "\n"
    guard !values.isEmpty else {
      return result
    }
    result = append(to: key, in: result) { pad in values.map { pad + "- " + SpaceYAML.quote($0) } }
    return result
  }

  /// Returns `text` with `source` added to `spaces.contextSources`, unless listed.
  public static func appendContextSource(_ source: String, to text: String) -> String {
    let settings = try? Yams.load(yaml: text) as? [String: Any]
    let listed = ((settings?["spaces"] as? [String: Any])?["contextSources"] as? [String]) ?? []
    guard !listed.contains(source) else {
      return text
    }
    return append(to: "contextSources", in: text) { pad in [pad + "- " + SpaceYAML.quote(source)] }
  }

  /// Applies `edit` to the private settings file, creating it when missing.
  public static func editPrivate(_ edit: (String) -> String) throws {
    let path = YAMLSettings.privatePath
    let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
    try FileManager.default.createDirectory(
      atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try edit(text).write(toFile: path, atomically: true, encoding: .utf8)
  }
}
