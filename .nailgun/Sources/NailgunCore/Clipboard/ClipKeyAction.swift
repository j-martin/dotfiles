import Foundation

/// A key action of the pickers listing clips, one table for every picker and tab: a key does the same thing on the
/// same kind of clip wherever it is listed, e.g. ⌘⏎ on a pull request in the `All` tab as in the `GitHub` tab.
public enum ClipKeyAction: CaseIterable, Equatable, Sendable {
  case pickCopies
  case space
  case intake
  case pasteAs
  case link
  case open
  /// Opens an image in Preview with an arrow placed on it, to annotate it.
  case markup
  case remind
  case copyPaths
  case save
  case deleteSecrets
  /// Sends a text to the clipboard of every other machine of the mesh: only once the mesh has hosts.
  case sendToMachines
  /// Prompts an agent with the clip, as hyper+shift+i: only on the alert of a copy in Herdr, where it takes ⌘I, so it
  /// is left out of `allCases`, the table of the pickers.
  case prompt

  /// The actions of the pickers, in the order of their hints: every one but `prompt`.
  public static let allCases: [ClipKeyAction] = [
    .pickCopies, .space, .intake, .pasteAs, .link, .open, .markup, .remind, .copyPaths, .save, .deleteSecrets,
    .sendToMachines,
  ]

  /// Its key, as typed without modifiers, ⏎ being `\r`.
  public var key: String {
    switch self {
    case .pickCopies: return "\r"
    case .space, .save: return "s"
    case .intake, .prompt: return "i"
    case .pasteAs: return "m"
    case .link: return "l"
    case .open: return "o"
    case .markup: return "e"
    case .remind: return "r"
    case .copyPaths: return "c"
    case .deleteSecrets: return "d"
    case .sendToMachines: return "b"
    }
  }

  /// Whether its key is pressed with shift, besides command.
  public var shift: Bool {
    return self == .copyPaths || self == .save || self == .deleteSecrets
  }

  /// Its shortcut as shown in its hint, e.g. `⇧⌘S`.
  public var shortcut: String {
    return (shift ? "⇧⌘" : "⌘") + (self == .pickCopies ? "⏎" : key.uppercased())
  }

  /// Whether it acts on `entry`, one of `copies` copies of the same item (see `ClipboardEntry.groupKey`), `mesh` telling
  /// whether the mesh has machines to send it to.
  public func applies(to entry: ClipboardEntry, copies: Int = 1, mesh: Bool = false) -> Bool {
    switch self {
    case .pickCopies: return copies > 1
    case .space: return !ClipSpaceAction.applying(to: entry).isEmpty
    case .intake: return ClipSpaceAction.applying(to: entry).contains(.intake)
    case .pasteAs: return !ClipPasteAction.applying(to: entry).isEmpty
    case .link: return ClipPasteAction.applying(to: entry).contains(.link)
    case .open: return !entry.paths.isEmpty || entry.webURL != nil
    case .markup: return entry.image != nil
    case .remind: return (entry.isText && !entry.redacted) || entry.image != nil
    case .copyPaths: return !entry.paths.isEmpty
    case .save: return entry.isText && !entry.redacted
    case .deleteSecrets: return entry.secret != nil
    case .sendToMachines: return mesh && entry.isText && !entry.redacted && entry.secret == nil
    case .prompt: return entry.isText && !entry.redacted && entry.text.contains { !$0.isWhitespace }
    }
  }

  /// Returns its hint for `entry`, one of `copies` copies of the same item, e.g. `⌘O opens in Preview`.
  public func hint(for entry: ClipboardEntry, copies: Int = 1) -> String {
    let description: String
    switch self {
    case .pickCopies: description = "picks one of its \(copies) copies"
    case .space: description = "space…"
    case .intake: description = "starts work from it (intake)"
    case .pasteAs: description = "pastes as…"
    case .link: description = "pastes as a Markdown link"
    case .open:
      description = entry.image != nil ? "opens in Preview" : entry.files != nil ? "opens" : "opens in the browser"
    case .markup: description = "annotates in Preview, an arrow placed"
    case .remind: description = "adds a reminder…"
    case .copyPaths: description = "copies the paths"
    case .save: description = "saves as a snippet"
    case .deleteSecrets: description = "deletes all the secrets"
    case .sendToMachines: description = "sends to every machine's clipboard"
    case .prompt: description = "prompts an agent with it"
    }
    return shortcut + " " + description
  }

  /// Returns the actions acting on `entry`, one of `copies` copies of the same item, in the order of their hints,
  /// `mesh` telling whether the mesh has machines to send it to.
  public static func applying(to entry: ClipboardEntry, copies: Int = 1, mesh: Bool = false) -> [ClipKeyAction] {
    return allCases.filter { $0.applies(to: entry, copies: copies, mesh: mesh) }
  }

  /// Returns the hints of the actions acting on `entry`, one of `copies` copies of the same item, `mesh` telling
  /// whether the mesh has machines to send it to.
  public static func hints(for entry: ClipboardEntry, copies: Int = 1, mesh: Bool = false) -> [String] {
    return applying(to: entry, copies: copies, mesh: mesh).map { $0.hint(for: entry, copies: copies) }
  }

  /// Herdr's bundle ID: its copies, e.g. a selection, offer only `prompt` on their alert.
  public static let herdr = "dev.herdr.app"

  /// Returns the actions whose key works while the alert of the copy `entry` shows in the app with `bundleID`, ⌘R
  /// taking over the browsers' reload while it does: in Herdr, only ⌘I prompting an agent with it (its other keys
  /// stay Herdr's); for an image, opening it in Preview or annotating it there, in any app.
  public static func alertActions(for entry: ClipboardEntry, inApp bundleID: String? = nil) -> [ClipKeyAction] {
    if entry.image != nil {
      return [.open, .markup, .remind]
    }
    let actions: [ClipKeyAction] = bundleID == herdr ? [.prompt] : [.space, .intake, .remind]
    return actions.filter { $0.applies(to: entry) }
  }

  /// The apps whose ⌘ keys the alert's actions take while it shows: Slack and the Chromium browsers, where ⌘S saves
  /// nothing worth keeping, and Herdr, for ⌘I alone; elsewhere, e.g. in Emacs, the keys stay the app's.
  public static let alertApps: Set<String> = [
    "com.tinyspeck.slackmacgap", "com.brave.Browser", "com.brave.Browser.beta", "com.brave.Browser.nightly",
    "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary", "org.chromium.Chromium",
    "com.microsoft.edgemac", "company.thebrowser.Browser", "com.vivaldi.Vivaldi", "com.operasoftware.Opera", herdr,
  ]

  /// Returns whether the action keys of the alert of `entry` work in the app with `bundleID`: in any app for an image,
  /// often copied by a screenshot whatever app is in front, else see `alertKeysWork(inApp:)`.
  public static func alertKeysWork(for entry: ClipboardEntry, inApp bundleID: String?) -> Bool {
    return entry.image != nil || alertKeysWork(inApp: bundleID)
  }

  /// Returns whether the alert's action keys work in the app with `bundleID`: one of `alertApps`, or one of their web
  /// apps, e.g. `com.brave.Browser.app.<id>`.
  public static func alertKeysWork(inApp bundleID: String?) -> Bool {
    guard let bundleID else {
      return false
    }
    return alertApps.contains(bundleID) || alertApps.contains { bundleID.hasPrefix($0 + ".app.") }
  }

  /// Returns the alert of the copy `entry` in the app with `bundleID`, with the hints of its `alertActions` on their own
  /// line.
  public static func alertMessage(for entry: ClipboardEntry, inApp bundleID: String? = nil) -> String {
    let hints = alertActions(for: entry, inApp: bundleID).map { $0.hint(for: entry) }
    return ([entry.alertText()] + (hints.isEmpty ? [] : [hints.joined(separator: " · ")])).joined(separator: "\n")
  }

  /// Returns the copies of each item of `entries` by `ClipboardEntry.groupKey`, in the order of `entries`.
  public static func copies(in entries: [ClipboardEntry]) -> [String: [ClipboardEntry]] {
    var copies: [String: [ClipboardEntry]] = [:]
    for entry in entries {
      if let key = entry.groupKey {
        copies[key, default: []].append(entry)
      }
    }
    return copies
  }
}

extension ClipboardEntry {
  /// Paths of an image clip, its saved PNG, or of a files clip, empty for a text.
  public var paths: [String] {
    return image.map { [$0] } ?? files ?? []
  }
}
