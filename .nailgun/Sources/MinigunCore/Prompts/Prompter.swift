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

/// Numbered prompts on the terminal (`/dev/tty`, stderr), until the TUI picker replaces them. Typing text that is not
/// numbers filters the list.
public struct TerminalPrompter: Prompter {
  /// Returns the prompter.
  public init() {}

  public func pick(_ title: String, items: [String], multiple: Bool, preselected: Set<Int>) throws -> [Int] {
    var shown = Array(items.indices)
    while true {
      write("\n\(title)\n")
      for (number, index) in shown.enumerated() {
        let mark = preselected.contains(index) ? "*" : " "
        write(String(format: "%@%3d) ", mark, number + 1) + items[index] + "\n")
      }
      let hint = multiple ? "numbers or ranges (e.g. 1 3-5), text to filter" : "a number, text to filter"
      let defaults = preselected.isEmpty ? "" : ", Enter for *"
      let answer = try read("\(hint)\(defaults): ")
      if answer.isEmpty {
        if !preselected.isEmpty {
          return preselected.sorted()
        }
        if shown.count == 1 {
          return shown
        }
        continue
      }
      if let numbers = Self.numbers(answer, count: shown.count), multiple || numbers.count == 1 {
        return numbers.map { shown[$0 - 1] }
      }
      let query = answer.lowercased()
      let filtered = items.indices.filter { items[$0].lowercased().contains(query) }
      if filtered.isEmpty {
        write("Nothing matches \(answer)\n")
      } else {
        shown = filtered
      }
    }
  }

  public func text(_ title: String, initial: String) throws -> String {
    let answer = try read(initial.isEmpty ? "\(title): " : "\(title) [\(initial)]: ")
    return answer.isEmpty ? initial : answer
  }

  public func confirm(_ title: String, default fallback: Bool) throws -> Bool {
    let answer = try read("\(title) [\(fallback ? "Y/n" : "y/N")]: ").lowercased()
    return answer.isEmpty ? fallback : answer.hasPrefix("y")
  }

  /// Returns the 1-based numbers of `answer` (`1 3-5`, commas allowed), nil when it is not only numbers in range.
  static func numbers(_ answer: String, count: Int) -> [Int]? {
    var result: [Int] = []
    for part in answer.split(whereSeparator: { $0 == " " || $0 == "," }) {
      let bounds = part.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
      guard let low = bounds.first ?? nil, let high = bounds.last ?? nil, bounds.count <= 2, low <= high, low >= 1,
        high <= count
      else {
        return nil
      }
      result += Array(low...high).filter { !result.contains($0) }
    }
    return result.isEmpty ? nil : result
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
