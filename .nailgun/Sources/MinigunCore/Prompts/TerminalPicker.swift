import Foundation

#if canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

/// The terminal picker: a `PickerModel` drawn on `/dev/tty` in the alternate screen, keys read in raw mode.
public enum TerminalPicker {
  /// Returns the indices of the picked `items`, or ⌃ and one of `keys` pressed; throws `PromptCancelled` on esc or
  /// without a terminal. `details` show the highlighted item's under the list, as fzf's preview does, redrawn as they
  /// arrive.
  public static func run(
    title: String, items: [String], multiple: Bool, preselected: Set<Int>, keys: [PromptKey] = [],
    details: PickerDetails? = nil, tolerance: TypoTolerance = .standard
  ) throws -> PickOutcome {
    let descriptor = open("/dev/tty", O_RDWR)
    guard descriptor >= 0 else {
      throw PromptCancelled("No terminal for: \(title)")
    }
    defer { close(descriptor) }
    var original = termios()
    guard tcgetattr(descriptor, &original) == 0 else {
      throw PromptCancelled("No terminal for: \(title)")
    }
    var raw = original
    raw.c_lflag &= ~tcflag_t(ECHO | ICANON | ISIG | IEXTEN)
    raw.c_iflag &= ~tcflag_t(IXON | ICRNL)
    tcsetattr(descriptor, TCSAFLUSH, &raw)
    write(descriptor, "\u{1B}[?1049h\u{1B}[?25l")
    defer {
      write(descriptor, "\u{1B}[?25h\u{1B}[?1049l")
      tcsetattr(descriptor, TCSAFLUSH, &original)
    }
    var model = PickerModel(items: items, multiple: multiple, preselected: preselected, tolerance: tolerance)
    model.keys = Set(keys.compactMap(\.key.first))
    var top = 0
    var drawn: Int?
    while true {
      let (rows, columns) = size(descriptor)
      let previewHeight = details == nil ? 0 : max((rows - 4) / 2, 3)
      model.pageSize = max(rows - 4 - previewHeight, 1)
      if model.cursor < top {
        top = model.cursor
      } else if model.cursor >= top + model.pageSize {
        top = model.cursor - model.pageSize + 1
      }
      let detail = { (index: Int) in details?.text(index) ?? "" }
      drawn = details?.version
      write(
        descriptor,
        render(
          model, title: title, top: top, columns: columns, keys: keys, detail: detail, previewHeight: previewHeight))
      while !readable(descriptor) {
        if let details, details.version != drawn {
          break
        }
      }
      guard readable(descriptor, wait: 0) else {
        continue
      }
      var buffer = [UInt8](repeating: 0, count: 64)
      let count = read(descriptor, &buffer, buffer.count)
      guard count > 0 else {
        throw PromptCancelled("Cancelled: \(title)")
      }
      for key in PickerModel.keys(Array(buffer[0..<count])) {
        switch model.handle(key) {
        case .none: continue
        case .done(let picked): return .picked(picked)
        case .key(let letter, let highlighted, let marked):
          return .key(String(letter), highlighted: highlighted, marked: marked)
        case .cancelled: throw PromptCancelled("Cancelled: \(title)")
        }
      }
    }
  }

  /// Returns the screen: the title, the query, the count, the rows from `top` with their matches in bold yellow, the
  /// highlighted item's `detail` in the `previewHeight` lines under them, and the keys.
  static func render(
    _ model: PickerModel, title: String, top: Int, columns: Int, keys extra: [PromptKey] = [],
    detail: (Int) -> String = { _ in "" }, previewHeight: Int = 0
  ) -> String {
    var lines: [String] = []
    lines.append("\u{1B}[1m" + clip(title, columns) + "\u{1B}[0m")
    lines.append("\u{1B}[36m>\u{1B}[0m " + model.query + "\u{1B}[7m \u{1B}[0m")
    let markedCount = model.multiple ? "  (\(model.marked.count) marked)" : ""
    lines.append("\u{1B}[2m  \(model.rows.count)/\(model.items.count)\(markedCount)\u{1B}[0m")
    let end = min(top + model.pageSize, model.rows.count)
    for row in top..<max(end, top) {
      let (index, match) = model.rows[row]
      let current = row == model.cursor
      let pointer = current ? "\u{1B}[31m▌\u{1B}[0m" : " "
      let mark = model.multiple ? (model.marked.contains(index) ? "\u{1B}[32m● \u{1B}[0m" : "○ ") : ""
      let text = highlight(model.items[index], positions: Set(match.positions), width: columns - 4, current: current)
      lines.append(pointer + mark + text)
    }
    if previewHeight > 0 {
      lines += Array(repeating: "", count: 3 + model.pageSize - lines.count)
      lines.append("\u{1B}[2m" + String(repeating: "─", count: max(columns, 1)) + "\u{1B}[0m")
      let text = model.highlighted.map(detail) ?? ""
      lines += text.components(separatedBy: "\n").prefix(previewHeight - 1).map { clip($0, columns) }
    }
    let own = extra.map { "⌃\($0.key.uppercased()) \($0.title) · " }.joined()
    let keys =
      own + (model.multiple ? "⇥ toggle · ⇧⇥ or ⌃A all or none · ⏎ done · esc cancel" : "⏎ pick · esc cancel")
    var screen = "\u{1B}[H\u{1B}[2J" + lines.joined(separator: "\r\n")
    screen += "\u{1B}[999;1H\u{1B}[2m" + clip(keys, columns) + "\u{1B}[0m"
    return screen
  }

  private static func highlight(_ text: String, positions: Set<Int>, width: Int, current: Bool) -> String {
    var result = current ? "\u{1B}[1m" : ""
    for (offset, scalar) in text.unicodeScalars.prefix(max(width, 1)).enumerated() {
      let character = String(scalar)
      if positions.contains(offset) {
        result += "\u{1B}[33m" + character + "\u{1B}[39m"
      } else {
        result += character
      }
    }
    return result + "\u{1B}[0m"
  }

  private static func clip(_ text: String, _ columns: Int) -> String {
    return String(text.prefix(max(columns, 1)))
  }

  /// Whether a key waits on `descriptor`, after up to `wait` milliseconds. `select`, since macOS's `poll` does not
  /// support terminals; its descriptor set is set byte by byte, the same on macOS and Linux (little endian).
  private static func readable(_ descriptor: Int32, wait: Int = 100) -> Bool {
    var set = fd_set()
    withUnsafeMutableBytes(of: &set) { bytes in
      bytes[Int(descriptor) / 8] |= UInt8(1) << UInt8(Int(descriptor) % 8)
    }
    var timeout = timeval(tv_sec: 0, tv_usec: .init(wait * 1000))
    return select(descriptor + 1, &set, nil, nil, &timeout) > 0
  }

  private static func size(_ descriptor: Int32) -> (rows: Int, columns: Int) {
    var window = winsize()
    if ioctl(descriptor, UInt(TIOCGWINSZ), &window) == 0, window.ws_row > 0 {
      return (Int(window.ws_row), Int(window.ws_col))
    }
    return (24, 80)
  }

  private static func write(_ descriptor: Int32, _ text: String) {
    let bytes = Array(text.utf8)
    _ = bytes.withUnsafeBufferPointer { pointer in
      #if canImport(Glibc)
        Glibc.write(descriptor, pointer.baseAddress, pointer.count)
      #else
        Darwin.write(descriptor, pointer.baseAddress, pointer.count)
      #endif
    }
  }
}
