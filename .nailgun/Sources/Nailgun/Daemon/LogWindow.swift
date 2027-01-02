import AppKit
import NailgunCore
import NailgunFoundation
import NailgunKit

/// Shows the logs of nailgun, SQLite (`LogDatabase`) or JSON Lines, following them while open, filtered by level,
/// logger and words.
final class LogWindow: NSObject, NSWindowDelegate, NSSearchFieldDelegate {
  static let shared = LogWindow()

  /// Bytes read from the end of a JSON Lines file when the window opens.
  private static let initialBytes: UInt64 = 2_000_000
  /// Entries kept in memory.
  private static let maxEntries = 20_000

  private var files: [LogSource] = []
  private var entries: [LogEntry] = []
  private var loggers: Set<String> = []
  private var filter = LogFilter(level: .info)
  private var watcher: FileWatcher?

  private lazy var window: NSWindow = makeWindow()
  private let textView = NSTextView()
  private let levelPopUp = NSPopUpButton()
  private let loggerPopUp = NSPopUpButton()
  private let searchField = NSSearchField()
  private static let levels: [(String, LogLevel)] = [
    ("Errors", .error), ("Warnings", .warning), ("Info", .info), ("Debug", .debug), ("Verbose", .verbose),
  ]

  /// Opens the window on the logs at `paths`, merged by time, showing the entries matching `filter`.
  func show(paths: [String], filter: LogFilter? = nil) {
    _ = window
    if let filter {
      self.filter = filter
    }
    if paths != files.map(\.path) || watcher == nil {
      files = paths.map(Self.source)
      load()
      let directories = Set(paths.map { ($0 as NSString).deletingLastPathComponent })
      watcher = FileWatcher(paths: Array(directories)) { [weak self] changed in
        guard let self else {
          return
        }
        let names = Set(changed.map { ($0 as NSString).lastPathComponent })
        let added = self.files.filter { file in
          names.contains { $0.hasPrefix((file.path as NSString).lastPathComponent) }
        }
        .flatMap { self.add($0.readNewLines()) }
        self.append(added.filter(self.filter.matches))
      }
    }
    syncControls()
    render()
    window.makeKeyAndOrderFront(nil)
    NSApp.activate()
    // The text is laid out once the window is shown.
    DispatchQueue.main.async { [textView] in
      textView.scrollToEndOfDocument(nil)
    }
  }

  func windowWillClose(_ notification: Notification) {
    watcher?.stop()
    watcher = nil
    entries = []
    textView.string = ""
  }

  // MARK: Reading

  private func load() {
    entries = []
    loggers = []
    let lines = files.flatMap { $0.readTail(bytes: Self.initialBytes, entries: Self.maxEntries) }
    let parsed = lines.compactMap(LogEntry.parse).enumerated()
      .sorted { ($0.element.timestamp, $0.offset) < ($1.element.timestamp, $1.offset) }.map(\.element)
    entries = Array(parsed.suffix(Self.maxEntries))
    loggers = Set(entries.map(\.logger))
  }

  private func add(_ lines: [String]) -> [LogEntry] {
    let parsed = lines.compactMap(LogEntry.parse)
    entries.append(contentsOf: parsed)
    if entries.count > Self.maxEntries {
      entries.removeFirst(entries.count - Self.maxEntries)
    }
    let previous = loggers.count
    loggers.formUnion(parsed.map(\.logger))
    if loggers.count != previous {
      syncControls()
    }
    return parsed
  }

  // MARK: Rendering

  private func render() {
    textView.textStorage?.setAttributedString(text(of: entries.filter(filter.matches)))
    textView.scrollToEndOfDocument(nil)
  }

  private func append(_ shown: [LogEntry]) {
    guard !shown.isEmpty, let storage = textView.textStorage else {
      return
    }
    let visible = textView.enclosingScrollView?.documentVisibleRect ?? .zero
    let atBottom = visible.maxY >= textView.bounds.maxY - 20
    storage.append(text(of: shown))
    if atBottom {
      textView.scrollToEndOfDocument(nil)
    }
  }

  private func text(of shown: [LogEntry]) -> NSAttributedString {
    let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    let result = NSMutableAttributedString()
    for entry in shown {
      result.append(
        NSAttributedString(
          string: entry.formatted + "\n", attributes: [.font: font, .foregroundColor: color(of: entry.level)]))
    }
    return result
  }

  private func color(of level: LogLevel) -> NSColor {
    switch level {
    case .error: return .systemRed
    case .warning: return .systemOrange
    case .info: return .labelColor
    case .debug, .verbose: return .secondaryLabelColor
    }
  }

  // MARK: Controls

  private func syncControls() {
    levelPopUp.selectItem(at: Self.levels.firstIndex { $0.1 == filter.level } ?? 2)
    loggerPopUp.removeAllItems()
    loggerPopUp.addItem(withTitle: "All loggers")
    loggerPopUp.addItems(withTitles: loggers.sorted())
    if let logger = filter.logger {
      if loggerPopUp.item(withTitle: logger) == nil {
        loggerPopUp.addItem(withTitle: logger)
      }
      loggerPopUp.selectItem(withTitle: logger)
    }
    searchField.stringValue = filter.query
  }

  @objc private func changeLevel() {
    filter.level = Self.levels[max(0, levelPopUp.indexOfSelectedItem)].1
    render()
  }

  @objc private func changeLogger() {
    filter.logger = loggerPopUp.indexOfSelectedItem > 0 ? loggerPopUp.titleOfSelectedItem : nil
    render()
  }

  func controlTextDidChange(_ notification: Notification) {
    filter.query = searchField.stringValue
    render()
  }

  @objc private func revealFile() {
    NSWorkspace.shared.activateFileViewerSelecting(files.map { URL(fileURLWithPath: $0.path) })
  }

  private func makeWindow() -> NSWindow {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 900, height: 520),
      styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
    window.title = "nailgun logs"
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.setFrameAutosaveName("nailgun logs")
    if window.frame.origin == .zero {
      window.center()
    }

    levelPopUp.addItems(withTitles: Self.levels.map(\.0))
    levelPopUp.target = self
    levelPopUp.action = #selector(changeLevel)
    loggerPopUp.target = self
    loggerPopUp.action = #selector(changeLogger)
    searchField.placeholderString = "Filter"
    searchField.delegate = self
    let reveal = NSButton(title: "Show in Finder", target: self, action: #selector(revealFile))
    let bar = NSStackView(views: [levelPopUp, loggerPopUp, searchField, reveal])
    bar.orientation = .horizontal
    bar.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
    searchField.setContentHuggingPriority(.defaultLow, for: .horizontal)

    let scroll = NSScrollView()
    scroll.hasVerticalScroller = true
    scroll.hasHorizontalScroller = true
    textView.isEditable = false
    textView.isRichText = true
    textView.autoresizingMask = [.width]
    textView.textContainer?.widthTracksTextView = false
    textView.textContainer?.containerSize = NSSize(
      width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
    textView.isHorizontallyResizable = true
    textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
    scroll.documentView = textView

    let content = NSStackView(views: [bar, scroll])
    content.orientation = .vertical
    content.spacing = 0
    content.alignment = .leading
    bar.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
    scroll.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
    window.contentView = content
    return window
  }
}

/// A log read from its end, then as it grows, as JSON lines.
private protocol LogSource {
  var path: String { get }
  /// Returns the last lines: of the last `bytes` of a file, or the last `entries` of a database.
  func readTail(bytes: UInt64, entries: Int) -> [String]
  /// Returns the lines added since the last read.
  func readNewLines() -> [String]
}

extension LogWindow {
  /// Returns the reader of the log at `path`: a `.sqlite` database, else a JSON Lines file.
  fileprivate static func source(_ path: String) -> LogSource {
    return path.hasSuffix(".sqlite") ? LogDatabaseSource(path: path) : LogFile(path: path)
  }
}

/// A `LogDatabase` read from its last entries, then by the rows written after the last one read. Its WAL file
/// changing (`logs.sqlite-wal`) is what the window's watcher sees.
private final class LogDatabaseSource: LogSource {
  let path: String
  private var database: LogDatabase?
  private var lastID: Int64 = 0

  init(path: String) {
    self.path = path
  }

  func readTail(bytes: UInt64, entries: Int) -> [String] {
    guard let rows = try? open()?.tail(entries) else {
      return []
    }
    lastID = rows.last?.id ?? lastID
    return rows.map(\.line)
  }

  func readNewLines() -> [String] {
    guard let rows = try? open()?.rows(after: lastID) else {
      return []
    }
    lastID = rows.last?.id ?? lastID
    return rows.map(\.line)
  }

  private func open() throws -> LogDatabase? {
    if database == nil, FileManager.default.fileExists(atPath: path) {
      database = try LogDatabase(path: path)
    }
    return database
  }
}

/// A log file read from its end, then as it grows.
private final class LogFile: LogSource {
  let path: String
  private var offset: UInt64 = 0
  private var splitter = LineSplitter()

  init(path: String) {
    self.path = path
  }

  /// Returns the complete lines of the last `bytes` of the file.
  func readTail(bytes: UInt64, entries: Int) -> [String] {
    let size = fileSize()
    offset = size > bytes ? size - bytes : 0
    splitter = LineSplitter()
    var lines = read()
    if offset > 0 && size > bytes && !lines.isEmpty {
      // The first line read starts in the middle of an entry.
      lines.removeFirst()
    }
    return lines
  }

  /// Returns the lines appended since the last read, from the start when the file was truncated or replaced.
  func readNewLines() -> [String] {
    if fileSize() < offset {
      offset = 0
      splitter = LineSplitter()
    }
    return read()
  }

  private func fileSize() -> UInt64 {
    let attributes = try? FileManager.default.attributesOfItem(atPath: path)
    return (attributes?[.size] as? NSNumber)?.uint64Value ?? 0
  }

  private func read() -> [String] {
    guard let handle = FileHandle(forReadingAtPath: path) else {
      return []
    }
    defer { try? handle.close() }
    do {
      try handle.seek(toOffset: offset)
      let data = try handle.readToEnd() ?? Data()
      offset += UInt64(data.count)
      return splitter.append(data)
    } catch {
      return []
    }
  }
}
