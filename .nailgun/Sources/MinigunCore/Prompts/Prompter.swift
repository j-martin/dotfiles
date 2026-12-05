import Foundation

/// The prompts of the space commands, answered in a terminal or by nailgun's UI, so commands never know which.
public protocol Prompter {
  /// Returns the indices of the picked `items`, one unless `multiple`, `preselected` marked first.
  func pick(_ title: String, items: [String], multiple: Bool, preselected: Set<Int>) throws -> [Int]
  /// Returns the text typed, `initial` when nothing is.
  func text(_ title: String, initial: String) throws -> String
  /// Returns whether the answer is yes.
  func confirm(_ title: String, default: Bool) throws -> Bool
}

/// Thrown when a prompt is cancelled or cannot be shown.
public struct PromptCancelled: Error, CustomStringConvertible {
  public var description: String

  /// Returns the cancellation of the prompt `title`.
  public init(_ description: String) {
    self.description = description
  }
}

extension Prompter {
  /// Returns the index of the picked item.
  public func pickOne(_ title: String, items: [String], preselected: Int? = nil) throws -> Int {
    let picked = try pick(title, items: items, multiple: false, preselected: preselected.map { [$0] } ?? [])
    guard let first = picked.first else {
      throw PromptCancelled(title)
    }
    return first
  }
}

/// Prompts on the terminal (`/dev/tty`): the terminal picker for picks, line reads for text and confirmations.
public struct TerminalPrompter: Prompter {
  /// Returns the prompter.
  public init() {}

  public func pick(_ title: String, items: [String], multiple: Bool, preselected: Set<Int>) throws -> [Int] {
    return try TerminalPicker.run(title: title, items: items, multiple: multiple, preselected: preselected)
  }

  public func text(_ title: String, initial: String) throws -> String {
    let answer = try read(initial.isEmpty ? "\(title): " : "\(title) [\(initial)]: ")
    return answer.isEmpty ? initial : answer
  }

  public func confirm(_ title: String, default fallback: Bool) throws -> Bool {
    let answer = try read("\(title) [\(fallback ? "Y/n" : "y/N")]: ").lowercased()
    return answer.isEmpty ? fallback : answer.hasPrefix("y")
  }

  private func write(_ text: String) {
    FileHandle.standardError.write(Data(text.utf8))
  }

  private func read(_ prompt: String) throws -> String {
    write(prompt)
    guard let tty = FileHandle(forReadingAtPath: "/dev/tty") else {
      throw PromptCancelled("No terminal to ask: \(prompt)")
    }
    defer { try? tty.close() }
    var bytes = Data()
    while true {
      let byte = tty.readData(ofLength: 1)
      guard let first = byte.first else {
        throw PromptCancelled("Cancelled: \(prompt)")
      }
      if first == UInt8(ascii: "\n") {
        break
      }
      bytes.append(first)
    }
    return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespaces)
  }
}
