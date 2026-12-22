import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct ToolchainsTests {
  @Test func readsTheToolsTableOfMiseToml() {
    let text =
      "[env]\ngo = \"no\"\n[tools]\ngo = \"1.26\"\nnode = [\"22\", \"20\"]\n\"java\" = { version = \"21\" }\nrust = \"1\"\n"
    #expect(Toolchains.fromMiseToml(text) == ["go": "1.26", "node": "22", "java": "21"])
  }

  @Test func readsToolVersions() {
    #expect(
      Toolchains.fromToolVersions("golang 1.25.1\nnodejs 22.1.0\n# python 3\n") == ["go": "1.25.1", "node": "22.1.0"])
  }

  @Test func prefersMiseOverTheRepositoryFiles() throws {
    let temp = try TemporaryDirectory()
    let repository = try temp.directory("repository")
    _ = try temp.file("repository/go.mod", "module x\n\ngo 1.24\n")
    _ = try temp.file("repository/.nvmrc", "v20.1.0\n")
    _ = try temp.file("repository/mise.toml", "[tools]\ngo = \"1.26\"\n")
    #expect(Toolchains.detect(at: repository) == ["go": "1.26", "node": "20.1.0"])
  }

  @Test func findsTheHighestInstalledVersionAPrefixNames() throws {
    let temp = try TemporaryDirectory()
    for version in ["1.26.5", "1.26.10", "1.27.1"] {
      _ = try temp.directory("installs/go/" + version)
    }
    #expect(Toolchains.installed("go", "1.26", installs: temp.path + "/installs") == temp.path + "/installs/go/1.26.10")
    #expect(
      Toolchains.installed("go", "1.27.1", installs: temp.path + "/installs") == temp.path + "/installs/go/1.27.1")
    #expect(Toolchains.installed("go", "1.28", installs: temp.path + "/installs") == nil)
  }
}

@Suite struct SpaceIDEProjectTests {
  let date = Date(timeIntervalSince1970: 1_796_000_000)

  private func space(_ workspace: Workspace, goVersion: String) throws -> Space {
    let repository = try workspace.repository("org/api")
    try "module x\n\ngo \(goVersion)\n".write(toFile: repository.path + "/go.mod", atomically: true, encoding: .utf8)
    try Shell.run("git", ["-C", repository.path, "add", "go.mod"])
    try Shell.run(
      "git", ["-C", repository.path, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "--quiet", "-m", "go"])
    var settings = workspace.settings
    settings.ideProject = false
    let space = try SpaceActions(settings: settings, prompter: ScriptedPrompter(), report: { _ in }).create(
      typed: "thing", date: date, repositories: [])
    return try workspace.worktree(repository, in: space)
  }

  @Test func writesAModuleRootedAtTheSpaceWithTheRepositoryMappingsAndGoroot() throws {
    let workspace = try Workspace()
    let space = try space(workspace, goVersion: "1.26")
    let go = try workspace.temp.directory("installs/go/1.26.3")
    try SpaceIDEProject(installs: workspace.temp.path + "/installs", install: { _ in }, report: { _ in }).write(space)
    let idea = space.path + "/.idea/"
    let module = try String(contentsOfFile: idea + "space.iml", encoding: .utf8)
    #expect(module.contains("<content url=\"file://$MODULE_DIR$\">"))
    #expect(module.contains("<excludeDirectory url=\"file://$MODULE_DIR$/contexts\" />"))
    #expect(module.contains("<component name=\"Go\" enabled=\"true\" />"))
    #expect(try String(contentsOfFile: idea + "vcs.xml", encoding: .utf8).contains("$PROJECT_DIR$/api\""))
    #expect(try String(contentsOfFile: idea + "workspace.xml", encoding: .utf8).contains("file://\(go)\""))
    #expect(try String(contentsOfFile: idea + "modules.xml", encoding: .utf8).contains("space.iml"))
  }

  @Test func keepsTheRestOfWorkspaceXml() throws {
    let workspace = try Workspace()
    let space = try space(workspace, goVersion: "1.26")
    _ = try workspace.temp.directory("installs/go/1.26.3")
    try FileManager.default.createDirectory(atPath: space.path + "/.idea", withIntermediateDirectories: true)
    let original =
      "<?xml version=\"1.0\"?>\n<project version=\"4\">\n  <component name=\"GOROOT\" url=\"file:///old\" />\n"
      + "  <component name=\"RunManager\" selected=\"x\" />\n</project>\n"
    try original.write(toFile: space.path + "/.idea/workspace.xml", atomically: true, encoding: .utf8)
    try SpaceIDEProject(installs: workspace.temp.path + "/installs", install: { _ in }, report: { _ in }).write(space)
    let text = try String(contentsOfFile: space.path + "/.idea/workspace.xml", encoding: .utf8)
    #expect(text.contains("RunManager"))
    #expect(!text.contains("file:///old"))
  }

  @Test func installsAMissingToolInTheBackground() throws {
    let workspace = try Workspace()
    let space = try space(workspace, goVersion: "1.30")
    var installed: [String] = []
    try SpaceIDEProject(
      installs: workspace.temp.path + "/installs", install: { installed.append($0) }, report: { _ in }
    ).write(space)
    #expect(installed == [space.path + "/api"])
    #expect(!FileManager.default.fileExists(atPath: space.path + "/.idea/workspace.xml"))
  }

  @Test func syncWritesTheProject() throws {
    let workspace = try Workspace()
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "thing", date: date, repositories: [])
    #expect(FileManager.default.fileExists(atPath: space.path + "/.idea/space.iml"))
  }

  @Test func skipsASpaceStandingForAnotherDirectory() throws {
    let workspace = try Workspace()
    var settings = workspace.settings
    settings.ideProject = false
    let actions = SpaceActions(settings: settings, prompter: ScriptedPrompter(), report: { _ in })
    let space = try actions.create(typed: "home", date: date, repositories: [])
    try "root: ~\n".write(toFile: space.configPath, atomically: true, encoding: .utf8)
    try SpaceIDEProject(install: { _ in }, report: { _ in }).write(actions.store.load(space.path))
    #expect(!FileManager.default.fileExists(atPath: space.path + "/.idea"))
  }
}
