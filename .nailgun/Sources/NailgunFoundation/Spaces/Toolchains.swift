import Foundation

/// The toolchains a repository asks for (Go, Node, Java, Python), from its `mise.toml` or `.tool-versions`, else from its own
/// files, and where mise installs them.
public enum Toolchains {
  /// The tools a JetBrains project configures, by their mise name.
  public static let tools = ["go", "node", "java", "python"]

  /// Returns the versions the repository at `path` asks for, by tool.
  public static func detect(at path: String) -> [String: String] {
    var versions = fromFiles(at: path)
    for (tool, version) in fromToolVersions(read(path + "/.tool-versions")) {
      versions[tool] = version
    }
    for name in ["mise.toml", ".mise.toml"] {
      for (tool, version) in fromMiseToml(read(path + "/" + name)) {
        versions[tool] = version
      }
    }
    return versions
  }

  /// Returns the tools of the `[tools]` table of a `mise.toml`, the first version of each.
  static func fromMiseToml(_ text: String) -> [String: String] {
    var versions: [String: String] = [:]
    var inTools = false
    for raw in text.split(separator: "\n") {
      let line = raw.trimmingCharacters(in: .whitespaces)
      if line.hasPrefix("[") {
        inTools = line == "[tools]"
        continue
      }
      guard inTools, let equal = line.firstIndex(of: "=") else {
        continue
      }
      let tool = line[..<equal].trimmingCharacters(in: .whitespaces).trimmingCharacters(
        in: CharacterSet(charactersIn: "\"'"))
      guard tools.contains(tool), let match = line[equal...].firstMatch(of: /["']([^"']+)["']/) else {
        continue
      }
      versions[tool] = String(match.1)
    }
    return versions
  }

  /// Returns the tools of a `.tool-versions` file (`nodejs` read as `node`, `golang` as `go`).
  static func fromToolVersions(_ text: String) -> [String: String] {
    var versions: [String: String] = [:]
    for line in text.split(separator: "\n") {
      let parts = line.split(separator: " ").map(String.init)
      guard parts.count >= 2, !parts[0].hasPrefix("#") else {
        continue
      }
      let tool = ["nodejs": "node", "golang": "go"][parts[0]] ?? parts[0]
      if tools.contains(tool) {
        versions[tool] = parts[1]
      }
    }
    return versions
  }

  /// Returns the versions named by the repository's own files: `go.mod`, `.nvmrc`/`.node-version`, `.java-version`,
  /// `.python-version`.
  static func fromFiles(at path: String) -> [String: String] {
    var versions: [String: String] = [:]
    let goMod = read(path + "/go.mod")
    if let match = goMod.firstMatch(of: /(?m)^toolchain go([0-9][0-9.]*)/)
      ?? goMod.firstMatch(of: /(?m)^go ([0-9][0-9.]*)/)
    {
      versions["go"] = String(match.1)
    }
    let files = [
      ("node", ".nvmrc"), ("node", ".node-version"), ("java", ".java-version"), ("python", ".python-version"),
    ]
    for (tool, file) in files where versions[tool] == nil {
      let version = read(path + "/" + file).split(separator: "\n").first.map {
        $0.trimmingCharacters(in: .whitespaces)
      }
      if let version, !version.isEmpty {
        versions[tool] = version.hasPrefix("v") ? String(version.dropFirst()) : version
      }
    }
    return versions
  }

  /// Returns mise's install directory of `tool` at `version`: the exact one, else the highest installed one it prefixes,
  /// nil when none is installed.
  public static func installed(_ tool: String, _ version: String, installs: String) -> String? {
    let directory = installs + "/" + tool
    let names = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
    if names.contains(version) {
      return directory + "/" + version
    }
    let matching = names.filter { $0.hasPrefix(version + ".") || $0.hasSuffix("-" + version) }
    return matching.max { $0.compare($1, options: .numeric) == .orderedAscending }.map { directory + "/" + $0 }
  }

  /// mise's install directory.
  public static var defaultInstalls: String {
    let environment = ProcessInfo.processInfo.environment
    if let data = environment["MISE_DATA_DIR"], !data.isEmpty {
      return data + "/installs"
    }
    let base = environment["XDG_DATA_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? Paths.expand("~/.local/share")
    return base + "/mise/installs"
  }

  private static func read(_ path: String) -> String {
    return (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
  }
}
