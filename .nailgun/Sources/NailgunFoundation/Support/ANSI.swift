import Foundation

/// Text holding the escape sequences a terminal reads as colors and styles, e.g. what `bat --color=always` prints.
public enum ANSI {
  private static let escape: Unicode.Scalar = "\u{1B}"
  /// Ends every color and style.
  public static let reset = "\u{1B}[0m"

  /// Returns `text` without its escape sequences.
  public static func strip(_ text: String) -> String {
    guard text.unicodeScalars.contains(escape) else {
      return text
    }
    var result = String.UnicodeScalarView()
    var scalars = text.unicodeScalars.makeIterator()
    while let scalar = scalars.next() {
      if scalar == escape {
        skipSequence(&scalars)
      } else {
        result.append(scalar)
      }
    }
    return String(result)
  }

  /// Returns the first `columns` characters of the line `text` shows, its escape sequences kept and not counted, ended
  /// by a reset when it holds any, so its colors never run into the next line.
  public static func clip(_ text: String, _ columns: Int) -> String {
    guard text.unicodeScalars.contains(escape) else {
      return String(text.prefix(max(columns, 1)))
    }
    var result = String.UnicodeScalarView()
    var shown = 0
    var scalars = text.unicodeScalars.makeIterator()
    while let scalar = scalars.next() {
      if scalar == escape {
        result.append(scalar)
        result.append(contentsOf: skipSequence(&scalars))
      } else if shown < max(columns, 1) {
        result.append(scalar)
        shown += 1
      }
    }
    return String(result) + reset
  }

  /// Consumes the rest of an escape sequence from `scalars`, its escape already read, and returns it: a CSI one
  /// (`[`, parameters, then a final byte), else the one character after the escape.
  @discardableResult
  private static func skipSequence(_ scalars: inout String.UnicodeScalarView.Iterator) -> [Unicode.Scalar] {
    guard let first = scalars.next() else {
      return []
    }
    var sequence = [first]
    guard first == "[" else {
      return sequence
    }
    while let scalar = scalars.next() {
      sequence.append(scalar)
      if (0x40...0x7E).contains(scalar.value) {
        break
      }
    }
    return sequence
  }
}
