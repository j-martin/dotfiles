import Foundation
import MinigunCore
import NailgunCore

/// The images attached to reminders, which EventKit neither exposes nor attaches: two shortcuts do it, made from
/// `~/.config/nailgun/shortcuts/`, `Reminder Images` outputting the images of the reminders titled as its input, and
/// `Add Reminder With Image` adding one from `{title, notes, list, image}` JSON, the image in base64. Blocks: not on
/// the main thread.
enum ReminderImages {
  /// A shortcut of the Shortcuts app nailgun runs, made from its source file.
  struct Shortcut {
    let name: String
    let source: String
  }

  static let exporter = Shortcut(
    name: "Reminder Images", source: Paths.expand("~/.config/nailgun/shortcuts/reminder-images.plist"))
  static let adder = Shortcut(
    name: "Add Reminder With Image",
    source: Paths.expand("~/.config/nailgun/shortcuts/add-reminder-with-image.plist"))
  static let shortcuts = [exporter, adder]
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
    return shortcuts.filter { installed[$0.name] == nil }
  }

  /// Runs `shortcut` on the file `input`, its output written to `output` when given, by identifier: a name two
  /// shortcuts share is not found by name.
  private static func run(_ shortcut: Shortcut, input: String, output: String? = nil) throws {
    guard let identifier = try identifiers()[shortcut.name] else {
      throw Missing(name: shortcut.name)
    }
    try Shell.run(
      "shortcuts", ["run", identifier, "--input-path", input] + (output.map { ["--output-path", $0] } ?? []))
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
    let input = work + "/title.txt"
    try title.write(toFile: input, atomically: true, encoding: .utf8)
    try run(exporter, input: input, output: work + "/output/image")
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
    let payload: [String: String] = [
      "title": title, "notes": notes ?? "", "list": list, "image": data.base64EncodedString(),
    ]
    let input = FileManager.default.temporaryDirectory.appendingPathComponent(
      "nailgun-reminder-\(UUID().uuidString).json")
    try JSONSerialization.data(withJSONObject: payload).write(to: input)
    defer {
      try? FileManager.default.removeItem(at: input)
    }
    try run(adder, input: input.path)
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
      let signed = work + "/\(shortcut.name).shortcut"
      try Shell.run("plutil", ["-convert", "binary1", "-o", unsigned, shortcut.source])
      try Shell.run("shortcuts", ["sign", "--mode", "people-who-know-me", "--input", unsigned, "--output", signed])
      try Shell.run("open", ["-a", "Shortcuts", signed])
    }
    return missing.map(\.name)
  }
}
