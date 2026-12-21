import AppKit
import CryptoKit
import NailgunCore

/// Records the texts copied to the clipboard, polling its change count since macOS has no clipboard notification.
package final class ClipboardMonitor {
  package private(set) var history = ClipboardHistory(size: 0)
  private var config = SnippetsConfig.ClipboardConfig()
  private var timer: Timer?
  private var changeCount = NSPasteboard.general.changeCount
  private var pendingWrite: DispatchWorkItem?
  /// Whether the saved history could not be read, so saving would lose it, and the files it refers to.
  private var unreadable = false
  /// Copies are not recorded while true.
  package var paused = false
  /// Called with each text copy recorded, unless nailgun made it, e.g. to look up what it refers to.
  package var onRecordText: ((ClipboardEntry) -> Void)?
  /// Runs a key action of a copy, its key pressed in any app while its alert shows (see `ClipKeyAction.alertActions`).
  package var onAlertAction: ((ClipKeyAction, ClipboardEntry) -> Void)?
  private var alertHotkeys: [UInt32] = []
  /// The copy whose alert shows, its alert and an id telling it from a later one, while it shows.
  private var shownAlert: (id: UUID, entry: ClipboardEntry, alert: Alert)?
  private var activationObserver: NSObjectProtocol?
  /// Change count of the pasteboard when a double ⌘C asked to merge the next copy, nil when none is pending.
  private var mergeAfterChange: Int?
  private var mergeDeadline = Date.distantPast
  /// Change count of the pasteboard when ⌘C was pressed to copy a selection, nil when none is pending.
  private var selectionAfterChange: Int?
  private var selectionDeadline = Date.distantPast
  /// Seconds the alert of a copy shows, unless a key is typed first.
  static let alertSeconds: TimeInterval = 6
  /// Seconds the copy of a double ⌘C is waited for.
  private static let mergeWindow: TimeInterval = 1.5
  /// Largest copied image recorded, in bytes.
  private static let maxImageBytes = 20 * 1024 * 1024
  /// Largest HTML recorded with a copied text, in bytes.
  private static let maxHTMLBytes = 2 * 1024 * 1024

  /// Directory of the copied images, next to the history file.
  private var imagesDirectory: String {
    return (Paths.expand(config.path) as NSString).deletingLastPathComponent + "/clipboard-images"
  }

  /// Directory of the HTML copied with texts, next to the history file.
  private var htmlDirectory: String {
    return (Paths.expand(config.path) as NSString).deletingLastPathComponent + "/clipboard-html"
  }

  package init() {}

  /// Applies `config`, reading the saved history when its file or size changed, dropping its expired entries and the
  /// ones of the exception apps, and polls the clipboard.
  package func configure(_ config: SnippetsConfig.ClipboardConfig) {
    let previous = self.config
    self.config = config
    if history.size == 0 || previous.path != config.path || previous.size != config.size {
      do {
        history = try ClipboardHistory.load(path: config.path, size: config.size, maxAge: config.maxAge)
        unreadable = false
      } catch {
        history = ClipboardHistory(size: config.size, maxAge: config.maxAge)
        unreadable = true
        Output.log("Could not read the clipboard history at \(config.path), not saving it: \(error)", level: "error")
        Alert.show("Nailgun: could not read the clipboard history, not saving it, see logs")
      }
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
    let selected =
      types.contains(AutoCopySelection.pasteboardType)
      || (selectionAfterChange.map { changeCount > $0 } == true && Date() < selectionDeadline)
    selectionAfterChange = nil
    var entry: ClipboardEntry
    switch ClipboardHistory.decision(types: types, app: app, exceptions: config.exceptions) {
    case .skip:
      return
    case .redact:
      guard pasteboard.availableType(from: [.string]) != nil else {
        return
      }
      entry = .redacted(date: Date(), app: app)
    case .record:
      let files =
        (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])
        ?? []
      if !files.isEmpty {
        entry = .files(files.map(\.path), date: Date(), app: app)
      } else if let text = pasteboard.string(forType: .string) {
        entry = ClipboardEntry(
          text: text, date: Date(), app: app, html: pasteboard.data(forType: .html).flatMap(saveHTML))
      } else if let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) {
        recordImage(data, app: app)
        return
      } else {
        return
      }
    }
    entry.selected = selected
    if merging && !entry.redacted {
      merge(entry)
      return
    }
    if history.record(entry) {
      scheduleWrite()
      alert(entry, changeCount: changeCount)
      if entry.isText && !entry.redacted && changeCount != Pasteboard.ownChangeCount {
        onRecordText?(entry)
      }
    }
  }

  /// Shows what was copied, unless nailgun copied it, as it says so itself, for `alertSeconds` or until a key is
  /// typed. While it shows, the keys of its `ClipKeyAction.alertActions` run them while an app of
  /// `ClipKeyAction.alertApps` is frontmost, e.g. Slack or Brave, and reach the app otherwise, e.g. Emacs, and once it
  /// is gone.
  private func alert(_ entry: ClipboardEntry, changeCount: Int) {
    guard changeCount != Pasteboard.ownChangeCount else {
      return
    }
    endAlertKeys()
    let message =
      ClipKeyAction.alertKeysWork(for: entry, inApp: frontmostApp)
      ? ClipKeyAction.alertMessage(for: entry, inApp: frontmostApp) : entry.alertText()
    let alert = Alert.show(message, seconds: Self.alertSeconds, untilTyping: true)
    let id = UUID()
    shownAlert = (id, entry, alert)
    updateAlertHotkeys()
    activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
    ) { [weak self] _ in
      self?.updateAlertHotkeys()
    }
    alert.onClose = { [weak self] in
      guard let self, self.shownAlert?.id == id else {
        return
      }
      self.endAlertKeys()
    }
  }

  private var frontmostApp: String? {
    return NSWorkspace.shared.frontmostApplication?.bundleIdentifier
  }

  /// Registers the keys of the shown alert's actions when they work in the frontmost app, else unregisters them.
  private func updateAlertHotkeys() {
    unregisterAlertHotkeys()
    guard let (_, entry, alert) = shownAlert, ClipKeyAction.alertKeysWork(for: entry, inApp: frontmostApp) else {
      return
    }
    alertHotkeys = ClipKeyAction.alertActions(for: entry, inApp: frontmostApp).compactMap { action in
      let chord = KeyChord(modifiers: action.shift ? [.cmd, .shift] : [.cmd], key: action.key)
      return HotkeyCenter.shared.register(chord) { [weak self, weak alert] in
        alert?.close()
        guard let self else {
          return
        }
        self.onAlertAction?(action, self.latest(entry))
      }
    }
  }

  /// Stops the keys of the shown alert, and following the frontmost app for them.
  private func endAlertKeys() {
    unregisterAlertHotkeys()
    shownAlert = nil
    if let activationObserver {
      NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
    }
    activationObserver = nil
  }

  /// Returns the history's entry of `entry`'s text, with what was looked up since it was copied, e.g. its pull request
  /// or Jira issue, else `entry`.
  private func latest(_ entry: ClipboardEntry) -> ClipboardEntry {
    return history.entries.first { $0.text == entry.text } ?? entry
  }

  private func unregisterAlertHotkeys() {
    HotkeyCenter.shared.unregister(alertHotkeys)
    alertHotkeys = []
  }

  /// Saves a copied image as a PNG named by its content in the background, then records it.
  private func recordImage(_ data: Data, app: String?) {
    guard data.count <= Self.maxImageBytes else {
      Output.log("Copied image of \(data.count) bytes not recorded, over \(Self.maxImageBytes)", level: "info")
      return
    }
    let directory = imagesDirectory
    let date = Date()
    let changeCount = self.changeCount
    DispatchQueue.global(qos: .utility).async { [weak self] in
      guard let bitmap = NSBitmapImageRep(data: data), let png = bitmap.representation(using: .png, properties: [:])
      else {
        return
      }
      let name = SHA256.hash(data: png).prefix(16).map { String(format: "%02x", $0) }.joined()
      let path = directory + "/" + name + ".png"
      do {
        try FileManager.default.createDirectory(
          atPath: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if !FileManager.default.fileExists(atPath: path) {
          try png.write(to: URL(fileURLWithPath: path), options: .atomic)
          try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        }
      } catch {
        Output.log("Could not save the copied image to \(path): \(error)", level: "error")
        return
      }
      let entry = ClipboardEntry.image(
        at: path, width: bitmap.pixelsWide, height: bitmap.pixelsHigh, date: date, app: app)
      DispatchQueue.main.async {
        guard let self, self.history.record(entry) else {
          return
        }
        self.scheduleWrite()
        self.alert(entry, changeCount: changeCount)
      }
    }
  }

  /// Returns the path of a file named by its content that will hold the HTML `data` copied with a text, written in the
  /// background, nil when over `maxHTMLBytes`.
  private func saveHTML(_ data: Data) -> String? {
    guard data.count <= Self.maxHTMLBytes else {
      Output.log("Copied HTML of \(data.count) bytes not recorded, over \(Self.maxHTMLBytes)", level: "info")
      return nil
    }
    let directory = htmlDirectory
    let name = SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
    let path = directory + "/" + name + ".html"
    DispatchQueue.global(qos: .utility).async {
      do {
        try FileManager.default.createDirectory(
          atPath: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if !FileManager.default.fileExists(atPath: path) {
          try data.write(to: URL(fileURLWithPath: path), options: .atomic)
          try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        }
      } catch {
        Output.log("Could not save the copied HTML to \(path): \(error)", level: "error")
      }
    }
    return path
  }

  /// Flags the next copy as a selection, after ⌘C copied one.
  package func flagNextCopyAsSelection() {
    selectionAfterChange = NSPasteboard.general.changeCount
    selectionDeadline = Date().addingTimeInterval(Self.mergeWindow)
  }

  /// Merges the next copy into the previous one, after a double ⌘C.
  package func mergeNextCopy() {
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
  package func remove(_ entry: ClipboardEntry) {
    history.remove(entry)
    scheduleWrite()
  }

  /// Removes the entries copied in the last `seconds`, all of them when nil, and returns how many were removed.
  package func clear(lastSeconds seconds: TimeInterval?) -> Int {
    let removed = history.removeCopied(since: seconds.map { Date().addingTimeInterval(-$0) } ?? .distantPast)
    scheduleWrite()
    return removed
  }

  /// Adds the text `entry`, not copied, e.g. a page visited, below the latest entry so the clipboard and what ⌘V
  /// pastes are left alone, then looks up what it refers to. Nothing while paused or when `entry.app` is an exception.
  package func recordBelowLatest(_ entry: ClipboardEntry) {
    if paused || ClipboardHistory.decision(types: [], app: entry.app, exceptions: config.exceptions) != .record {
      return
    }
    if history.recordBelowLatest(entry) {
      scheduleWrite()
      onRecordText?(entry)
    }
  }

  /// Adds the `links` a sync found missing from the history below its latest entry, the first one right below it, like
  /// `recordBelowLatest`, leaving those already in it where they are.
  package func recordBelowLatestIfMissing(_ links: [ScheduleOutput.Link], app: String? = nil) {
    for link in links.reversed() where !history.contains(text: link.url) {
      recordBelowLatest(
        ClipboardEntry(text: link.url, date: Date(), app: app, source: ClipSource(title: link.title, url: link.url)))
    }
  }

  /// Changes the latest entry with `text`, e.g. adding what it refers to once looked up.
  package func annotate(text: String, _ change: (inout ClipboardEntry) -> Void) {
    if history.annotate(text: text, change) {
      scheduleWrite()
    }
  }

  /// Removes the entry with `text` from the history.
  package func remove(text: String) {
    history.remove(text: text)
    scheduleWrite()
  }

  // Coalesces the writes of several copies in a row.
  private func scheduleWrite() {
    pendingWrite?.cancel()
    if unreadable {
      return
    }
    let history = self.history
    let path = config.path
    let directories = [imagesDirectory, htmlDirectory]
    let work = DispatchWorkItem {
      do {
        try history.write(path: path)
      } catch {
        Output.log("Could not save the clipboard history to \(path): \(error)", level: "error")
      }
      let saved = directories.flatMap { directory in
        ((try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []).map { directory + "/" + $0 }
      }
      for unused in history.unreferencedFiles(in: saved) {
        try? FileManager.default.removeItem(atPath: unused)
      }
    }
    pendingWrite = work
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1, execute: work)
  }
}
