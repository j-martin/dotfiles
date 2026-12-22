import Foundation
import NailgunFoundation

/// Settings of the ⌘Tab window switcher, under `windowSwitcher` in `nailgun.yaml`; each is on when missing.
public struct WindowSwitcherSettings: Decodable, Equatable, Sendable {
  /// Whether ⌘Tab opens nailgun's switcher instead of the macOS one.
  public var enabled = true

  public init() {}

  enum CodingKeys: String, CodingKey {
    case enabled
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
  }
}

/// The apps in the order of their last activation, most recent first, like the macOS switcher.
public struct AppRecency: Equatable, Sendable {
  private var order: [Int32] = []

  public init(_ order: [Int32] = []) {
    self.order = order
  }

  /// Moves `pid` to the front.
  public mutating func activated(_ pid: Int32) {
    order.removeAll { $0 == pid }
    order.insert(pid, at: 0)
  }

  /// Forgets `pid`, e.g. once its app quit.
  public mutating func terminated(_ pid: Int32) {
    order.removeAll { $0 == pid }
  }

  /// Returns `pids` most recently activated first, the ones never activated after them in their order.
  public func sorted(_ pids: [Int32]) -> [Int32] {
    let known = order.filter { pids.contains($0) }
    return known + pids.filter { !known.contains($0) }
  }
}

/// Whether the app and window activations count for the switcher's order: not while it is open, its preview focusing
/// the app being picked, nor shortly after, when the late notifications of those activations arrive.
public struct SwitcherPause: Equatable, Sendable {
  private var until: Date?

  public init() {}

  /// Leaves out the activations until `resume`.
  public mutating func pause() {
    until = .distantFuture
  }

  /// Counts the activations again once `quiet` seconds after `now` passed.
  public mutating func resume(at now: Date = Date(), quiet: TimeInterval = 1) {
    until = now.addingTimeInterval(quiet)
  }

  /// Whether the activations at `now` are left out.
  public func isPaused(at now: Date = Date()) -> Bool {
    guard let until else {
      return false
    }
    return now < until
  }
}

/// Hands out increasing tickets and tells whether one is still the latest, from any thread: work queued for a ticket
/// is dropped once a later one is taken, e.g. the previews of the switcher's selection when it moves faster than they
/// run.
public final class LatestOnly: @unchecked Sendable {
  private let lock = NSLock()
  private var latest = 0

  public init() {}

  /// Takes a new ticket, making the earlier ones stale.
  public func next() -> Int {
    lock.lock()
    defer { lock.unlock() }
    latest += 1
    return latest
  }

  /// Whether no ticket was taken after `ticket`.
  public func isLatest(_ ticket: Int) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return ticket == latest
  }
}

/// When each window was last focused, by window ID.
public struct WindowRecency: Equatable, Sendable {
  private var dates: [UInt32: Date] = [:]

  public init() {}

  /// Records that the window `id` got the focus at `now`.
  public mutating func focused(_ id: UInt32, at now: Date = Date()) {
    dates[id] = now
  }

  /// When the window `id` was last focused, nil when not since nailgun started.
  public func lastFocused(_ id: UInt32) -> Date? {
    return dates[id]
  }

  /// Forgets the windows not in `ids`, e.g. closed ones.
  public mutating func keep(_ ids: Set<UInt32>) {
    dates = dates.filter { ids.contains($0.key) }
  }
}

/// A window in the switcher's stack, with when it was last focused.
public struct SwitcherWindow: Equatable, Sendable {
  public var id: UInt32
  public var title: String
  public var isMinimized: Bool
  public var lastFocused: Date?

  public init(id: UInt32, title: String, isMinimized: Bool = false, lastFocused: Date? = nil) {
    self.id = id
    self.title = title
    self.isMinimized = isMinimized
    self.lastFocused = lastFocused
  }

  /// What the switcher shows under its title: when it was last switched to, and whether it is minimized.
  public func detail(now: Date = Date()) -> String {
    let switched = lastFocused.map { "switched to " + RelativeTime.ago($0, now: now) } ?? "not switched to yet"
    return isMinimized ? switched + " · minimized" : switched
  }

  /// `windows` (the app's, front to back) ordered by when each was last switched to, latest first, those never
  /// switched to after them, front to back. Previews raise windows without switching to them, so they never reorder
  /// it.
  public static func ordered(_ windows: [SwitcherWindow]) -> [SwitcherWindow] {
    return windows.enumerated().sorted { left, right in
      switch (left.element.lastFocused, right.element.lastFocused) {
      case (let leftDate?, let rightDate?) where leftDate != rightDate: return leftDate > rightDate
      case (.some, nil): return true
      case (nil, .some): return false
      default: return left.offset < right.offset
      }
    }.map(\.element)
  }
}

/// An app in the switcher's row, its windows latest switched to first (see `SwitcherWindow.ordered`).
public struct SwitcherApp: Equatable, Sendable {
  public var pid: Int32
  public var name: String
  public var windows: [SwitcherWindow]

  public init(pid: Int32, name: String, windows: [SwitcherWindow] = []) {
    self.pid = pid
    self.name = name
    self.windows = windows
  }
}

/// Where the switcher goes once ⌘ is released.
public enum SwitcherTarget: Equatable, Sendable {
  /// The app, to its front window.
  case app(pid: Int32)
  case window(pid: Int32, id: UInt32)
}

/// The state of the ⌘Tab switcher: the app row, the column of the selected app's windows, and the typed query, which
/// keeps the apps whose name or a window title matches, an app matched by its name keeping all its windows.
public struct WindowSwitcherState: Equatable, Sendable {
  public private(set) var apps: [SwitcherApp]
  public private(set) var query = ""
  /// The selected app, in `visibleApps`.
  public private(set) var appIndex = 0
  /// The selected window, in the selected app's visible windows; nil until ↓ is pressed, going to the app.
  public private(set) var windowIndex: Int?

  /// Opens on the previous app like macOS, or on the last one with `reverse` (⌘⇧Tab).
  public init(apps: [SwitcherApp], reverse: Bool = false) {
    self.apps = apps
    if apps.count > 1 {
      appIndex = reverse ? apps.count - 1 : 1
    }
  }

  /// The apps matching the query, best match first: the apps matching by name, all their windows kept, then the ones
  /// matching by window titles only, with those windows, best first; ties keep the most recently used first.
  public var visibleApps: [SwitcherApp] {
    guard !query.isEmpty else {
      return apps
    }
    let parsed = FuzzyQuery(query)
    var byName: [(app: SwitcherApp, match: FuzzyMatch, index: Int)] = []
    var byWindows: [(app: SwitcherApp, match: FuzzyMatch, index: Int)] = []
    for (index, app) in apps.enumerated() {
      if let match = parsed.match(app.name) {
        byName.append((app, match, index))
        continue
      }
      let windows = app.windows.enumerated().compactMap { offset, window in
        parsed.match(window.title).map { (window: window, match: $0, offset: offset) }
      }.sorted { Self.ranks($0.match, $0.offset, before: $1.match, $1.offset) }
      if let best = windows.first {
        byWindows.append(
          (SwitcherApp(pid: app.pid, name: app.name, windows: windows.map(\.window)), best.match, index))
      }
    }
    let sort = { (entries: [(app: SwitcherApp, match: FuzzyMatch, index: Int)]) in
      entries.sorted { Self.ranks($0.match, $0.index, before: $1.match, $1.index) }.map(\.app)
    }
    return sort(byName) + sort(byWindows)
  }

  private static func ranks(_ left: FuzzyMatch, _ leftIndex: Int, before right: FuzzyMatch, _ rightIndex: Int) -> Bool {
    if left.ranks(before: right) {
      return true
    }
    if right.ranks(before: left) {
      return false
    }
    return leftIndex < rightIndex
  }

  /// The selected app, nil when nothing matches the query.
  public var selectedApp: SwitcherApp? {
    let visible = visibleApps
    return visible.indices.contains(appIndex) ? visible[appIndex] : nil
  }

  /// Where releasing ⌘ goes: the selected window, else the first matching window when the app matched by its windows
  /// only, else the app.
  public var target: SwitcherTarget? {
    guard let app = selectedApp else {
      return nil
    }
    if let windowIndex, app.windows.indices.contains(windowIndex) {
      return .window(pid: app.pid, id: app.windows[windowIndex].id)
    }
    let matchedByWindows = !query.isEmpty && FuzzyQuery(query).match(app.name) == nil
    if matchedByWindows, let first = app.windows.first {
      return .window(pid: app.pid, id: first.id)
    }
    return .app(pid: app.pid)
  }

  /// Selects the next app (⌘Tab, →), wrapping around.
  public mutating func nextApp() {
    moveApp(by: 1)
  }

  /// Selects the previous app (⌘⇧Tab, ←), wrapping around.
  public mutating func previousApp() {
    moveApp(by: -1)
  }

  /// Selects the app at `index` of `visibleApps` (⌘1 for the first), ignored when out of range.
  public mutating func selectApp(at index: Int) {
    guard visibleApps.indices.contains(index) else {
      return
    }
    appIndex = index
    windowIndex = nil
  }

  /// Selects the window at `index` of the selected app's visible windows, e.g. a clicked one, ignored when out of range.
  public mutating func selectWindow(at index: Int) {
    guard selectedApp?.windows.indices.contains(index) == true else {
      return
    }
    windowIndex = index
  }

  /// Selects the next window of the column (↓), from the app to its front window first.
  public mutating func nextWindow() {
    let count = selectedApp?.windows.count ?? 0
    guard count > 0 else {
      return
    }
    windowIndex = min((windowIndex ?? -1) + 1, count - 1)
  }

  /// Selects the previous window of the column (↑), back to the app from the front window.
  public mutating func previousWindow() {
    guard let index = windowIndex else {
      return
    }
    windowIndex = index == 0 ? nil : index - 1
  }

  /// Adds `text` to the query, selecting the first match.
  public mutating func type(_ text: String) {
    setQuery(query + text)
  }

  /// Removes the last character of the query.
  public mutating func deleteBackward() {
    guard !query.isEmpty else {
      return
    }
    setQuery(String(query.dropLast()))
  }

  /// Replaces the windows of the app with `pid`, e.g. once read in the background, keeping the selection on it.
  public mutating func setWindows(_ windows: [SwitcherWindow], of pid: Int32) {
    let selected = selectedApp?.pid
    guard let index = apps.firstIndex(where: { $0.pid == pid }) else {
      return
    }
    apps[index].windows = SwitcherWindow.ordered(windows)
    if let selected, let newIndex = visibleApps.firstIndex(where: { $0.pid == selected }) {
      appIndex = newIndex
    }
    if let windowIndex, windowIndex >= (selectedApp?.windows.count ?? 0) {
      self.windowIndex = nil
    }
  }

  /// Removes the app with `pid`, e.g. quit with ⌘Q, the selection going to the app after it, else the one before.
  public mutating func remove(pid: Int32) {
    apps.removeAll { $0.pid == pid }
    appIndex = max(0, min(appIndex, visibleApps.count - 1))
    windowIndex = nil
  }

  private mutating func setQuery(_ newQuery: String) {
    query = newQuery
    appIndex = 0
    windowIndex = nil
  }

  private mutating func moveApp(by offset: Int) {
    let count = visibleApps.count
    guard count > 0 else {
      return
    }
    appIndex = ((appIndex + offset) % count + count) % count
    windowIndex = nil
  }
}

/// The window column of the switcher, like the XrossMediaBar's: the selected window and the ones after it hang below
/// the app row, the selected one first, and the ones before it rise above the row, the closest first.
/// Which apps of the switcher's row show when they do not all fit.
public enum SwitcherRow {
  /// The index of the first app shown, `fitting` at a time out of `count`: the `previous` one as long as the
  /// `selected` app shows, else scrolled just enough to show it, so the apps never move under a resting pointer; the
  /// selected app centered when opening (`previous` nil).
  public static func first(previous: Int?, selected: Int, count: Int, fitting: Int) -> Int {
    let last = max(0, count - fitting)
    guard var first = previous else {
      return min(max(0, selected - fitting / 2), last)
    }
    if selected < first {
      first = selected
    } else if selected >= first + fitting {
      first = selected - fitting + 1
    }
    return min(max(0, first), last)
  }
}

public struct SwitcherColumn: Equatable, Sendable {
  /// Indices of the windows above the row, from the row up.
  public var above: [Int]
  /// Indices of the windows below the row, from the row down.
  public var below: [Int]

  /// Splits `count` windows around `selected`, nil when on the app, keeping at most `aboveLimit` above and
  /// `belowLimit` below.
  public init(count: Int, selected: Int?, aboveLimit: Int, belowLimit: Int) {
    let first = min(max(selected ?? 0, 0), count)
    above = Array((0..<first).reversed().prefix(max(aboveLimit, 0)))
    below = Array((first..<count).prefix(max(belowLimit, 0)))
  }

  /// Returns a column of `above` and `below`.
  public init(above: [Int], below: [Int]) {
    self.above = above
    self.below = below
  }
}
