import Foundation
import MinigunCore
import NailgunCore

/// The images attached to reminders, which EventKit does not expose: exported by the `Reminder Images` shortcut, made
/// from `~/.config/nailgun/shortcuts/reminder-images.plist`, which outputs the images of the reminders titled as its
/// input.
enum ReminderImages {
  static let shortcut = "Reminder Images"
  static let sourcePath = Paths.expand("~/.config/nailgun/shortcuts/reminder-images.plist")
  /// Where the images go, a directory per reminder id.
  static let directory = Paths.expand("~/.local/share/nailgun/todo-images")

  /// Whether the shortcut is in the Shortcuts app.
  static func isInstalled() throws -> Bool {
    let names = String(decoding: try Shell.run("shortcuts", ["list"]), as: UTF8.self)
    return names.split(separator: "\n").contains { $0 == shortcut }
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
    try Shell.run("shortcuts", ["run", shortcut, "--input-path", input, "--output-path", work + "/output/image"])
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

  /// Signs the shortcut's source and opens it in the Shortcuts app, which asks to add it.
  static func install() throws {
    let work = FileManager.default.temporaryDirectory.appendingPathComponent("nailgun-shortcut-\(UUID().uuidString)")
      .path
    try FileManager.default.createDirectory(atPath: work, withIntermediateDirectories: true)
    let unsigned = work + "/unsigned.shortcut"
    let signed = work + "/\(shortcut).shortcut"
    try Shell.run("plutil", ["-convert", "binary1", "-o", unsigned, sourcePath])
    try Shell.run("shortcuts", ["sign", "--mode", "people-who-know-me", "--input", unsigned, "--output", signed])
    try Shell.run("open", [signed])
  }
}
