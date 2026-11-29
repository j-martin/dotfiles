import Foundation

/// Message drafts of Obsidian: file names and initial content.
public enum ObsidianDraft {
  /// Longest title kept in a file name, in characters.
  public static let maxTitleLength = 100

  private static let forbidden = CharacterSet(charactersIn: "\\/:*\"<>|?#^[]")

  /// Returns `<date>T<HH-MM-SS> - <title>.md` in local time, dashes replacing the colons Obsidian forbids, and the
  /// characters it does not allow in file names or that break links to them replaced by spaces.
  public static func fileName(time: Date, title: String, timeZone: TimeZone = .current) -> String {
    let replaced = String(
      String.UnicodeScalarView(title.unicodeScalars.map { forbidden.contains($0) ? " " : $0 }))
    var clean = replaced.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    clean = String(clean.drop(while: { $0.isWhitespace || $0 == "." }))
    if clean.unicodeScalars.count > maxTitleLength {
      clean = String(String.UnicodeScalarView(clean.unicodeScalars.prefix(maxTitleLength)))
      while clean.last?.isWhitespace == true {
        clean.removeLast()
      }
    }
    if clean.isEmpty {
      clean = "Draft"
    }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = timeZone
    formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
    return formatter.string(from: time) + " - " + clean + ".md"
  }

  /// Returns the initial note content, a markdown link to `url` when there is one.
  public static func content(title: String?, url: String?) -> String {
    guard let title, let url else {
      return ""
    }
    return Markdown.link(title: title, url: url) + "\n\n"
  }

  /// Characters kept as is in the values of an Obsidian URL; Obsidian reads `+` as a space.
  private static let urlValueCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))

  /// Returns the `obsidian://new` URL creating and opening the note at `path` of `vault` with `content`, the `.md`
  /// extension left to Obsidian.
  public static func newNoteURL(vault: String, path: String, content: String) -> URL? {
    let file = path.hasSuffix(".md") ? String(path.dropLast(3)) : path
    let query = [("vault", vault), ("file", file), ("content", content)].map { name, value in
      name + "=" + (value.addingPercentEncoding(withAllowedCharacters: urlValueCharacters) ?? "")
    }
    return URL(string: "obsidian://new?" + query.joined(separator: "&"))
  }
}

/// The active note of Obsidian, as printed by `obsidian eval`.
public struct ObsidianFile: Equatable, Sendable, Decodable {
  public var title: String
  public var path: String
  public var line: Int?
  public var endLine: Int?

  /// Returns the note of the output of `obsidian eval`, `=> <JSON>`, nil without an active note or when it is not
  /// that.
  public static func parse(output: String) -> ObsidianFile? {
    let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.hasPrefix("=>") else {
      return nil
    }
    let json = trimmed.dropFirst(2).trimmingCharacters(in: .whitespacesAndNewlines)
    guard json != "null" else {
      return nil
    }
    return try? JSONDecoder().decode(ObsidianFile.self, from: Data(json.utf8))
  }
}
