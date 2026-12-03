import Foundation

/// Where a snippet is written in its source file, to open it there.
public enum SnippetLocator {
  /// Returns the 1-based line of the snippet at `index` in the top-level `snippets:` list of the YAML `contents`, nil
  /// when the list has fewer items.
  public static func line(ofSnippetAt index: Int, in contents: String) -> Int? {
    let lines = contents.components(separatedBy: "\n")
    guard let start = lines.firstIndex(where: { $0.hasPrefix("snippets:") }) else {
      return nil
    }
    var itemIndent: String?
    var count = 0
    for number in (start + 1)..<lines.count {
      let line = lines[number]
      let indent = String(line.prefix { $0 == " " })
      guard line.dropFirst(indent.count).hasPrefix("- ") || line.dropFirst(indent.count) == "-" else {
        if !line.isEmpty, !line.hasPrefix(" "), !line.hasPrefix("#") {
          return nil
        }
        continue
      }
      if itemIndent == nil {
        itemIndent = indent
      }
      guard indent == itemIndent else {
        continue
      }
      if count == index {
        return number + 1
      }
      count += 1
    }
    return nil
  }
}
