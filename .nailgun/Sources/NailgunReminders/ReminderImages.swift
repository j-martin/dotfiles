import CryptoKit
import Foundation
import NailgunCore
import NailgunFoundation
import NailgunKit

/// The images attached to reminders, which EventKit neither exposes nor attaches: the `Nailgun Reminders` shortcut
/// does it, made from `~/.config/nailgun/shortcuts/nailgun-reminders.plist`. Its input is `{add, find}` JSON: it adds
/// a reminder for each `{title, notes, list, image}` of `add`, the image in base64, then outputs the images of the
/// reminders titled `find`. It has no If, which the shortcuts generated never ran: each part goes over what is empty
/// for the other (a Repeat over no item, a title no reminder has). Blocks: not on the main thread.
enum ReminderImages {
  /// A shortcut of the Shortcuts app nailgun runs, made from its source file, installed under its name and version,
  /// e.g. `Nailgun Reminders 3f2a9c`, so a changed source is a shortcut to add again.
  struct Shortcut {
    let name: String
    let source: String

    /// The first characters of the SHA-256 of its source: changes with it.
    var version: String {
      let data = FileManager.default.contents(atPath: source) ?? Data()
      return SHA256.hash(data: data).prefix(3).map { String(format: "%02x", $0) }.joined()
    }

    /// The name it is installed under in Shortcuts.
    var installedName: String {
      return ShortcutVersion.installedName(name, version: version)
    }

    /// Returns whether `other`, a shortcut of the Shortcuts app, is another version of it.
    func isOtherVersion(_ other: String) -> Bool {
      return ShortcutVersion.isOtherVersion(other, of: name, version: version)
    }
  }

  /// The shortcuts not as nailgun needs them: those to add (missing, or another version only), and the other versions
  /// to delete by hand, which the `shortcuts` command cannot.
  struct Check: Equatable {
    var toAdd: [String] = []
    var toDelete: [String] = []

    var isEmpty: Bool { toAdd.isEmpty && toDelete.isEmpty }

    /// What to do, e.g. for an alert.
    var text: String {
      var lines: [String] = []
      if !toAdd.isEmpty {
        lines.append("Add \(toAdd.joined(separator: ", ")): `nailgun todo images --install`")
      }
      if !toDelete.isEmpty {
        lines.append("Delete in Shortcuts: \(toDelete.joined(separator: ", "))")
      }
      return lines.joined(separator: "\n")
    }
  }

  /// Compares the shortcuts nailgun needs with those of the Shortcuts app.
  static func check() throws -> Check {
    let installed = try identifiers().keys
    var check = Check()
    for shortcut in shortcuts {
      if !installed.contains(shortcut.installedName) {
        check.toAdd.append(shortcut.installedName)
      }
      check.toDelete += installed.filter(shortcut.isOtherVersion).sorted()
    }
    return check
  }

  static let reminders = Shortcut(
    name: "Nailgun Reminders", source: Paths.expand("~/.config/nailgun/shortcuts/nailgun-reminders.plist"))
  /// Adds `tags` to the reminders titled `title`, its input `{title, tags}` JSON.
  static let tags = Shortcut(
    name: "Nailgun Tags", source: Paths.expand("~/.config/nailgun/shortcuts/nailgun-tags.plist"))
  static let shortcuts = [reminders, tags]
  /// Where the images go, a directory per reminder id.
  static let directory = Paths.expand("~/.local/share/nailgun/todo-images")

  struct Missing: Error, CustomStringConvertible {
    let name: String
    var description: String {
      return "No \(name) shortcut: add it with `nailgun todo images --install`"
    }
  }

  /// Returns the identifiers of the shortcuts by name, the first of those sharing one.
  static func identifiers() throws -> [String: String] {
    let lines = String(decoding: try Shell.run("shortcuts", ["list", "--show-identifiers"]), as: UTF8.self)
    var found: [String: String] = [:]
    for line in lines.split(separator: "\n") {
      guard line.hasSuffix(")"), let open = line.range(of: " (", options: .backwards) else {
        continue
      }
      let name = String(line[..<open.lowerBound])
      if found[name] == nil {
        found[name] = String(line[open.upperBound..<line.index(before: line.endIndex)])
      }
    }
    return found
  }

  /// Returns the shortcuts missing from the Shortcuts app.
  static func missing() throws -> [Shortcut] {
    let installed = try identifiers()
    return shortcuts.filter { installed[$0.installedName] == nil }
  }

  /// Runs the shortcut on the reminders to `add` and the title to `find`, its output written to `output` when given,
  /// by identifier: a name two shortcuts share is not found by name.
  private static func run(add: [[String: String]], find: String, output: String? = nil) throws {
    guard let identifier = try identifiers()[reminders.installedName] else {
      throw Missing(name: reminders.installedName)
    }
    let input = FileManager.default.temporaryDirectory.appendingPathComponent(
      "nailgun-reminders-\(UUID().uuidString).json")
    try JSONSerialization.data(withJSONObject: ["add": add, "find": find] as [String: Any]).write(to: input)
    defer {
      try? FileManager.default.removeItem(at: input)
    }
    try Shell.run(
      "shortcuts", ["run", identifier, "--input-path", input.path] + (output.map { ["--output-path", $0] } ?? []))
  }

  /// Adds `tags` to the reminders titled `title` with the `Nailgun Tags` shortcut.
  static func addTags(_ tags: [String], title: String) throws {
    guard let identifier = try identifiers()[self.tags.installedName] else {
      throw Missing(name: self.tags.installedName)
    }
    let input = FileManager.default.temporaryDirectory.appendingPathComponent("nailgun-tags-\(UUID().uuidString).json")
    try JSONSerialization.data(withJSONObject: ["title": title, "tags": tags] as [String: Any]).write(to: input)
    defer {
      try? FileManager.default.removeItem(at: input)
    }
    try Shell.run("shortcuts", ["run", identifier, "--input-path", input.path])
  }

  /// Exports the images of the reminder `id` titled `title` to `<directory>/<id>/<n>.<extension>`, replacing those
  /// exported before, and returns their paths, empty without any.
  static func export(id: String, title: String) throws -> [String] {
    let files = FileManager.default
    let target = directory + "/" + id
    if files.fileExists(atPath: target) {
      try files.removeItem(atPath: target)
    }
    let work = target + "/.shortcut"
    try files.createDirectory(atPath: work + "/output", withIntermediateDirectories: true)
    defer {
      try? files.removeItem(atPath: work)
    }
    try run(add: [], find: title, output: work + "/output/image")
    let outputs = try outputFiles(in: work + "/output")
    let paths = try outputs.enumerated().map { index, file in
      let data = try Data(contentsOf: URL(fileURLWithPath: file))
      let path = target + "/\(index + 1).\(ImageFormat.fileExtension(of: data) ?? "image")"
      try files.moveItem(atPath: file, toPath: path)
      return path
    }
    if paths.isEmpty {
      try files.removeItem(atPath: target)
    }
    return paths
  }

  /// Adds a reminder titled `title` with `notes` to `list`, the image file `image` attached.
  static func add(title: String, notes: String?, list: String, image: String) throws {
    let data = try Data(contentsOf: URL(fileURLWithPath: image))
    let reminder = ["title": title, "notes": notes ?? "", "list": list, "image": data.base64EncodedString()]
    try run(add: [reminder], find: "")
  }

  /// Returns the files under `directory`, sorted, those of its subdirectories included: the shortcut's output, one
  /// file or a directory of them.
  private static func outputFiles(in directory: String) throws -> [String] {
    var found: [String] = []
    for name in try FileManager.default.contentsOfDirectory(atPath: directory).sorted() {
      let path = directory + "/" + name
      var isDirectory: ObjCBool = false
      FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
      found += isDirectory.boolValue ? try outputFiles(in: path) : [path]
    }
    return found
  }

  /// Signs the missing shortcuts and opens them in the Shortcuts app, which asks to add each, and returns their names.
  /// The app is started first: opening a shortcut while it starts shows no import screen.
  static func install() throws -> [String] {
    let missing = try missing()
    guard !missing.isEmpty else {
      return []
    }
    try Shell.run("open", ["-a", "Shortcuts"])
    Thread.sleep(forTimeInterval: 2)
    let work = FileManager.default.temporaryDirectory.appendingPathComponent("nailgun-shortcut-\(UUID().uuidString)")
      .path
    try FileManager.default.createDirectory(atPath: work, withIntermediateDirectories: true)
    for shortcut in missing {
      let unsigned = work + "/unsigned.shortcut"
      let signed = work + "/\(shortcut.installedName).shortcut"
      try Shell.run("plutil", ["-convert", "binary1", "-o", unsigned, shortcut.source])
      try Shell.run("shortcuts", ["sign", "--mode", "people-who-know-me", "--input", unsigned, "--output", signed])
      try Shell.run("open", ["-a", "Shortcuts", signed])
    }
    // Its import dialog otherwise opens behind the front app's windows, unseen.
    try? Shell.run("open", ["-a", "Shortcuts"])
    return missing.map(\.installedName)
  }
}
