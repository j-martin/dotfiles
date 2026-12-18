import Foundation

/// The Confluence page a copied URL refers to, on the Jira site under its `confluencePath` (see `AtlassianSettings`).
public struct ClipConfluencePage: Hashable, Sendable, Codable {
  public var url: String
  /// Key of its space, e.g. `ENG` in `/wiki/spaces/ENG/pages/123/Title`.
  public var space: String?
  /// ID of the page, e.g. `123`.
  public var id: String?
  /// Its title, from the URL.
  public var title: String?

  public init(url: String, space: String? = nil, id: String? = nil, title: String? = nil) {
    self.url = url
    self.space = space
    self.id = id
    self.title = title
  }

  /// Returns the page `text` refers to: a URL of the Jira site under `confluencePath`, nil for another text.
  public static func parse(_ text: String, config: AtlassianSettings) -> ClipConfluencePage? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    var base = config.url
    while base.hasSuffix("/") {
      base.removeLast()
    }
    let path = "/" + config.confluencePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    guard !base.isEmpty, text.hasPrefix(base + path + "/"), !text.contains(where: \.isWhitespace),
      let components = URLComponents(string: text)
    else {
      return nil
    }
    let parts = components.path.dropFirst(path.count).split(separator: "/").map(String.init)
    var page = ClipConfluencePage(url: text)
    if let index = parts.firstIndex(of: "spaces"), index + 1 < parts.count {
      page.space = parts[index + 1]
    }
    if let index = parts.firstIndex(of: "pages"), index + 1 < parts.count, Int(parts[index + 1]) != nil {
      page.id = parts[index + 1]
      if index + 2 < parts.count {
        page.title = parts[index + 2].replacingOccurrences(of: "+", with: " ").removingPercentEncoding
      }
    }
    if page.id == nil, let id = components.queryItems?.first(where: { $0.name == "pageId" })?.value {
      page.id = id
    }
    return page
  }

  /// What its copies share: its page ID, else its URL without query or fragment.
  public var groupKey: String {
    if let id {
      return "confluence:" + id
    }
    var components = URLComponents(string: url)
    components?.query = nil
    components?.fragment = nil
    return "confluence:" + (components?.string ?? url)
  }

  /// Its space, as known, e.g. `ENG`.
  public var reference: String? {
    return space
  }

  /// Returns the preview of the clipboard picker: its title, its space, then its URL.
  public var preview: String {
    return [title, space.map { "Space " + $0 }, url].compactMap { $0 }.joined(separator: "\n\n")
  }
}
