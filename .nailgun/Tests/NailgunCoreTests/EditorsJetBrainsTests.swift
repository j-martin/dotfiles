import Testing

@testable import NailgunCore

@Suite struct EditorsJetBrainsTests {
  private let modes: [String: JetBrains.FileMode] = [
    "/src/code": .directory,
    "/src/code/infra": .directory,
    "/src/code/infra/Project.ts": .file,
  ]

  private func mode(_ path: String) -> JetBrains.FileMode? {
    return modes[path]
  }

  @Test func matchesAnyIntelliJBasedIDE() {
    #expect(JetBrains.matches(bundleID: "com.jetbrains.goland"))
    #expect(JetBrains.matches(bundleID: "com.jetbrains.intellij.ce"))
    #expect(JetBrains.matches(bundleID: "com.jetbrains.pycharm"))
    #expect(JetBrains.matches(bundleID: "com.google.android.studio"))
  }

  @Test func doesNotMatchOtherApps() {
    #expect(!JetBrains.matches(bundleID: "com.microsoft.VSCode"))
    #expect(!JetBrains.matches(bundleID: "org.gnu.Emacs"))
    #expect(!JetBrains.matches(bundleID: nil))
  }

  @Test func navigationPathJoinsTheComponentsUpToTheFile() {
    let components = ["code", "infra", "Project.ts", "Project", "constructor(), method"]
    #expect(
      JetBrains.navigationPath(root: "/src/code", components: components, file: "Project.ts", mode: mode)
        == "/src/code/infra/Project.ts")
  }

  @Test func navigationPathFindsTheFileInTheLastDirectoryWhenTheBarShowsASymbol() {
    #expect(
      JetBrains.navigationPath(
        root: "/src/code", components: ["code", "infra", "number, field"], file: "Project.ts", mode: mode)
        == "/src/code/infra/Project.ts")
  }

  @Test func navigationPathIsNilWithoutTheProjectDirectory() {
    #expect(
      JetBrains.navigationPath(root: "/src/code", components: ["other", "infra"], file: "Project.ts", mode: mode) == nil
    )
  }

  @Test func navigationPathIsNilWithoutTheFile() {
    #expect(
      JetBrains.navigationPath(root: "/src/code", components: ["code", "infra"], file: "a.go", mode: mode) == nil)
    #expect(JetBrains.navigationPath(root: "/src/code", components: [], file: "Project.ts", mode: mode) == nil)
  }

  @Test func titlePathIsTheFullPathOfFilesOutsideTheProject() {
    #expect(
      JetBrains.titlePath(title: "dotfiles – ~/code/infra/Project.ts", home: "/src", mode: mode)
        == "/src/code/infra/Project.ts")
    #expect(
      JetBrains.titlePath(title: "infra – /src/code/infra/Project.ts", home: "/home", mode: mode)
        == "/src/code/infra/Project.ts")
  }

  @Test func titlePathIsNilForAFileNameOrADirectory() {
    #expect(JetBrains.titlePath(title: "infra – Project.ts", home: "/src", mode: mode) == nil)
    #expect(JetBrains.titlePath(title: "dotfiles – ~/code/infra", home: "/src", mode: mode) == nil)
  }

  @Test func splitsTheTitleOnTheFirstSeparator() {
    let parts = JetBrains.splitTitle("infra – a – b.go")
    #expect(parts?.project == "infra")
    #expect(parts?.file == "a – b.go")
  }

  @Test func projectRootExpandsTheHome() {
    #expect(JetBrains.projectRoot(tooltip: "~/src/project", home: "/h") == "/h/src/project")
    #expect(JetBrains.projectRoot(tooltip: "Project", home: "/h") == nil)
  }
}
