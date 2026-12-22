import Foundation
import Testing

@testable import NailgunFoundation

/// A temporary directory removed when the test ends.
final class TemporaryDirectory {
  let path: String

  init() throws {
    let base = (NSTemporaryDirectory() as NSString).appendingPathComponent("nailgun-core-\(UUID().uuidString)")
    try FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)
    // `resolvingSymlinksInPath` drops `/private` from `/private/var`, which git keeps.
    path = URL(fileURLWithPath: base).resolvingSymlinksInPath().path.replacingOccurrences(
      of: "^/var/", with: "/private/var/", options: .regularExpression)
  }

  deinit {
    try? FileManager.default.removeItem(atPath: path)
  }

  /// Creates the directory `relative` and returns its path.
  @discardableResult
  func directory(_ relative: String) throws -> String {
    let full = path + "/" + relative
    try FileManager.default.createDirectory(atPath: full, withIntermediateDirectories: true)
    return full
  }

  /// Writes `content` to `relative` and returns its path.
  @discardableResult
  func file(_ relative: String, _ content: String) throws -> String {
    let full = path + "/" + relative
    try FileManager.default.createDirectory(
      atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try content.write(toFile: full, atomically: true, encoding: .utf8)
    return full
  }

  /// Links `relative` to `destination`.
  func link(_ relative: String, to destination: String) throws {
    try FileManager.default.createSymbolicLink(atPath: path + "/" + relative, withDestinationPath: destination)
  }
}

@Suite struct SpaceStoreTests {
  @Test func listsTheMostRecentFirstAndUndatedLast() throws {
    let temp = try TemporaryDirectory()
    for name in ["catchall", "20261201-a", "20261205-b", "dotfiles", ".archive/20261101-old"] {
      try temp.directory("spaces/" + name)
    }
    let directories = SpaceStore(root: temp.path + "/spaces").list().map(\.directory)
    #expect(directories == ["20261205-b", "20261201-a", "catchall", "dotfiles"])
  }

  @Test func listsTheArchive() throws {
    let temp = try TemporaryDirectory()
    try temp.directory("spaces/.archive/20261101-old")
    #expect(SpaceStore(root: temp.path + "/spaces").list(archived: true).map(\.directory) == ["20261101-old"])
  }

  @Test func showsTheNameElseTheUndatedDirectory() throws {
    let temp = try TemporaryDirectory()
    try temp.directory("spaces/20261205-PLT-1-x")
    try temp.file("spaces/20261201-y/space.yaml", "name: Why\n")
    let names = SpaceStore(root: temp.path + "/spaces").list().map(\.displayName)
    #expect(names == ["PLT-1-x", "Why"])
  }

  @Test func renamesTheSpaceInItsConfig() throws {
    let temp = try TemporaryDirectory()
    try temp.file("spaces/20261201-y/space.yaml", "name: Why\ntasks: []\n")
    let store = SpaceStore(root: temp.path + "/spaces")
    let renamed = try store.rename(store.load(temp.path + "/spaces/20261201-y"), to: "Because")
    #expect(renamed.displayName == "Because")
    #expect(try String(contentsOfFile: renamed.configPath, encoding: .utf8).contains("tasks: []"))
  }

  @Test func whichTakesTheDeepestSpace() throws {
    let temp = try TemporaryDirectory()
    try temp.file("spaces/dotfiles/space.yaml", "root: \(temp.path)\n")
    let space = try temp.directory("spaces/20261205-a/api-PLT-1")
    let matches = SpaceStore(root: temp.path + "/spaces").which(space + "/main.go")
    #expect(matches.map(\.space.directory) == ["20261205-a"])
  }

  @Test func whichMatchesAmongTheSpacesGiven() throws {
    let temp = try TemporaryDirectory()
    let space = try temp.directory("spaces/20261205-a/api-PLT-1")
    let store = SpaceStore(root: temp.path + "/spaces")
    #expect(store.which(space + "/main.go", among: []).isEmpty)
  }

  @Test func whichFallsBackToARoot() throws {
    let temp = try TemporaryDirectory()
    try temp.file("spaces/dotfiles/space.yaml", "root: \(temp.path)\n")
    let matches = SpaceStore(root: temp.path + "/spaces").which(temp.path + "/notes/x.md")
    #expect(matches.map(\.path) == [temp.path + "/spaces/dotfiles/notes/x.md"])
  }

  @Test func whichCanLeaveOutAHomeRoot() throws {
    let temp = try TemporaryDirectory()
    try temp.file("spaces/dotfiles/space.yaml", "root: \"~\"\n")
    let store = SpaceStore(root: temp.path + "/spaces")
    let repository = Paths.expand("~/src/github.com/org/x")
    #expect(store.which(repository).map(\.space.directory) == ["dotfiles"])
    #expect(store.which(repository, homeRoot: false).isEmpty)
  }

  @Test func whichCanLeaveOutAHomeSymlink() throws {
    let temp = try TemporaryDirectory()
    try temp.directory("spaces/20261206-scratch/contexts")
    try temp.link("spaces/20261206-scratch/contexts/jm", to: Paths.expand("~"))
    let store = SpaceStore(root: temp.path + "/spaces")
    let repository = Paths.expand("~/src/github.com/org/x")
    #expect(store.which(repository).map(\.space.directory) == ["20261206-scratch"])
    #expect(store.which(repository, homeRoot: false).isEmpty)
  }

  @Test func holdingTakesTheOneSpace() throws {
    let temp = try TemporaryDirectory()
    let space = try temp.directory("spaces/20261205-a/api-PLT-1")
    #expect(SpaceStore(root: temp.path + "/spaces").holding(space + "/main.go")?.directory == "20261205-a")
  }

  @Test func holdingLeavesOutAHomeRoot() throws {
    let temp = try TemporaryDirectory()
    try temp.file("spaces/dotfiles/space.yaml", "root: \"~\"\n")
    let store = SpaceStore(root: temp.path + "/spaces")
    #expect(store.holding(Paths.expand("~/src/github.com/org/x")) == nil)
  }

  @Test func whichMapsARealPathThroughAContextLink() throws {
    let temp = try TemporaryDirectory()
    let repository = try temp.directory("src/org/infra")
    try temp.directory("spaces/20261205-a/contexts")
    try temp.link("spaces/20261205-a/contexts/infra", to: repository)
    let matches = SpaceStore(root: temp.path + "/spaces").which(repository + "/x.go")
    #expect(matches.map(\.path) == [temp.path + "/spaces/20261205-a/contexts/infra/x.go"])
  }

  @Test func whichIgnoresATopLevelSymlink() throws {
    let temp = try TemporaryDirectory()
    let repository = try temp.directory("src/org/infra")
    try temp.directory("spaces/20261205-a")
    try temp.link("spaces/20261205-a/infra", to: repository)
    #expect(SpaceStore(root: temp.path + "/spaces").which(repository + "/x.go").isEmpty)
  }

  @Test func loadCheckedFailsOnASymlinkedRepository() throws {
    let temp = try TemporaryDirectory()
    let path = try temp.directory("spaces/20261205-a")
    try temp.file(
      "spaces/20261205-a/space.yaml", "repositories:\n  - path: infra\n    repository: org/infra\n    kind: symlink\n")
    #expect(throws: SpaceStore.Failure.self) {
      try SpaceStore(root: temp.path + "/spaces").loadChecked(path)
    }
  }

  @Test func directoriesOfASpaceAreItsDirectoryRootAndLinkTargets() throws {
    let temp = try TemporaryDirectory()
    let repository = try temp.directory("src/org/infra")
    let path = try temp.directory("spaces/20261205-a")
    try temp.directory("spaces/20261205-a/contexts")
    try temp.link("spaces/20261205-a/contexts/infra", to: repository)
    try "root: \"~\"\n".write(toFile: path + "/space.yaml", atomically: true, encoding: .utf8)
    let store = SpaceStore(root: temp.path + "/spaces")
    let space = store.load(path)
    #expect(store.directories(of: space, homeRoot: false) == [path, repository])
    #expect(store.directories(of: space) == [path, Paths.expand("~"), repository])
  }

  @Test func whichReturnsEverySpaceLinkingARepo() throws {
    let temp = try TemporaryDirectory()
    let repository = try temp.directory("src/org/infra")
    for space in ["20261205-a", "20261204-b"] {
      try temp.directory("spaces/\(space)/contexts")
      try temp.link("spaces/\(space)/contexts/infra", to: repository)
    }
    let matches = SpaceStore(root: temp.path + "/spaces").which(repository)
    #expect(Set(matches.map(\.space.directory)) == ["20261205-a", "20261204-b"])
  }

  @Test func whichSkipsTheArchive() throws {
    let temp = try TemporaryDirectory()
    let archived = try temp.directory("spaces/.archive/20261101-old")
    #expect(SpaceStore(root: temp.path + "/spaces").which(archived).isEmpty)
  }

  @Test func findsBySpaceNameWithoutTheDate() throws {
    let temp = try TemporaryDirectory()
    try temp.directory("spaces/20261205-thing")
    #expect(SpaceStore(root: temp.path + "/spaces").find("thing")?.directory == "20261205-thing")
  }

  @Test func findsByTheNameOfItsSpaceYAML() throws {
    let temp = try TemporaryDirectory()
    let directory = try temp.directory("spaces/20261205-thing")
    try "name: PLT-1-renamed\n".write(toFile: directory + "/space.yaml", atomically: true, encoding: .utf8)
    #expect(SpaceStore(root: temp.path + "/spaces").find("PLT-1-renamed")?.directory == "20261205-thing")
  }

  @Test func normalizesLexicallyKeepingPrivate() {
    #expect(SpaceStore.normalize("/private/var//a/./b/../c/") == "/private/var/a/c")
  }

  @Test func lockIsReleasedAfterwards() throws {
    let temp = try TemporaryDirectory()
    try SpaceLock.with(space: temp.path) {}
    #expect(!FileManager.default.fileExists(atPath: temp.path + "/" + SpaceLock.file))
  }

  @Test func heldLockTimesOut() throws {
    let temp = try TemporaryDirectory()
    try temp.file(SpaceLock.file, "")
    #expect(throws: SpaceStore.Failure.self) {
      try SpaceLock.with(space: temp.path, timeout: 0.1) {}
    }
  }
}

@Suite struct SpaceStartTests {
  @Test func startsATaskSpaceAtItsRoot() {
    let space = Space(path: "/spaces/20261205-PLT-1-fix", config: SpaceConfig())
    #expect(space.start == "/spaces/20261205-PLT-1-fix")
  }

  @Test func startsASpaceWithOneRepositoryInIt() {
    var config = SpaceConfig()
    config.repositories = [SpaceRepository(path: "api", repository: "org/api")]
    let space = Space(path: "/spaces/20261205-PLT-1-fix", config: config)
    #expect(space.start == "/spaces/20261205-PLT-1-fix/api")
  }

  @Test func startsASpaceWithSeveralRepositoriesAtItsRoot() {
    var config = SpaceConfig()
    config.repositories = [
      SpaceRepository(path: "api", repository: "org/api"), SpaceRepository(path: "web", repository: "org/web"),
    ]
    let space = Space(path: "/spaces/20261205-PLT-1-fix", config: config)
    #expect(space.start == space.path)
  }

  @Test func startsAReviewSpaceWithoutItsWorktreeAtItsRoot() {
    var config = SpaceConfig()
    config.prs = [SpacePullRequest(url: "https://github.com/org/api/pull/7", state: "open")]
    let space = Space(path: "/spaces/20261205-review-api-7-fix", config: config)
    #expect(space.start == space.path)
  }
}

@Suite struct WorktreeNameTests {
  @Test func namesAfterTheRepositoryAndTheTicket() {
    let name = WorktreeName.directory(repository: "org/infra", branch: "feat/PLT-1/fix-it", orgPrefix: false, taken: [])
    #expect(name == "infra-plt-1")
  }

  @Test func addsAWordOfTheBranchAtATimeWhenTaken() {
    let name = WorktreeName.directory(
      repository: "org/infra", branch: "feat/PLT-1/fix-login-redirect", orgPrefix: false,
      taken: ["infra-plt-1", "infra-plt-1-fix"])
    #expect(name == "infra-plt-1-fix-login")
  }

  @Test func namesAfterTwoWordsOfABranchWithoutTicket() {
    let name = WorktreeName.directory(
      repository: "org/devtools", branch: "fix/no-jira-ticket/prevent-failure-background-browser-tab", orgPrefix: false,
      taken: [])
    #expect(name == "devtools-prevent-failure")
  }

  @Test func prefixesTheOrg() {
    let name = WorktreeName.directory(repository: "org/infra", branch: "feat/PLT-1/fix", orgPrefix: true, taken: [])
    #expect(name == "org-infra-plt-1")
  }

  @Test func numbersWhenEveryNameIsTaken() {
    let name = WorktreeName.directory(
      repository: "org/infra", branch: "feat/PLT-1/x", orgPrefix: false,
      taken: ["infra-plt-1", "infra-plt-1-x", "infra-plt-1-x-2"])
    #expect(name == "infra-plt-1-x-3")
  }
}

@Suite struct EnsureUndatedTests {
  @Test func createsADotfilesSpaceStandingForHomeOnce() throws {
    let temp = try TemporaryDirectory()
    let store = SpaceStore(root: temp.path + "/spaces")
    let space = try store.ensureUndated("dotfiles", root: "~")
    #expect(space.root == Paths.expand("~"))
    try "root: \"~\"\nname: mine\n".write(toFile: space.configPath, atomically: true, encoding: .utf8)
    #expect(try store.ensureUndated("dotfiles").config.name == "mine")
  }

  @Test func refusesADatedName() throws {
    let temp = try TemporaryDirectory()
    #expect(throws: SpaceStore.Failure.self) {
      try SpaceStore(root: temp.path).ensureUndated("20261205-x")
    }
  }
}
