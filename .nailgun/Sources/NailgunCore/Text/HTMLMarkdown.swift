import Foundation

/// Converts copied rich text, e.g. from Google Docs, Google Sheets or a web page, to Markdown: paragraphs, headings,
/// emphasis, links, images, lists, quotes, code and tables.
public enum HTMLMarkdown {
  /// Elements laid out inline, kept in the paragraph around them.
  private static let inlineNames: Set<String> = [
    "a", "abbr", "b", "bdi", "bdo", "br", "cite", "code", "del", "dfn", "em", "font", "i", "img", "ins", "kbd", "label",
    "mark", "q", "s", "samp", "small", "span", "strike", "strong", "sub", "sup", "time", "tt", "u", "var", "wbr",
  ]
  /// Elements without text to convert.
  private static let skippedNames: Set<String> = [
    "head", "style", "script", "title", "meta", "link", "colgroup", "col", "noscript", "template",
  ]

  /// Returns `html` as Markdown, else the tab-separated `text` as a table, nil without either.
  /// Parses HTML: not on the main thread.
  public static func markdown(html: String?, text: String?) -> String? {
    if let html, let markdown = markdown(html: html) {
      return markdown
    }
    return text.flatMap(MarkdownTable.markdown(tsv:))
  }

  /// Returns `html` as Markdown, nil when it has no text. Parses HTML: not on the main thread.
  public static func markdown(html: String) -> String? {
    guard let document = try? XMLDocument(xmlString: html, options: [.documentTidyHTML]),
      let root = (try? document.nodes(forXPath: "//*[local-name()='body']").first) ?? document.rootElement()
    else {
      return nil
    }
    let markdown = blocks(root.children ?? []).joined(separator: "\n\n")
    return markdown.isEmpty ? nil : markdown
  }

  /// Returns the first table of `html`, the outermost when nested, nil without one. Parses HTML: not on the main thread.
  static func firstTable(html: String) -> XMLNode? {
    let document = try? XMLDocument(xmlString: html, options: [.documentTidyHTML])
    return (try? document?.nodes(forXPath: "//*[local-name()='table']"))?.first
  }

  /// Returns the plain text of `node`, whitespace collapsed, `<br>` as a newline, nested tables left out.
  static func plainText(_ node: XMLNode) -> String {
    func walk(_ node: XMLNode) -> String {
      if node.kind == .text {
        return collapseKeepingEnds(node.stringValue ?? "")
      }
      switch name(node) {
      case "br": return "\n"
      case "table", "style", "script": return ""
      default: return (node.children ?? []).map(walk).joined()
      }
    }
    return clean((node.children ?? []).map(walk).joined())
  }

  /// Returns the text of `nodes` on one line or a few, emphasis, links and images as Markdown, line breaks kept.
  static func inlineText(_ nodes: [XMLNode]) -> String {
    return clean(nodes.map(inline).joined())
  }

  /// Returns the Markdown blocks of `nodes`, the inline ones between blocks gathered as paragraphs.
  private static func blocks(_ nodes: [XMLNode]) -> [String] {
    var result: [String] = []
    var paragraph = ""
    func flush() {
      let text = clean(paragraph)
      if !text.isEmpty {
        result.append(text)
      }
      paragraph = ""
    }
    for node in nodes {
      guard node.kind == .element, let name = name(node) else {
        if node.kind == .text {
          paragraph += inline(node)
        }
        continue
      }
      if skippedNames.contains(name) {
        continue
      }
      if inlineNames.contains(name) && !containsBlock(node) {
        paragraph += inline(node)
        continue
      }
      flush()
      let children = node.children ?? []
      switch name {
      case "h1", "h2", "h3", "h4", "h5", "h6":
        let text = inlineText(children).replacingOccurrences(of: "\n", with: " ")
        if !text.isEmpty {
          result.append(String(repeating: "#", count: Int(name.dropFirst()) ?? 1) + " " + text)
        }
      case "ul", "ol":
        let list = list(node, indent: "")
        if !list.isEmpty {
          result.append(list)
        }
      case "pre":
        let code = (node.stringValue ?? "").trimmingCharacters(in: .newlines)
        if !code.isEmpty {
          result.append("```\n" + code + "\n```")
        }
      case "blockquote":
        let quoted = blocks(children).joined(separator: "\n\n")
        if !quoted.isEmpty {
          result.append(Markdown.quote(quoted))
        }
      case "table":
        if let table = MarkdownTable.markdown(table: node) {
          result.append(table)
        }
      case "hr":
        result.append("---")
      default:
        result += blocks(children)
      }
    }
    flush()
    return result
  }

  /// Returns the items of the `ul` or `ol` `node`, each line after `indent`, nested lists indented under their item.
  private static func list(_ node: XMLNode, indent: String) -> String {
    let ordered = name(node) == "ol"
    var number = Int((node as? XMLElement)?.attribute(forName: "start")?.stringValue ?? "") ?? 1
    var lines: [String] = []
    for item in node.children ?? [] where name(item) == "li" {
      let marker = ordered ? "\(number). " : "- "
      number += 1
      var text = ""
      var nested: [String] = []
      for child in item.children ?? [] {
        if let childName = name(child), childName == "ul" || childName == "ol" {
          nested.append(list(child, indent: indent + String(repeating: " ", count: marker.count)))
        } else {
          text += inline(child) + (child.kind == .element && !inlineNames.contains(name(child) ?? "") ? " " : "")
        }
      }
      let itemIndent = indent + String(repeating: " ", count: marker.count)
      lines.append(indent + marker + clean(text).replacingOccurrences(of: "\n", with: "\n" + itemIndent))
      lines += nested.filter { !$0.isEmpty }
    }
    return lines.joined(separator: "\n")
  }

  /// Returns `node` as inline Markdown, its whitespace runs as single spaces, `<br>` as a newline.
  private static func inline(_ node: XMLNode) -> String {
    if node.kind == .text {
      return collapseKeepingEnds(node.stringValue ?? "")
    }
    guard node.kind == .element, let name = name(node) else {
      return ""
    }
    let element = node as? XMLElement
    let children = { (node.children ?? []).map(inline).joined() }
    let style = (element?.attribute(forName: "style")?.stringValue ?? "").lowercased()
      .replacingOccurrences(of: " ", with: "")
    switch name {
    case "br":
      return "\n"
    case "table", "style", "script", "head", "title":
      return ""
    case "a":
      let title = collapse(children())
      guard let href = element?.attribute(forName: "href")?.stringValue, !href.isEmpty, !href.hasPrefix("#") else {
        return children()
      }
      return Markdown.link(title: title.isEmpty ? href : title, url: href)
    case "img":
      let alt = element?.attribute(forName: "alt")?.stringValue ?? ""
      guard let src = element?.attribute(forName: "src")?.stringValue, !src.isEmpty, !src.hasPrefix("data:") else {
        return alt
      }
      return "![" + alt + "](" + src + ")"
    case "code", "kbd", "tt", "samp":
      let code = collapse(node.stringValue ?? "")
      return code.isEmpty ? "" : "`" + code + "`"
    case "b", "strong":
      return isNormalWeight(style) ? children() : wrap(children(), "**")
    case "i", "em", "cite":
      return wrap(children(), "*")
    case "s", "del", "strike":
      return wrap(children(), "~~")
    case "span", "font":
      var text = children()
      if isBold(style) {
        text = wrap(text, "**")
      }
      if style.contains("font-style:italic") {
        text = wrap(text, "*")
      }
      return text
    default:
      return children()
    }
  }

  /// Whether a `style` attribute, lowercased without spaces, sets a bold weight, e.g. Google Docs' `font-weight:700`.
  private static func isBold(_ style: String) -> Bool {
    return ["font-weight:bold", "font-weight:600", "font-weight:700", "font-weight:800", "font-weight:900"]
      .contains { style.contains($0) }
  }

  /// Whether a `style` attribute resets the weight, e.g. the `<b>` Google Docs wraps a whole copy in.
  private static func isNormalWeight(_ style: String) -> Bool {
    return style.contains("font-weight:normal") || style.contains("font-weight:400")
  }

  /// Returns `text` between `mark`s, its leading and trailing spaces kept outside: ` a ` -> ` **a** `.
  private static func wrap(_ text: String, _ mark: String) -> String {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty {
      return text
    }
    let leading = text.first?.isWhitespace == true ? " " : ""
    let trailing = text.last?.isWhitespace == true ? " " : ""
    return leading + mark + trimmed + mark + trailing
  }

  /// Returns the lowercased local name of an element, nil for another node.
  private static func name(_ node: XMLNode) -> String? {
    return node.kind == .element ? node.localName?.lowercased() : nil
  }

  /// Whether an element holds a block, e.g. the `<b>` Google Docs wraps its paragraphs in.
  private static func containsBlock(_ node: XMLNode) -> Bool {
    return (node.children ?? []).contains { child in
      guard let name = name(child) else {
        return false
      }
      return (!inlineNames.contains(name) && !skippedNames.contains(name)) || containsBlock(child)
    }
  }

  /// Returns `text` with its whitespace runs as single spaces, trimmed.
  private static func collapse(_ text: String) -> String {
    return text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
  }

  /// Returns `text` with its whitespace runs as single spaces, a space kept at either end that had whitespace.
  private static func collapseKeepingEnds(_ text: String) -> String {
    let collapsed = collapse(text)
    if collapsed.isEmpty {
      return text.isEmpty ? "" : " "
    }
    let leading = text.first?.isWhitespace == true ? " " : ""
    let trailing = text.last?.isWhitespace == true ? " " : ""
    return leading + collapsed + trailing
  }

  /// Returns inline Markdown with each line's whitespace collapsed, blank lines dropped.
  private static func clean(_ text: String) -> String {
    return text.split(separator: "\n").map { collapse(String($0)) }.filter { !$0.isEmpty }.joined(separator: "\n")
  }
}
