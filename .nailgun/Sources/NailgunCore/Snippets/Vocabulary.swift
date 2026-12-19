import Foundation

/// Builds the MacParakeet vocabulary (spoken word -> replacement) from snippets.
public enum Vocabulary {
  // Keys written first, in this order, the others follow sorted, so rewriting the file only shows real changes.
  private static let keyOrder = [
    "schema", "version", "appVersion", "exportedAt", "customWords", "textSnippets", "word", "replacement",
    "isEnabled", "createdAt",
  ]

  private static let wordFields = ["word", "replacement", "isEnabled", "createdAt"]

  /// Returns `existing` with its custom words replaced by the snippets that have a description and optional anchor
  /// words (entries without a replacement, used for recognition-time boosting).
  /// Words already present keep their creation date and enabled state.
  public static func build(
    existing: [String: Any]?, snippets: [Snippet], words anchorWords: [String] = [], now: String
  ) -> [String: Any] {
    var document: [String: Any] = [
      "schema": "macparakeet.vocabulary", "version": 1, "customWords": [Any](), "textSnippets": [Any](),
    ]
    var previousByWord: [String: [String: Any]] = [:]
    for (key, value) in existing ?? [:] {
      document[key] = value
    }
    for word in (existing?["customWords"] as? [[String: Any]]) ?? [] {
      if let name = word["word"] as? String {
        previousByWord[name.lowercased()] = word
      }
    }
    var entries: [[String: Any]] = []
    var seen = Set<String>()
    for snippet in snippets {
      guard let desc = snippet.description, snippet.skipVocabulary != true else {
        continue
      }
      seen.insert(desc.lowercased())
      let previous = previousByWord[desc.lowercased()]
      entries.append([
        "word": desc,
        "replacement": snippet.text,
        "isEnabled": (previous?["isEnabled"] as? Bool) ?? true,
        "createdAt": (previous?["createdAt"] as? String) ?? now,
      ])
    }
    for rawWord in anchorWords {
      let word = rawWord.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !word.isEmpty, seen.insert(word.lowercased()).inserted else {
        continue
      }
      let previous = previousByWord[word.lowercased()]
      entries.append([
        "word": word,
        "isEnabled": (previous?["isEnabled"] as? Bool) ?? true,
        "createdAt": (previous?["createdAt"] as? String) ?? now,
      ])
    }
    document["customWords"] = entries
    return document
  }

  /// Returns a message per vocabulary snippet without a trigger or description, and per duplicate trigger, alias or
  /// description.
  public static func errors(_ snippets: [Snippet], source: String) -> [String] {
    var errors: [String] = []
    var triggers = Set<String>()
    var descriptions = Set<String>()
    for (index, snippet) in snippets.enumerated() {
      guard let desc = snippet.description, !(snippet.trigger ?? "").isEmpty else {
        errors.append("\(source): snippet \(index + 1) needs a trigger and a description")
        continue
      }
      for trigger in snippet.triggers where !triggers.insert(trigger).inserted {
        errors.append("\(source): duplicate trigger \(trigger)")
      }
      if !descriptions.insert(desc).inserted {
        errors.append("\(source): duplicate description \(desc)")
      }
    }
    return errors
  }

  /// Returns whether the custom words of `updated` differ from the ones of `existing`.
  public static func hasChanged(existing: [String: Any]?, updated: [String: Any]) -> Bool {
    guard let previous = existing?["customWords"] as? [[String: Any]] else {
      return true
    }
    let words = (updated["customWords"] as? [[String: Any]]) ?? []
    if previous.count != words.count {
      return true
    }
    for (old, new) in zip(previous, words) {
      for field in wordFields where !isEqual(old[field], new[field]) {
        return true
      }
    }
    return false
  }

  /// Returns `document` as pretty JSON with its keys in a stable order, ending with a newline.
  public static func encode(_ document: [String: Any]) -> String {
    return encodeValue(document, indent: "") + "\n"
  }

  private static func isEqual(_ a: Any?, _ b: Any?) -> Bool {
    switch (a, b) {
    case (nil, nil): return true
    case (let a as String, let b as String): return a == b
    case (let a as Bool, let b as Bool): return a == b
    default: return false
    }
  }

  private static func rank(_ key: String) -> Int {
    return keyOrder.firstIndex(of: key) ?? Int.max
  }

  private static func encodeString(_ value: String) -> String {
    var result = "\""
    for scalar in value.unicodeScalars {
      switch scalar {
      case "\"": result += "\\\""
      case "\\": result += "\\\\"
      case "\n": result += "\\n"
      case "\r": result += "\\r"
      case "\t": result += "\\t"
      default:
        if scalar.value < 0x20 || scalar.value == 0x7F {
          result += String(format: "\\u%04x", scalar.value)
        } else {
          result.unicodeScalars.append(scalar)
        }
      }
    }
    return result + "\""
  }

  private static func encodeValue(_ value: Any, indent: String) -> String {
    let inner = indent + "  "
    switch value {
    case let string as String:
      return encodeString(string)
    case let number as NSNumber:
      if CFGetTypeID(number) == CFBooleanGetTypeID() {
        return number.boolValue ? "true" : "false"
      }
      if CFNumberIsFloatType(number) {
        return String(format: "%.17g", number.doubleValue)
      }
      return number.stringValue
    case let list as [Any]:
      if list.isEmpty {
        return "[]"
      }
      return "[\n" + list.map { inner + encodeValue($0, indent: inner) }.joined(separator: ",\n") + "\n" + indent + "]"
    case let object as [String: Any]:
      if object.isEmpty {
        return "[]"
      }
      let keys = object.keys.sorted { rank($0) != rank($1) ? rank($0) < rank($1) : $0 < $1 }
      return "{\n"
        + keys.map { inner + encodeString($0) + ": " + encodeValue(object[$0]!, indent: inner) }.joined(
          separator: ",\n")
        + "\n" + indent + "}"
    default:
      return "null"
    }
  }
}
