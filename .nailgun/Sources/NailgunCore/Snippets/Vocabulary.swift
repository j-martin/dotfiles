import Foundation

/// Checks the dictation vocabulary snippets, whose descriptions are the spoken words, see `DictationReplacements`.
public enum Vocabulary {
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
}
