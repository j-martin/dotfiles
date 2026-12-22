import Foundation
import NailgunFoundation
import Testing
import Yams

@testable import NailgunCore

@Suite struct EditorsChoiceTests {
  private let emacs = ["emacsclient", "--no-wait", "+{line}:{column}", "{path}"]
  private let zed = ["zed", "{path}:{line}:{column}"]

  @Test func fillsThePathLineAndColumn() {
    #expect(
      EditorChoice.arguments(emacs, path: "/a b.txt", line: 12, column: 3)
        == ["emacsclient", "--no-wait", "+12:3", "/a b.txt"])
  }

  @Test func dropsTheColumnWhenMissing() {
    #expect(
      EditorChoice.arguments(emacs, path: "/a", line: 12, column: nil) == ["emacsclient", "--no-wait", "+12", "/a"])
    #expect(EditorChoice.arguments(zed, path: "/a", line: 12, column: nil) == ["zed", "/a:12"])
  }

  @Test func dropsTheLineArgumentOrSuffixWhenMissing() {
    #expect(EditorChoice.arguments(emacs, path: "/a", line: nil, column: nil) == ["emacsclient", "--no-wait", "/a"])
    #expect(EditorChoice.arguments(zed, path: "/a", line: nil, column: 4) == ["zed", "/a"])
  }

  @Test func dropsALineOrColumnFlagWithoutItsValue() {
    let goland = ["goland", "--line", "{line}", "--column", "{column}", "{path}"]
    #expect(
      EditorChoice.arguments(goland, path: "/a", line: 12, column: 3) == [
        "goland", "--line", "12", "--column", "3", "/a",
      ])
    #expect(EditorChoice.arguments(goland, path: "/a", line: 12, column: nil) == ["goland", "--line", "12", "/a"])
    #expect(EditorChoice.arguments(goland, path: "/a", line: nil, column: 3) == ["goland", "/a"])
  }

  @Test func findsAnEditorByName() throws {
    #expect(try EditorConfig().editor(named: "emacs").app == "Emacs")
    #expect(throws: EditorChoice.UnknownEditor(name: "vim")) { try EditorConfig().editor(named: "vim") }
  }

  @Test func usesEmacsForEveryFileByDefault() throws {
    let config = EditorConfig()
    #expect(try config.editor(for: "/src/main.go").name == "emacs")
    #expect(try config.editor(for: "/src/Makefile").name == "emacs")
  }

  @Test func picksTheEditorOfTheExtensionIgnoringCase() throws {
    let config = try YAMLDecoder().decode(
      EditorConfig.self, from: "default: emacs\nbyExtension:\n  go: goland\n")
    #expect(try config.editor(for: "/src/MAIN.GO").name == "goland")
    #expect(try config.editor(for: "/src/notes.md").name == "emacs")
  }

  @Test func matchesAWholeFileNameBeforeItsExtension() throws {
    let config = try YAMLDecoder().decode(
      EditorConfig.self, from: "default: emacs\nbyExtension:\n  pom.xml: goland\n  xml: sublime\n")
    #expect(try config.editor(for: "/src/POM.xml").name == "goland")
    #expect(try config.editor(for: "/src/other.xml").name == "sublime")
  }

  @Test func addsTheConfiguredEditorsToTheBuiltInOnes() throws {
    let config = try YAMLDecoder().decode(
      EditorConfig.self,
      from: """
        default: zed
        editors:
          zed:
            command: [zed, "{path}:{line}:{column}"]
          emacs:
            app: Emacs
            command: [emacsclient, "{path}"]
        """)
    #expect(try config.editor(for: "/a").command == EditorCommand(command: zed))
    #expect(config.editors["emacs"]?.command == ["emacsclient", "{path}"])
    #expect(config.editors["goland"] != nil)
  }

  @Test func rejectsAnUnknownEditor() throws {
    let config = try YAMLDecoder().decode(EditorConfig.self, from: "default: vim\n")
    #expect(throws: EditorChoice.UnknownEditor(name: "vim")) {
      try config.editor(for: "/a")
    }
  }

  @Test func opensTheProjectOfAJetBrainsIDEBeforeItsFiles() throws {
    let goland = try EditorConfig().editor(named: "goland")
    #expect(goland.project == ["/Applications/GoLand.app/Contents/MacOS/goland", "{path}"])
    #expect(try EditorConfig().editor(named: "intellij").app == "IntelliJ IDEA")
    #expect(try EditorConfig().editor(named: "emacs").project == nil)
  }

  @Test func theProjectIsTheSpaceHoldingTheFileThroughItsDirectory() {
    let match = HerdrSpaceMatch(
      space: Space(path: "/spaces/20261205-a"), path: "/spaces/20261205-a/infra/x.go", directories: [], herdr: nil)
    let project = EditorChoice.project(of: match)
    #expect(project?.directory == "/spaces/20261205-a")
    #expect(project?.path == "/spaces/20261205-a/infra/x.go")
  }

  @Test func thereIsNoProjectOutsideASpaceOrForARootSpace() {
    let root = HerdrSpaceMatch(
      space: Space(path: "/spaces/dotfiles", config: SpaceConfig(root: "/home")), path: "/spaces/dotfiles/x",
      directories: [], herdr: nil)
    #expect(EditorChoice.project(of: root) == nil)
    #expect(EditorChoice.project(of: nil) == nil)
  }
}
