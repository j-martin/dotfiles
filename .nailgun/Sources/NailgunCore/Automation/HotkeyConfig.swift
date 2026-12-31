import Foundation
import Yams

/// A modifier key of a hotkey.
public enum Modifier: String, Codable, CaseIterable, Sendable, Comparable {
  case cmd, alt, ctrl, shift

  /// Symbol shown in the cheat sheet, e.g. `⌘`.
  public var symbol: String {
    switch self {
    case .cmd: return "⌘"
    case .alt: return "⌥"
    case .ctrl: return "⌃"
    case .shift: return "⇧"
    }
  }

  /// Name shown after `Hyper-`, e.g. `Shift`.
  public var name: String {
    switch self {
    case .cmd: return "Cmd"
    case .alt: return "Opt"
    case .ctrl: return "Ctrl"
    case .shift: return "Shift"
    }
  }

  public static func < (lhs: Modifier, rhs: Modifier) -> Bool {
    return allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
  }
}

/// A key with its modifiers, e.g. hyper + J.
public struct KeyChord: Hashable, Sendable {
  public var modifiers: Set<Modifier>
  public var key: String

  public init(modifiers: Set<Modifier>, key: String) {
    self.modifiers = modifiers
    self.key = key
  }

  /// Returns the chord as shown in the cheat sheet, e.g. `⌘⌥⌃J`.
  public var label: String {
    return modifiers.sorted().map(\.symbol).joined() + keyName
  }

  /// Returns the chord as shown to people, `hyper` named, e.g. `Hyper-J` and `Hyper-Shift-J`, else as `label`.
  public func label(hyper: Set<Modifier>) -> String {
    guard !hyper.isEmpty, hyper.isSubset(of: modifiers) else {
      return label
    }
    let rest = modifiers.subtracting(hyper).sorted().map(\.name)
    return (["Hyper"] + rest + [keyName]).joined(separator: "-")
  }

  private var keyName: String {
    return key.count == 1 ? key.uppercased() : key.capitalized
  }
}

/// A scalar argument of an action, passed to it as is.
public enum ActionArgument: Equatable, Sendable, Codable {
  case string(String)
  case number(Double)
  case bool(Bool)

  /// Reads `true` and `false` as booleans and numbers as numbers, the rest as strings: unlike YAML 1.1, `on`, `off`,
  /// `yes` and `no` stay strings, e.g. the `on` of a Home Assistant scene.
  public init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    let raw = try container.decode(String.self)
    if raw == "true" || raw == "false" {
      self = .bool(raw == "true")
    } else if let value = Double(raw) {
      self = .number(value)
    } else {
      self = .string(raw)
    }
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case .string(let value): try container.encode(value)
    case .number(let value): try container.encode(value)
    case .bool(let value): try container.encode(value)
    }
  }

  /// The value for `JSONSerialization`.
  public var json: Any {
    switch self {
    case .string(let value): return value
    case .number(let value): return value
    case .bool(let value): return value
    }
  }

  /// The value as a string, numbers without a trailing `.0`.
  public var string: String {
    switch self {
    case .string(let value): return value
    case .number(let value): return value == value.rounded() ? String(Int(value)) : String(value)
    case .bool(let value): return String(value)
    }
  }

  /// The value as a number, nil for a string that is not one.
  public var number: Double? {
    switch self {
    case .string(let value): return Double(value)
    case .number(let value): return value
    case .bool(let value): return value ? 1 : 0
    }
  }
}

/// What a hotkey does.
public enum HotkeyAction: Equatable, Sendable {
  /// Launches or focuses the first of the apps running or installed (the last one when none is), or focuses its next
  /// window when it is frontmost, e.g. a web app with a fallback.
  case app([String])
  /// Cycles through the running or installed apps in order, launching the next installed one when it is not yet
  /// running.
  case cycleApps([String])
  /// Moves the focused window to the next of `positions`, unit rects `[x, y, w, h]` of its screen, or of `ultraWide` on
  /// an ultra wide screen. A single position is toggled with the previous frame when `reversable`.
  case position(positions: [[Double]], ultraWide: [[Double]]?)
  /// Presses another chord.
  case remap(KeyChord)
  /// Runs a named action with `arguments`, e.g. `windows.pushUp`.
  case named(String, arguments: [ActionArgument])
}

/// A hotkey of `hotkeys.yaml`.
public struct HotkeyBinding: Equatable, Sendable {
  public var chord: KeyChord
  public var action: HotkeyAction
  public var description: String?
  /// For a mode binding, whether running it leaves the mode: all do but the ones with `stay: true`, e.g. the volume.
  public var exitsMode: Bool

  public init(chord: KeyChord, action: HotkeyAction, description: String? = nil, exitsMode: Bool = true) {
    self.chord = chord
    self.action = action
    self.description = description
    self.exitsMode = exitsMode
  }

  /// Text of the cheat sheet and of the alert shown when it runs.
  public var label: String {
    if let description {
      return description
    }
    switch action {
    case .app(let names): return names.joined(separator: " or ")
    case .cycleApps(let names): return names.joined(separator: " / ")
    case .position: return "Window position"
    case .remap(let chord): return "Remap to " + chord.label
    case .named(let name, _): return name
    }
  }
}

/// A mode: its trigger shows an alert and enables its bindings, pressed without modifiers too, until escape or `q`.
public struct HotkeyMode: Equatable, Sendable {
  public var name: String
  public var trigger: KeyChord
  public var bindings: [HotkeyBinding]
  /// Seconds in the mode before the overlay of its bindings shows, at once by default (`overlayDelay`).
  public var overlayDelay: Double = 0

  /// The overlay of its bindings: its name, then each key as typed in the mode, hyper left out, and what it does.
  public func overlay(hyper: Set<Modifier>) -> String {
    let lines = bindings.map { binding in
      let key = KeyChord(modifiers: binding.chord.modifiers.subtracting(hyper), key: binding.chord.key).label
      return "\(key)\t\(binding.description ?? binding.label)"
    }
    return ([name + " Mode"] + lines + ["esc\tLeave"]).joined(separator: "\n")
  }
}

/// Apps getting every hyper chord while frontmost, e.g. Screen Sharing sending them to the remote Mac, but `release`,
/// which gives the focus back to the previous app.
public struct HotkeyPassThrough: Equatable, Sendable {
  /// Bundle identifiers of the apps.
  public var apps: [String] = []
  /// Chord leaving the app, hyper + escape by default.
  public var release: KeyChord

  public init(apps: [String] = [], release: KeyChord) {
    self.apps = apps
    self.release = release
  }
}

/// The hotkeys of `~/.config/nailgun/hotkeys.yaml`.
public struct HotkeyConfig: Equatable, Sendable {
  /// Modifiers of the bindings without `mods`, `shift: true` adding shift.
  public var hyper: Set<Modifier> = [.cmd, .alt, .ctrl]
  /// Bindings always enabled.
  public var global: [HotkeyBinding] = []
  /// Bindings enabled while the app of that name is frontmost.
  public var apps: [String: [HotkeyBinding]] = [:]
  public var modes: [HotkeyMode] = []
  /// Apps getting the hyper chords, none by default.
  public var passThrough = HotkeyPassThrough(release: KeyChord(modifiers: [.cmd, .alt, .ctrl], key: "escape"))

  public init() {}

  /// Returns the chord of the first global binding running the action `name` without arguments, e.g. to show it next
  /// to the menu item running the same action; nil when no hotkey runs it.
  public func chord(forAction name: String) -> KeyChord? {
    return global.first { Self.runs($0, name) }?.chord
  }

  /// Returns the keys running the action `name` without arguments, as shown to people: a global binding's chord, e.g.
  /// `Hyper-J`, else a mode binding's, after the mode's trigger, e.g. `Hyper-Space, then D`; nil when no hotkey runs it.
  public func shortcut(forAction name: String) -> String? {
    if let chord = chord(forAction: name) {
      return label(chord)
    }
    for mode in modes {
      if let binding = mode.bindings.first(where: { Self.runs($0, name) }) {
        let rest = binding.chord.modifiers.subtracting(hyper).sorted().map(\.name)
        let key = KeyChord(modifiers: [], key: binding.chord.key).label
        return "\(label(mode.trigger)), then " + (rest + [key]).joined(separator: "-")
      }
    }
    return nil
  }

  /// Whether `binding` runs the action `name` without arguments.
  private static func runs(_ binding: HotkeyBinding, _ name: String) -> Bool {
    if case .named(name, let arguments) = binding.action {
      return arguments.isEmpty
    }
    return false
  }

  /// Whether `chord` holds every hyper modifier, e.g. hyper + shift + J, a chord passed through to a `passThrough` app.
  /// Returns `chord` as shown to people, e.g. `Hyper-Shift-J`.
  public func label(_ chord: KeyChord) -> String {
    return chord.label(hyper: hyper)
  }

  public func isHyper(_ chord: KeyChord) -> Bool {
    return hyper.isSubset(of: chord.modifiers)
  }

  /// Whether the app of `bundleIdentifier` gets the hyper chords while frontmost.
  public func passesThrough(_ bundleIdentifier: String?) -> Bool {
    return bundleIdentifier.map(passThrough.apps.contains) ?? false
  }

  /// Config read when no path is given.
  public static let defaultPath = "~/.config/nailgun/hotkeys.yaml"

  struct BindingFile: Decodable {
    var key: String
    var mods: [Modifier]?
    var shift: Bool?
    var description: String?
    var stay: Bool?
    var app: AppNames?
    var cycleApps: [String]?
    var position: [[Double]]?
    var ultraWide: [[Double]]?
    var remap: ChordFile?
    var action: String?
    var args: [ActionArgument]?
  }

  /// The `app` of a binding: a name, or names, the first running or installed one opened.
  struct AppNames: Decodable {
    var names: [String]

    init(from decoder: Decoder) throws {
      let container = try decoder.singleValueContainer()
      if let name = try? container.decode(String.self) {
        names = [name]
      } else {
        names = try container.decode([String].self)
      }
    }
  }

  struct ChordFile: Decodable {
    var key: String
    var mods: [Modifier]?
  }

  struct ModeFile: Decodable {
    var name: String
    var trigger: ChordFile
    var bindings: [BindingFile]
    var overlayDelay: Double?
  }

  struct PassThroughFile: Decodable {
    var apps: [String]?
    var release: ChordFile?
  }

  struct File: Decodable {
    var hyper: [Modifier]?
    var passThrough: PassThroughFile?
    var global: [BindingFile]?
    var apps: [String: [BindingFile]]?
    var modes: [ModeFile]?
  }

  /// An invalid binding.
  public struct Failure: Error, CustomStringConvertible {
    public var description: String
  }

  /// Returns the config of the YAML `content`.
  public static func parse(_ content: String) throws -> HotkeyConfig {
    let file = try YAMLDecoder().decode(File.self, from: content)
    var config = HotkeyConfig()
    if let hyper = file.hyper {
      config.hyper = Set(hyper)
    }
    let bindings = { (files: [BindingFile]) in try files.map { try config.binding($0) } }
    config.global = try bindings(file.global ?? [])
    config.apps = try (file.apps ?? [:]).mapValues(bindings)
    config.modes = try (file.modes ?? []).map { mode in
      HotkeyMode(
        name: mode.name, trigger: config.chord(mode.trigger.key, mods: mode.trigger.mods, shift: false),
        bindings: try bindings(mode.bindings), overlayDelay: mode.overlayDelay ?? 0)
    }
    let release = file.passThrough?.release.map { config.chord($0.key, mods: $0.mods, shift: false) }
    if let release, KeyCodes.code(for: release.key) == nil {
      throw Failure(description: "unknown passThrough release key \(release.key)")
    }
    config.passThrough = HotkeyPassThrough(
      apps: file.passThrough?.apps ?? [],
      release: release ?? KeyChord(modifiers: config.hyper, key: "escape"))
    return config
  }

  /// Reads the config at `path`.
  public static func read(path: String) throws -> HotkeyConfig {
    return try parse(String(contentsOfFile: Paths.expand(path), encoding: .utf8))
  }

  func chord(_ key: String, mods: [Modifier]?, shift: Bool) -> KeyChord {
    var modifiers = mods.map(Set.init) ?? hyper
    if shift {
      modifiers.insert(.shift)
    }
    return KeyChord(modifiers: modifiers, key: key.lowercased())
  }

  func binding(_ file: BindingFile) throws -> HotkeyBinding {
    let chord = chord(file.key, mods: file.mods, shift: file.shift ?? false)
    guard KeyCodes.code(for: chord.key) != nil else {
      throw Failure(description: "unknown key \(file.key)")
    }
    let actions: [HotkeyAction?] = [
      file.app.map { HotkeyAction.app($0.names) },
      file.cycleApps.map { HotkeyAction.cycleApps($0) },
      file.position.map { HotkeyAction.position(positions: $0, ultraWide: file.ultraWide) },
      file.remap.map { HotkeyAction.remap(self.chord($0.key, mods: $0.mods ?? [], shift: false)) },
      file.action.map { HotkeyAction.named($0, arguments: file.args ?? []) },
    ]
    let set = actions.compactMap { $0 }
    guard set.count == 1, let action = set.first else {
      throw Failure(description: "\(chord.label) needs one of app, cycleApps, position, remap or action")
    }
    if case .app(let names) = action, names.isEmpty {
      throw Failure(description: "\(chord.label) app needs a name")
    }
    if case .cycleApps(let names) = action, names.isEmpty {
      throw Failure(description: "\(chord.label) cycleApps needs a name")
    }
    if case .position(let positions, _) = action, positions.contains(where: { $0.count != 4 }) {
      throw Failure(description: "\(chord.label) positions are [x, y, w, h]")
    }
    return HotkeyBinding(chord: chord, action: action, description: file.description, exitsMode: !(file.stay ?? false))
  }
}
