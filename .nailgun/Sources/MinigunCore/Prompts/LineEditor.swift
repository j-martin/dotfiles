import Foundation

#if canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

/// Pure Emacs/readline-style single-line editor model (`^A`/`^E`, `^B`/`^F`, `⌥B`/`⌥F`, `^W`/`⌥⌫`, `⌥D`, `^K`, `^U`,
/// `^Y`, `^D`, `^T`, arrows, Home/End, Delete) and its `/dev/tty` raw-mode reader.
public struct LineEditor: Equatable, Sendable {
  /// The edited characters.
  public private(set) var characters: [Character]
  /// Cursor index in `0...characters.count`.
  public private(set) var cursor: Int
  /// Last killed text, inserted by `^Y`.
  public private(set) var killRing: String = ""

  /// Current text of the buffer.
  public var text: String {
    return String(characters)
  }

  /// Creates an editor prefilled with `initial`, cursor at its end.
  public init(initial: String = "") {
    self.characters = Array(initial)
    self.cursor = self.characters.count
  }

  /// Logical key events for the line editor.
  public enum Key: Equatable, Sendable {
    case character(Character)
    case submit
    case cancel
    case left, right, home, end
    case wordLeft, wordRight
    case backspace, deleteForward
    case killWordBackward, killWordForward
    case killToEnd, killToStart
    case yank, transpose
    case eof
  }

  /// Result of applying a key event.
  public enum Outcome: Equatable, Sendable {
    case editing
    case submitted(String)
    case cancelled
  }

  /// Applies `key` to the buffer and returns whether editing continues, submitted, or cancelled.
  @discardableResult
  public mutating func apply(_ key: Key) -> Outcome {
    switch key {
    case .submit:
      return .submitted(text)
    case .cancel:
      return .cancelled
    case .eof:
      if characters.isEmpty {
        return .cancelled
      }
      if cursor < characters.count {
        characters.remove(at: cursor)
      }
    case .character(let char):
      characters.insert(char, at: cursor)
      cursor += 1
    case .left:
      if cursor > 0 {
        cursor -= 1
      }
    case .right:
      if cursor < characters.count {
        cursor += 1
      }
    case .home:
      cursor = 0
    case .end:
      cursor = characters.count
    case .wordLeft:
      cursor = previousWordBoundary(from: cursor)
    case .wordRight:
      cursor = nextWordBoundary(from: cursor)
    case .backspace:
      if cursor > 0 {
        cursor -= 1
        characters.remove(at: cursor)
      }
    case .deleteForward:
      if cursor < characters.count {
        characters.remove(at: cursor)
      }
    case .killWordBackward:
      let start = previousWordBoundary(from: cursor)
      if start < cursor {
        killRing = String(characters[start..<cursor])
        characters.removeSubrange(start..<cursor)
        cursor = start
      }
    case .killWordForward:
      let end = nextWordBoundary(from: cursor)
      if cursor < end {
        killRing = String(characters[cursor..<end])
        characters.removeSubrange(cursor..<end)
      }
    case .killToEnd:
      if cursor < characters.count {
        killRing = String(characters[cursor...])
        characters.removeSubrange(cursor...)
      }
    case .killToStart:
      if cursor > 0 {
        killRing = String(characters[..<cursor])
        characters.removeSubrange(..<cursor)
        cursor = 0
      }
    case .yank:
      if !killRing.isEmpty {
        let inserted = Array(killRing)
        characters.insert(contentsOf: inserted, at: cursor)
        cursor += inserted.count
      }
    case .transpose:
      guard characters.count >= 2, cursor > 0 else {
        break
      }
      let right = cursor == characters.count ? cursor - 1 : cursor
      let left = right - 1
      characters.swapAt(left, right)
      cursor = min(characters.count, right + 1)
    }
    return .editing
  }

  private func previousWordBoundary(from index: Int) -> Int {
    var i = index
    while i > 0 && !Self.isWordCharacter(characters[i - 1]) {
      i -= 1
    }
    while i > 0 && Self.isWordCharacter(characters[i - 1]) {
      i -= 1
    }
    return i
  }

  private func nextWordBoundary(from index: Int) -> Int {
    var i = index
    while i < characters.count && !Self.isWordCharacter(characters[i]) {
      i += 1
    }
    while i < characters.count && Self.isWordCharacter(characters[i]) {
      i += 1
    }
    return i
  }

  private static func isWordCharacter(_ character: Character) -> Bool {
    return character.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) || $0 == "_" }
  }

  /// Reads one line on `/dev/tty` in raw mode with Emacs/readline bindings, prefilled with `initial`.
  public static func read(prompt: String, initial: String = "") throws -> String {
    let descriptor = open("/dev/tty", O_RDWR)
    guard descriptor >= 0 else {
      throw PromptCancelled("No terminal to ask: \(prompt)")
    }
    defer { close(descriptor) }
    var original = termios()
    guard tcgetattr(descriptor, &original) == 0 else {
      throw PromptCancelled("No terminal to ask: \(prompt)")
    }
    var raw = original
    raw.c_lflag &= ~tcflag_t(ECHO | ICANON | ISIG | IEXTEN)
    raw.c_iflag &= ~tcflag_t(IXON | ICRNL)
    tcsetattr(descriptor, TCSAFLUSH, &raw)
    defer {
      tcsetattr(descriptor, TCSAFLUSH, &original)
    }
    var editor = LineEditor(initial: initial)
    render(descriptor, prompt: prompt, editor: editor)
    while true {
      guard let key = readKey(from: descriptor) else {
        continue
      }
      switch editor.apply(key) {
      case .editing:
        render(descriptor, prompt: prompt, editor: editor)
      case .submitted(let value):
        writeAll(descriptor, "\r\n")
        return value.trimmingCharacters(in: .whitespaces)
      case .cancelled:
        writeAll(descriptor, "\r\n")
        throw PromptCancelled("Cancelled: \(prompt)")
      }
    }
  }

  private static func render(_ descriptor: Int32, prompt: String, editor: LineEditor) {
    let tail = editor.characters.count - editor.cursor
    var output = "\r" + prompt + editor.text + "\u{1B}[K"
    if tail > 0 {
      output += "\u{1B}[\(tail)D"
    }
    writeAll(descriptor, output)
  }

  private static func readKey(from descriptor: Int32) -> Key? {
    guard let byte = readByte(descriptor) else {
      return .cancel
    }
    switch byte {
    case 0x0D, 0x0A: return .submit
    case 0x03: return .cancel
    case 0x01: return .home
    case 0x02: return .left
    case 0x04: return .eof
    case 0x05: return .end
    case 0x06: return .right
    case 0x08, 0x7F: return .backspace
    case 0x0B: return .killToEnd
    case 0x14: return .transpose
    case 0x15: return .killToStart
    case 0x17: return .killWordBackward
    case 0x19: return .yank
    case 0x1B:
      return readEscape(from: descriptor)
    default:
      if byte < 0x20 {
        return nil
      }
      return readUTF8(first: byte, from: descriptor).map { .character($0) }
    }
  }

  private static func readEscape(from descriptor: Int32) -> Key? {
    guard hasPendingInput(descriptor, timeoutMs: 30), let next = readByte(descriptor) else {
      return .cancel
    }
    switch next {
    case UInt8(ascii: "b"), UInt8(ascii: "B"): return .wordLeft
    case UInt8(ascii: "f"), UInt8(ascii: "F"): return .wordRight
    case UInt8(ascii: "d"), UInt8(ascii: "D"): return .killWordForward
    case 0x7F, 0x08: return .killWordBackward
    case UInt8(ascii: "["), UInt8(ascii: "O"):
      return readCSI(from: descriptor)
    default:
      return nil
    }
  }

  private static func readCSI(from descriptor: Int32) -> Key? {
    var sequence: [UInt8] = []
    while hasPendingInput(descriptor, timeoutMs: 30), let byte = readByte(descriptor) {
      sequence.append(byte)
      if byte >= 0x40 && byte <= 0x7E {
        break
      }
      if sequence.count >= 8 {
        break
      }
    }
    let text = String(decoding: sequence, as: UTF8.self)
    switch text {
    case "D": return .left
    case "C": return .right
    case "H", "1~", "7~": return .home
    case "F", "4~", "8~": return .end
    case "3~": return .deleteForward
    case "1;3D", "1;5D", "1;9D": return .wordLeft
    case "1;3C", "1;5C", "1;9C": return .wordRight
    default: return nil
    }
  }

  private static func readUTF8(first: UInt8, from descriptor: Int32) -> Character? {
    let expected: Int
    if first & 0x80 == 0 {
      expected = 1
    } else if first & 0xE0 == 0xC0 {
      expected = 2
    } else if first & 0xF0 == 0xE0 {
      expected = 3
    } else if first & 0xF8 == 0xF0 {
      expected = 4
    } else {
      return nil
    }
    var bytes = [first]
    while bytes.count < expected, let next = readByte(descriptor) {
      bytes.append(next)
    }
    return String(bytes: bytes, encoding: .utf8)?.first
  }

  private static func readByte(_ descriptor: Int32) -> UInt8? {
    var byte: UInt8 = 0
    while true {
      let count = Foundation.read(descriptor, &byte, 1)
      if count == 1 {
        return byte
      }
      if count == 0 {
        return nil
      }
      if errno != EINTR {
        return nil
      }
    }
  }

  private static func hasPendingInput(_ descriptor: Int32, timeoutMs: Int32) -> Bool {
    var pfd = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
    return poll(&pfd, 1, timeoutMs) > 0 && (pfd.revents & Int16(POLLIN)) != 0
  }

  private static func writeAll(_ descriptor: Int32, _ text: String) {
    let data = Data(text.utf8)
    data.withUnsafeBytes { pointer in
      guard let base = pointer.baseAddress else {
        return
      }
      var written = 0
      while written < data.count {
        let count = Foundation.write(descriptor, base.advanced(by: written), data.count - written)
        if count <= 0 {
          if errno == EINTR {
            continue
          }
          break
        }
        written += count
      }
    }
  }
}
