import Foundation

/// The JetBrains (GoLand, IntelliJ) project of a space, `<space>/.idea/`: one module rooted at the space, `contexts/`
/// excluded, a git mapping per repository, and the repositories' toolchains. Files nailgun does not own (workspace, run
/// configurations) are kept, only the `GOROOT` of `workspace.xml` being set.
public struct SpaceIDEProject {
  public static let directory = ".idea"
  public static let moduleName = "space"

  /// mise's install directory.
  public var installs: String
  /// Installs the tools a repository names but mise lacks, without waiting, e.g. `mise install` in the background.
  public var install: (String) -> Void
  public var report: (String) -> Void

  /// Returns the generator.
  public init(
    installs: String = Toolchains.defaultInstalls, install: @escaping (String) -> Void = SpaceIDEProject.miseInstall,
    report: @escaping (String) -> Void
  ) {
    self.installs = installs
    self.install = install
    self.report = report
  }

  /// Runs `mise install` in `repository` in the background, its output dropped.
  public static func miseInstall(_ repository: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["mise", "install", "--quiet"]
    process.currentDirectoryURL = URL(fileURLWithPath: repository)
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try? process.run()
  }

  /// The toolchains of a space: the highest version asked of each tool, and its install directory when installed.
  struct Toolchain: Equatable {
    var tool: String
    var version: String
    var home: String?
  }

  /// Returns the toolchains of `space`'s repositories, starting the install of those missing.
  func toolchains(of space: Space) -> [Toolchain] {
    var asked: [String: (version: String, repository: String)] = [:]
    for repository in space.config.repositories {
      let path = space.path + "/" + repository.path
      for (tool, version) in Toolchains.detect(at: path) {
        if let current = asked[tool], current.version.compare(version, options: .numeric) != .orderedAscending {
          continue
        }
        asked[tool] = (version, path)
      }
    }
    var missing: [String] = []
    let result = Toolchains.tools.compactMap { tool -> Toolchain? in
      guard let asked = asked[tool] else {
        return nil
      }
      let home = Toolchains.installed(tool, asked.version, installs: installs)
      if home == nil, !missing.contains(asked.repository) {
        missing.append(asked.repository)
        report("\(tool) \(asked.version) is not installed: installing it in the background, sync again after")
      }
      return Toolchain(tool: tool, version: asked.version, home: home)
    }
    missing.forEach(install)
    return result
  }

  /// Writes `space`'s project, each owned file only when it changed. Does nothing for a space standing for another
  /// directory (`root:`).
  public func write(_ space: Space) throws {
    guard space.root == space.path else {
      return
    }
    let directory = space.path + "/" + Self.directory
    try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    let chains = toolchains(of: space)
    let files = [
      ".name": space.displayName + "\n",
      "modules.xml": modules(),
      Self.moduleName + ".iml": module(chains, excluded: Self.excluded(space)),
      "vcs.xml": vcs(space),
      "misc.xml": misc(chains),
    ]
    for (name, text) in files {
      try writeIfChanged(text, to: directory + "/" + name)
    }
    if let go = chains.first(where: { $0.tool == "go" })?.home {
      try setComponent(
        "GOROOT", line: "  <component name=\"GOROOT\" url=\"file://\(Self.escape(go))\" />",
        in: directory + "/workspace.xml")
    }
    if let node = chains.first(where: { $0.tool == "node" })?.home {
      let json = "{\"keyToString\": {\"nodejs_interpreter_path\": \"\(node)/bin/node\"}}"
      try addComponent(
        "PropertiesComponent", line: "  <component name=\"PropertiesComponent\"><![CDATA[\(json)]]></component>",
        in: directory + "/workspace.xml")
    }
  }

  private func modules() -> String {
    return xml([
      "  <component name=\"ProjectModuleManager\">",
      "    <modules>",
      "      <module fileurl=\"file://$PROJECT_DIR$/.idea/\(Self.moduleName).iml\" "
        + "filepath=\"$PROJECT_DIR$/.idea/\(Self.moduleName).iml\" />",
      "    </modules>",
      "  </component>",
    ])
  }

  /// The directories of `space`, relative to it, the module excludes.
  static func excluded(_ space: Space) -> [String] {
    return ["contexts"]
  }

  private func module(_ chains: [Toolchain], excluded: [String]) -> String {
    let java = chains.contains { $0.tool == "java" }
    var lines = [
      "<?xml version=\"1.0\" encoding=\"UTF-8\"?>",
      "<module type=\"\(java ? "JAVA_MODULE" : "WEB_MODULE")\" version=\"4\">",
    ]
    if chains.contains(where: { $0.tool == "go" }) {
      lines.append("  <component name=\"Go\" enabled=\"true\" />")
    }
    lines += [
      "  <component name=\"NewModuleRootManager\" inherit-compiler-output=\"true\">",
      "    <exclude-output />",
      // A module file in `.idea/` has `$MODULE_DIR$` standing for the project directory, not `.idea/`.
      "    <content url=\"file://$MODULE_DIR$\">",
    ]
    lines += excluded.map { "      <excludeDirectory url=\"file://$MODULE_DIR$/\(Self.escape($0))\" />" }
    lines += [
      "    </content>",
      "    <orderEntry type=\"inheritedJdk\" />",
      "    <orderEntry type=\"sourceDirectory\" forTests=\"false\" />",
      "  </component>",
      "</module>",
      "",
    ]
    return lines.joined(separator: "\n")
  }

  private func vcs(_ space: Space) -> String {
    var lines = ["  <component name=\"VcsDirectoryMappings\">"]
    for repository in space.config.repositories {
      lines.append("    <mapping directory=\"$PROJECT_DIR$/\(Self.escape(repository.path))\" vcs=\"Git\" />")
    }
    lines.append("  </component>")
    return xml(lines)
  }

  private func misc(_ chains: [Toolchain]) -> String {
    var lines: [String] = []
    if let java = chains.first(where: { $0.tool == "java" }) {
      lines.append(
        "  <component name=\"ProjectRootManager\" version=\"2\" project-jdk-name=\"\(Self.escape(java.version))\" "
          + "project-jdk-type=\"JavaSDK\" />")
    } else if let python = chains.first(where: { $0.tool == "python" }) {
      lines.append(
        "  <component name=\"ProjectRootManager\" version=\"2\" "
          + "project-jdk-name=\"Python \(Self.escape(python.version))\" project-jdk-type=\"Python SDK\" />")
    }
    return xml(lines)
  }

  private func xml(_ components: [String]) -> String {
    return
      (["<?xml version=\"1.0\" encoding=\"UTF-8\"?>", "<project version=\"4\">"] + components + ["</project>", ""])
      .joined(separator: "\n")
  }

  /// Sets the component `name` of the project file at `path` to `line`, keeping the rest of the file.
  func setComponent(_ name: String, line: String, in path: String) throws {
    guard var text = try? String(contentsOfFile: path, encoding: .utf8), text.contains("</project>") else {
      try writeIfChanged(xml([line]), to: path)
      return
    }
    var lines = text.components(separatedBy: "\n")
    if let index = lines.firstIndex(where: { $0.contains("<component name=\"\(name)\"") && $0.hasSuffix("/>") }) {
      lines[index] = line
    } else if let end = lines.lastIndex(where: { $0.contains("</project>") }) {
      lines.insert(line, at: end)
    }
    text = lines.joined(separator: "\n")
    try writeIfChanged(text, to: path)
  }

  /// Adds the component `name` to the project file at `path` as `line` unless it has one, which the IDE owns.
  func addComponent(_ name: String, line: String, in path: String) throws {
    let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
    guard !text.contains("<component name=\"\(name)\"") else {
      return
    }
    try setComponent(name, line: line, in: path)
  }

  private func writeIfChanged(_ text: String, to path: String) throws {
    if (try? String(contentsOfFile: path, encoding: .utf8)) != text {
      try text.write(toFile: path, atomically: true, encoding: .utf8)
    }
  }

  static func escape(_ text: String) -> String {
    return text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
      .replacingOccurrences(of: "<", with: "&lt;")
  }
}
