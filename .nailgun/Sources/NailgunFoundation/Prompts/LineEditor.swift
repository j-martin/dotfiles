import Foundation

#if canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

/// Pure Emacs/readline-style single- or multi-line editor model (`^A`/`^E`, `^B`/`^F`, `⌥B`/`⌥F`, `^W`/`⌥⌫`, `⌥D`,
/// `^K`, `^U`, `^Y`, `^D`, `^T`, arrows, Home/End, Delete, `⇧⏎`/`⌥⏎`/`^J` for newlines) and its `/dev/tty` raw-mode
/// reader. Accidental `^C` or `ESC` never discards typed text: only `^D` or `ESC` on an empty buffer cancels.
public struct LineEditor: Equatable, Sendable {
  /// The edited characters (may include `\n` for multi-line input).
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
    case newline
    case submit
    case cancelIfEmpty
    case left, right, up, down, home, end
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
    case .cancelIfEmpty:
      if characters.isEmpty {
        return .cancelled
      }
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
    case .newline:
      characters.insert("\n", at: cursor)
      cursor += 1
    case .left:
      if cursor > 0 {
        cursor -= 1
      }
    case .right:
      if cursor < characters.count {
        cursor += 1
      }
    case .up:
      cursor = moveVertically(delta: -1)
    case .down:
      cursor = moveVertically(delta: 1)
    case .home:
      cursor = lineStart(of: cursor)
    case .end:
      cursor = lineEnd(of: cursor)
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
      let end = lineEnd(of: cursor)
      if cursor < end {
        killRing = String(characters[cursor..<end])
        characters.removeSubrange(cursor..<end)
      } else if cursor < characters.count, characters[cursor] == "\n" {
        killRing = "\n"
        characters.remove(at: cursor)
      }
    case .killToStart:
      let start = lineStart(of: cursor)
      if start < cursor {
        killRing = String(characters[start..<cursor])
        characters.removeSubrange(start..<cursor)
        cursor = start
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

  private func lineStart(of index: Int) -> Int {
    var i = index
    while i > 0 && characters[i - 1] != "\n" {
      i -= 1
    }
    return i
  }

  private func lineEnd(of index: Int) -> Int {
    var i = index
    while i < characters.count && characters[i] != "\n" {
      i += 1
    }
    return i
  }

  private func moveVertically(delta: Int) -> Int {
    let start = lineStart(of: cursor)
    let column = cursor - start
    if delta < 0 {
      guard start > 0 else {
        return cursor
      }
      let prevEnd = start - 1
      let prevStart = lineStart(of: prevEnd)
      return min(prevStart + column, prevEnd)
    } else {
      let end = lineEnd(of: cursor)
      guard end < characters.count else {
        return cursor
      }
      let nextStart = end + 1
      let nextEnd = lineEnd(of: nextStart)
      return min(nextStart + column, nextEnd)
    }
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

  /// Reads a single- or multi-line response on `/dev/tty` in raw mode with Emacs/readline bindings, prefilled with
  /// `initial`. `⇧⏎`, `⌥⏎`, or `^J` inserts a newline; `⏎` submits; `^C` is ignored and `ESC`/`^D` only cancel an
  /// empty buffer.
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
    writeAll(descriptor, "\u{1B}[?2004h")
    defer {
      writeAll(descriptor, "\u{1B}[?2004l")
      tcsetattr(descriptor, TCSAFLUSH, &original)
    }
    var editor = LineEditor(initial: initial)
    var state = RenderState()
    var pasting = false
    render(descriptor, prompt: prompt, editor: editor, state: &state)
    while true {
      guard let key = readKey(from: descriptor, pasting: &pasting) else {
        continue
      }
      switch editor.apply(key) {
      case .editing:
        render(descriptor, prompt: prompt, editor: editor, state: &state)
      case .submitted(let value):
        moveToEnd(descriptor, state: state)
        writeAll(descriptor, "\r\n")
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
      case .cancelled:
        moveToEnd(descriptor, state: state)
        writeAll(descriptor, "\r\n")
        throw PromptCancelled("Cancelled: \(prompt)")
      }
    }
  }

  private struct RenderState {
    var cursorRow = 0
    var totalRows = 1
  }

  private static func moveToEnd(_ descriptor: Int32, state: RenderState) {
    let down = state.totalRows - 1 - state.cursorRow
    if down > 0 {
      writeAll(descriptor, "\u{1B}[\(down)B")
    }
  }

  private static func render(_ descriptor: Int32, prompt: String, editor: LineEditor, state: inout RenderState) {
    var output = ""
    if state.cursorRow > 0 {
      output += "\u{1B}[\(state.cursorRow)A"
    }
    output += "\r\u{1B}[J"
    let columns = terminalColumns(descriptor)
    let continuation = String(repeating: " ", count: prompt.count)
    let lines = editor.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    for (index, line) in lines.enumerated() {
      let shown = (index == 0 ? prompt : continuation) + line
      output += shown
      if !shown.isEmpty, shown.count % columns == 0 {
        // The terminal waits at the last column; this starts the row the cursor goes to at the end of the line.
        output += "\r\n"
      }
      if index < lines.count - 1 {
        output += "\r\n"
      }
    }
    let beforeCursor = String(editor.characters[..<editor.cursor])
    let cursorLines = beforeCursor.split(separator: "\n", omittingEmptySubsequences: false)
    let placed = layout(
      widths: lines.enumerated().map { ($0.offset == 0 ? prompt.count : continuation.count) + $0.element.count },
      cursorLine: max(0, cursorLines.count - 1),
      cursorWidth: (cursorLines.count <= 1 ? prompt.count : continuation.count) + (cursorLines.last?.count ?? 0),
      columns: columns)
    let up = placed.totalRows - 1 - placed.cursorRow
    if up > 0 {
      output += "\u{1B}[\(up)A"
    }
    output += "\r"
    if placed.cursorColumn > 0 {
      output += "\u{1B}[\(placed.cursorColumn)C"
    }
    writeAll(descriptor, output)
    state = RenderState(cursorRow: placed.cursorRow, totalRows: placed.totalRows)
  }

  /// Where the text goes on a terminal `columns` wide, its lines `widths` wide (the prompt included) wrapping: the row
  /// and column of the cursor, `cursorWidth` into line `cursorLine`, and the rows taken. A line exactly a multiple of
  /// `columns` wide takes one more row, where the cursor goes at its end.
  public static func layout(widths: [Int], cursorLine: Int, cursorWidth: Int, columns: Int) -> (
    cursorRow: Int, cursorColumn: Int, totalRows: Int
  ) {
    let columns = max(columns, 1)
    let rows = widths.map { $0 / columns + 1 }
    let cursorRow = rows.prefix(cursorLine).reduce(0, +) + cursorWidth / columns
    return (cursorRow, cursorWidth % columns, max(1, rows.reduce(0, +)))
  }

  /// Returns the width of the terminal of `descriptor`, 80 when unknown.
  private static func terminalColumns(_ descriptor: Int32) -> Int {
    var size = winsize()
    guard ioctl(descriptor, UInt(TIOCGWINSZ), &size) == 0, size.ws_col > 0 else {
      return 80
    }
    return Int(size.ws_col)
  }

  private static func readKey(from descriptor: Int32, pasting: inout Bool) -> Key? {
    guard let byte = readByte(descriptor) else {
      return .cancelIfEmpty
    }
    if pasting {
      if byte == 0x1B {
        return readEscape(from: descriptor, pasting: &pasting)
      }
      if byte == 0x0D || byte == 0x0A {
        return .newline
      }
      if byte < 0x20 {
        return nil
      }
      return readUTF8(first: byte, from: descriptor).map { .character($0) }
    }
    switch byte {
    case 0x0D: return .submit
    case 0x0A: return .newline
    case 0x03: return nil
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
      return readEscape(from: descriptor, pasting: &pasting)
    default:
      if byte < 0x20 {
        return nil
      }
      return readUTF8(first: byte, from: descriptor).map { .character($0) }
    }
  }

  /// Decodes a CSI/SS3 sequence payload (the bytes after `ESC [` or `ESC O`, ending at the final byte).
  public static func decodeCSI(_ text: String) -> Key? {
    switch text {
    case "13;2u", "13;3u", "27;2;13~": return .newline
    case "A": return .up
    case "B": return .down
    case "D": return .left
    case "C": return .right
    case "H", "1~", "7~", "1;9D": return .home
    case "F", "4~", "8~", "1;9C": return .end
    case "3~": return .deleteForward
    case "3;3~", "3;5~": return .killWordForward
    case "127;3u", "127;5u": return .killWordBackward
    case "127;9u": return .killToStart
    case "1;3D", "1;5D", "3D", "5D": return .wordLeft
    case "1;3C", "1;5C", "3C", "5C": return .wordRight
    default: return nil
    }
  }

  private static func readEscape(from descriptor: Int32, pasting: inout Bool) -> Key? {
    guard hasPendingInput(descriptor, timeoutMs: 50), let next = readByte(descriptor) else {
      return .cancelIfEmpty
    }
    switch next {
    case 0x0D, 0x0A: return .newline
    case UInt8(ascii: "b"), UInt8(ascii: "B"): return .wordLeft
    case UInt8(ascii: "f"), UInt8(ascii: "F"): return .wordRight
    case UInt8(ascii: "d"), UInt8(ascii: "D"): return .killWordForward
    case 0x7F, 0x08: return .killWordBackward
    case 0x1B:
      // Some terminals (e.g. macOS Terminal / iTerm2 / tmux) send `ESC ESC [ D` / `ESC ESC [ C` for Option+Arrow.
      guard hasPendingInput(descriptor, timeoutMs: 50), let intro = readByte(descriptor),
        intro == UInt8(ascii: "[") || intro == UInt8(ascii: "O")
      else {
        return nil
      }
      switch readCSI(from: descriptor, pasting: &pasting) {
      case .left: return .wordLeft
      case .right: return .wordRight
      case .deleteForward: return .killWordForward
      default: return nil
      }
    case UInt8(ascii: "["), UInt8(ascii: "O"):
      return readCSI(from: descriptor, pasting: &pasting)
    default:
      return nil
    }
  }

  private static func readCSI(from descriptor: Int32, pasting: inout Bool) -> Key? {
    var sequence: [UInt8] = []
    while hasPendingInput(descriptor, timeoutMs: 50), let byte = readByte(descriptor) {
      sequence.append(byte)
      if byte >= 0x40 && byte <= 0x7E {
        break
      }
      if sequence.count >= 12 {
        break
      }
    }
    let text = String(decoding: sequence, as: UTF8.self)
    if text == "200~" {
      pasting = true
      return nil
    }
    if text == "201~" {
      pasting = false
      return nil
    }
    return decodeCSI(text)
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

  /// Uses `select` rather than `poll`, since macOS's `poll` returns `POLLNVAL` on `/dev/tty`.
  private static func hasPendingInput(_ descriptor: Int32, timeoutMs: Int32) -> Bool {
    var set = fd_set()
    withUnsafeMutableBytes(of: &set) { bytes in
      bytes[Int(descriptor) / 8] |= UInt8(1) << UInt8(Int(descriptor) % 8)
    }
    var timeout = timeval(tv_sec: 0, tv_usec: .init(Int(timeoutMs) * 1000))
    return select(descriptor + 1, &set, nil, nil, &timeout) > 0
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
