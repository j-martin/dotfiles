import AppKit
import NailgunCore

/// Records the texts copied to the clipboard, polling its change count since macOS has no clipboard notification.
final class ClipboardMonitor {
  private(set) var history = ClipboardHistory(size: 0)
  private var config = SnippetsConfig.ClipboardConfig()
  private var timer: Timer?
  private var changeCount = NSPasteboard.general.changeCount
  private var pendingWrite: DispatchWorkItem?
  /// Copies are not recorded while true.
  var paused = false
  /// Change count of the pasteboard when a double ⌘C asked to merge the next copy, nil when none is pending.
  private var mergeAfterChange: Int?
  private var mergeDeadline = Date.distantPast
  /// Seconds the copy of a double ⌘C is waited for.
  private static let mergeWindow: TimeInterval = 1.5

  /// Applies `config`, reading the saved history when its file or size changed, dropping its expired entries and the
  /// ones of the exception apps, and polls the clipboard.
  func configure(_ config: SnippetsConfig.ClipboardConfig) {
    let previous = self.config
    self.config = config
    if history.size == 0 || previous.path != config.path || previous.size != config.size {
      history = ClipboardHistory.read(path: config.path, size: config.size, maxAge: config.maxAge)
    }
    history.maxAge = config.maxAge
    let pruned = history.prune(now: Date())
    if history.removeExceptions(config.exceptions) || pruned {
      scheduleWrite()
    }
    timer?.invalidate()
    timer = nil
    if config.size <= 0 {
      return
    }
    timer = Timer.scheduledTimer(withTimeInterval: max(0.1, config.interval), repeats: true) { [weak self] _ in
      self?.check()
    }
  }

  private func check() {
    if history.prune(now: Date()) {
      scheduleWrite()
    }
    let pasteboard = NSPasteboard.general
    if pasteboard.changeCount == changeCount {
      return
    }
    changeCount = pasteboard.changeCount
    if paused {
      return
    }
    let types = (pasteboard.types ?? []).map(\.rawValue)
    let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    let merging = mergeAfterChange.map { changeCount > $0 } == true && Date() < mergeDeadline
    if merging || Date() >= mergeDeadline {
      mergeAfterChange = nil
    }
    let entry: ClipboardEntry
    switch ClipboardHistory.decision(types: types, app: app, exceptions: config.exceptions) {
    case .skip:
      return
    case .redact:
      guard pasteboard.availableType(from: [.string]) != nil else {
        return
      }
      entry = .redacted(date: Date(), app: app)
    case .record:
      guard let text = pasteboard.string(forType: .string) else {
        return
      }
      entry = ClipboardEntry(text: text, date: Date(), app: app)
    }
    if merging && !entry.redacted {
      merge(entry)
      return
    }
    if history.record(entry) {
      scheduleWrite()
    }
  }

  /// Merges the next copy into the previous one, after a double ⌘C.
  func mergeNextCopy() {
    mergeAfterChange = NSPasteboard.general.changeCount
    mergeDeadline = Date().addingTimeInterval(Self.mergeWindow)
  }

  private func merge(_ entry: ClipboardEntry) {
    guard let merged = history.merge(entry) else {
      scheduleWrite()
      return
    }
    Pasteboard.write(merged, record: false)
    changeCount = NSPasteboard.general.changeCount
    NSSound(named: "Pop")?.play()
    scheduleWrite()
  }

  /// Removes `entry` from the history.
  func remove(_ entry: ClipboardEntry) {
    history.remove(entry)
    scheduleWrite()
  }

  /// Removes the entries copied in the last `seconds`, all of them when nil, and returns how many were removed.
  func clear(lastSeconds seconds: TimeInterval?) -> Int {
    let removed = history.removeCopied(since: seconds.map { Date().addingTimeInterval(-$0) } ?? .distantPast)
    scheduleWrite()
    return removed
  }

  /// Removes the entry with `text` from the history.
  func remove(text: String) {
    history.remove(text: text)
    scheduleWrite()
  }

  // Coalesces the writes of several copies in a row.
  private func scheduleWrite() {
    pendingWrite?.cancel()
    let history = self.history
    let path = config.path
    let work = DispatchWorkItem {
      do {
        try history.write(path: path)
      } catch {
        Output.log("Could not save the clipboard history to \(path): \(error)", level: "error")
      }
    }
    pendingWrite = work
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1, execute: work)
  }
}
