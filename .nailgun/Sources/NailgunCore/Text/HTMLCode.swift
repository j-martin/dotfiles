import Foundation

/// Tells whether copied rich text is code, from its HTML: all its text monospaced.
public enum HTMLCode {
  /// Elements whose text is monospaced unless their style says otherwise.
  private static let codeNames: Set<String> = ["pre", "code", "kbd", "samp", "tt", "xmp", "listing"]
  /// Elements without visible text.
  private static let skippedNames: Set<String> = [
    "head", "style", "script", "title", "meta", "link", "noscript", "template",
  ]
  /// Font families, lowercased, taken as monospaced.
  private static let monospacedFonts = [
    "monospace", "menlo", "monaco", "sfmono", "sf mono", "consolas", "courier", "jetbrains mono", "fira code",
    "fira mono", "source code", "roboto mono", "dejavu sans mono", "liberation mono", "ubuntu mono", "cascadia",
    "ibm plex mono", "hack", "inconsolata",
  ]

  /// Returns whether all the visible text of `html` is monospaced: in a `<pre>`, `<code>` and the like, or under a
  /// monospaced `font-family` style, as Chromium browsers copy it; false without text. Parses HTML: not on the main
  /// thread for large ones.
  public static func isMonospaced(html: String) -> Bool {
    guard let document = try? XMLDocument(xmlString: html, options: [.documentTidyHTML]),
      let root = (try? document.nodes(forXPath: "//*[local-name()='body']").first) ?? document.rootElement()
    else {
      return false
    }
    var text = false
    var proportional = false
    func walk(_ node: XMLNode, monospaced: Bool) {
      if node.kind == .text {
        if node.stringValue?.contains(where: { !$0.isWhitespace }) == true {
          text = true
          proportional = proportional || !monospaced
        }
        return
      }
      guard node.kind == .element, let element = node as? XMLElement else {
        return
      }
      let name = (element.localName ?? element.name ?? "").lowercased()
      if skippedNames.contains(name) {
        return
      }
      var inner = monospaced || codeNames.contains(name)
      if let family = fontFamily(element.attribute(forName: "style")?.stringValue) {
        inner = isMonospaced(family: family)
      }
      for child in element.children ?? [] {
        walk(child, monospaced: inner)
      }
    }
    for child in root.children ?? [] {
      walk(child, monospaced: false)
    }
    return text && !proportional
  }

  /// Returns the `font-family` of a `style` attribute, nil without one.
  private static func fontFamily(_ style: String?) -> String? {
    guard let style else {
      return nil
    }
    for declaration in style.split(separator: ";") {
      let parts = declaration.split(separator: ":", maxSplits: 1)
      if parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "font-family" {
        return parts[1].trimmingCharacters(in: .whitespaces)
      }
    }
    return nil
  }

  /// Whether the first font of `family`, a CSS font-family list, is monospaced.
  private static func isMonospaced(family: String) -> Bool {
    let first =
      family.split(separator: ",").first.map {
        $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"' ")).lowercased()
      } ?? ""
    return monospacedFonts.contains { first.contains($0) }
  }
}
