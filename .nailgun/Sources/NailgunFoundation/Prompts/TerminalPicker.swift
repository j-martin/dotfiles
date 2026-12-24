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
    details: PickerDetails? = nil, tolerance: TypoTolerance = .standard, allowPipedInput: Bool = false
  ) throws -> PickOutcome {
    return try loop(
      title: title, tabs: [PickerTab(title: "", items: items, details: details)], multiple: multiple,
      preselected: preselected, keys: keys, tolerance: tolerance, allowPipedInput: allowPipedInput
    ).outcome
  }

  /// Returns the tab and the index in it of the item picked among `tabs`, the `selected` one shown first, switched with
  /// ←/→ and ⇥/⇧⇥, the query kept from one to the other, `query` typed first; throws `PromptCancelled` on esc or
  /// without a terminal. `newItem` names what the query would make, e.g. `the file notes/a.md`, nil when it makes
  /// nothing: shown next to the query, ⌃O picks the query as new (`TabPick.isNew`), and ⏎ too when nothing matches.
  public static func run(
    title: String, tabs: [PickerTab], selected: Int = 0, query initial: String = "",
    tolerance: TypoTolerance = .standard, allowPipedInput: Bool = false, newItem: ((String) -> String?)? = nil
  ) throws -> TabPick {
    let (tab, outcome, query) = try loop(
      title: title, tabs: tabs, selected: selected, multiple: false, preselected: [], keys: [], query: initial,
      tolerance: tolerance, allowPipedInput: allowPipedInput, newItem: newItem)
    switch outcome {
    case .picked(let picked):
      guard let first = picked.first else {
        throw PromptCancelled("Cancelled: \(title)")
      }
      return TabPick(tab: tab, item: first, query: query)
    case .key(Self.newItemKey, _, _):
      return TabPick(tab: tab, item: -1, query: query, isNew: true)
    case .key(let key, let highlighted, _):
      return TabPick(tab: tab, item: highlighted, key: key, query: query)
    }
  }

  /// The key outcome of picking the query as a new item, ⌃O.
  private static let newItemKey = "\u{0}new"

  /// The items from which a tab ranks its rows in the background as the query is typed (`PickerModel.deferred`).
  static let deferredItems = 5000

  private static func loop(
    title: String, tabs: [PickerTab], selected: Int = 0, multiple: Bool, preselected: Set<Int>, keys: [PromptKey],
    query: String = "", tolerance: TypoTolerance, allowPipedInput: Bool, newItem: ((String) -> String?)? = nil
  ) throws -> (tab: Int, outcome: PickOutcome, query: String) {
    guard TerminalPrompter.isInteractive(allowPipedInput: allowPipedInput) else {
      throw PromptCancelled("No terminal for: \(title)")
    }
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
    var models = tabs.enumerated().map { index, tab in
      var model = PickerModel(
        items: tab.items, searchTerms: tab.searchTerms, searchOnlyFrom: tab.searchOnlyFrom, multiple: multiple,
        preselected: index == 0 ? preselected : [], tolerance: tolerance)
      model.keys = Set((keys + tab.keys).compactMap(\.key.first))
      model.keysWithoutRow = Set((keys + tab.keys).filter { $0.withoutRow == true }.compactMap(\.key.first))
      if let last = tab.last {
        model.last = last
      }
      if !query.isEmpty {
        model.setQuery(query)
      }
      if let highlighted = tab.highlighted {
        model.highlight(highlighted)
      }
      model.deferred = tab.items.count >= deferredItems
      return model
    }
    let searches = Searches()
    let titles = tabs.count > 1 ? tabs.map(\.title) : []
    var tab = tabs.indices.contains(selected) ? selected : 0
    var top = 0
    var drawn: Int?
    while true {
      let details = tabs[tab].details
      let (rows, columns) = size(descriptor)
      let header = titles.isEmpty ? 4 : 5
      let previewHeight = details == nil ? 0 : max((rows - header) / 2, 3)
      models[tab].pageSize = max(rows - header - previewHeight, 1)
      let model = models[tab]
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
          model, title: title, top: top, columns: columns, keys: keys + tabs[tab].keys, detail: detail,
          previewHeight: previewHeight, tabs: titles, tab: tab, newItem: newItem?(model.query),
          creates: newItem != nil))
      if models[tab].stale {
        searches.start(tab: tab, model: models[tab])
      }
      while !readable(descriptor, wait: models[tab].stale ? 10 : 100) {
        if let details, details.version != drawn {
          break
        }
        if searches.hasResult {
          break
        }
      }
      if let found = searches.take() {
        models[found.tab].apply(found.rows, for: found.query)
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
        if let offset = tabOffset(key, tabs: tabs.count, multiple: multiple) {
          let query = models[tab].query
          tab = ((tab + offset) % tabs.count + tabs.count) % tabs.count
          models[tab].setQuery(query)
          top = 0
          continue
        }
        if key == .enter || key == .control("o") || key == .controlEnter {
          models[tab].refresh()
        }
        let typed = !models[tab].query.trimmingCharacters(in: .whitespaces).isEmpty
        let forced = newItem != nil && typed && (key == .controlEnter || key == .control("o"))
        if forced || (key == .enter && models[tab].rows.isEmpty && newItem?(models[tab].query) != nil) {
          return (tab, .key(newItemKey, highlighted: -1, marked: []), models[tab].query)
        }
        switch models[tab].handle(key) {
        case .none: continue
        case .done(let picked): return (tab, .picked(picked), models[tab].query)
        case .key(let letter, let highlighted, let marked):
          return (tab, .key(String(letter), highlighted: highlighted, marked: marked), models[tab].query)
        case .cancelled: throw PromptCancelled("Cancelled: \(title)")
        }
      }
    }
  }

  /// Returns how many tabs `key` moves by among `tabs`: ←/→, and ⇥/⇧⇥ unless they mark items (`multiple`); nil for
  /// any other key or a single tab.
  static func tabOffset(_ key: PickerKey, tabs: Int, multiple: Bool) -> Int? {
    guard tabs > 1 else {
      return nil
    }
    switch key {
    case .right: return 1
    case .left: return -1
    case .tab where !multiple: return 1
    case .shiftTab where !multiple: return -1
    default: return nil
    }
  }

  /// Returns the screen: the title, the `tabs` with `tab` shown (when several), the query, the count, the rows from
  /// `top` with their matches in bold yellow, the highlighted item's `detail` in the `previewHeight` lines under them,
  /// and the keys.
  static func render(
    _ model: PickerModel, title: String, top: Int, columns: Int, keys extra: [PromptKey] = [],
    detail: (Int) -> String = { _ in "" }, previewHeight: Int = 0, tabs: [String] = [], tab: Int = 0,
    newItem: String? = nil, creates: Bool = false
  ) -> String {
    var lines: [String] = []
    lines.append("\u{1B}[1m" + clip(title, columns) + "\u{1B}[0m")
    if !tabs.isEmpty {
      let bar = tabs.enumerated().map { index, name in
        index == tab ? "\u{1B}[7;1m \(name) \u{1B}[0m" : "\u{1B}[2m \(name) \u{1B}[0m"
      }
      lines.append(bar.joined(separator: " "))
    }
    let offer = newItem.map { "  \u{1B}[33m\(model.rows.isEmpty ? "⏎" : "⌃⏎") creates \($0)\u{1B}[0m" } ?? ""
    lines.append("\u{1B}[36m>\u{1B}[0m " + model.query + "\u{1B}[7m \u{1B}[0m" + offer)
    let markedCount = model.multiple ? "  (\(model.marked.count) marked)" : ""
    let searching = model.stale ? " …" : ""
    lines.append(
      "\u{1B}[2m  \(model.rows.count)/\(model.searchOnlyFrom ?? model.items.count)\(markedCount)\(searching)\u{1B}[0m")
    let header = lines.count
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
      lines += Array(repeating: "", count: max(header + model.pageSize - lines.count, 0))
      lines.append("\u{1B}[2m" + String(repeating: "─", count: max(columns, 1)) + "\u{1B}[0m")
      let text = model.highlighted.map(detail) ?? ""
      lines += text.components(separatedBy: "\n").prefix(previewHeight - 1).map { ANSI.clip($0, columns) }
    }
    let own = extra.map { "⌃\($0.key.uppercased()) \($0.title) · " }.joined()
    let switching = tabs.isEmpty ? "" : "←/→ or ⇥ tabs · "
    let creating = creates ? "⌃⏎ or ⌃O creates the query · " : ""
    let keys =
      own + switching + creating
      + (model.multiple ? "⇥ toggle · ⇧⇥ or ⌃A all or none · ⌃R invert · ⏎ done · esc cancel" : "⏎ pick · esc cancel")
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

/// The background ranking of a terminal picker's rows as its query is typed: one search at a time on its own queue,
/// a search for a query already replaced by another skipped, and the latest result kept for the loop to show.
private final class Searches: @unchecked Sendable {
  struct Found {
    var tab: Int
    var query: String
    var rows: [(index: Int, match: FuzzyMatch)]
  }

  private let queue = DispatchQueue(label: "nailgun.picker.search", qos: .userInteractive)
  private let lock = NSLock()
  /// The last search asked for, by tab and query, so the loop asks once per query.
  private var asked: (tab: Int, query: String)?
  private var found: Found?

  /// Whether a result waits to be shown.
  var hasResult: Bool {
    lock.lock()
    defer { lock.unlock() }
    return found != nil
  }

  /// Ranks the rows of `model`'s query in the background, unless already asked for.
  func start(tab: Int, model: PickerModel) {
    let query = model.query
    lock.lock()
    if let asked, asked.tab == tab, asked.query == query {
      lock.unlock()
      return
    }
    asked = (tab, query)
    lock.unlock()
    queue.async { [self] in
      guard isLatest(tab: tab, query: query) else {
        return
      }
      let rows = model.ranking(for: query)
      lock.lock()
      found = Found(tab: tab, query: query, rows: rows)
      lock.unlock()
    }
  }

  /// Returns the latest result and forgets it.
  func take() -> Found? {
    lock.lock()
    defer {
      found = nil
      lock.unlock()
    }
    return found
  }

  private func isLatest(tab: Int, query: String) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return asked.map { $0.tab == tab && $0.query == query } ?? false
  }
}
