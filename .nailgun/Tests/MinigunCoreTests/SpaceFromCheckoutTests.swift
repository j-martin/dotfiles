import Foundation
import Testing

@testable import MinigunCore

@Suite struct SpaceFromCheckoutTests {
  let date = Date(timeIntervalSince1970: 1_796_000_000)

  private func onBranch(_ branch: String, _ repo: LocalRepo) throws -> SpaceCheckout {
    try SpaceGit.git(["switch", "--quiet", "--create", branch], in: repo.path)
    return try #require(SpaceFromCheckout.checkout(at: repo.path, clones: [repo]))
  }

  @Test func namesTheSpaceAfterTheBranchWithoutItsType() {
    #expect(SpaceFromCheckout.suggestedName(branch: "feat/plt-12/fix-login") == "PLT-12 fix login")
  }

  @Test func keepsABranchWithoutTypeWhole() {
    #expect(SpaceFromCheckout.suggestedName(branch: "jm/fix_login") == "jm fix login")
  }

  @Test func theDefaultBranchIsOriginsElseMainOrMaster() {
    #expect(SpaceFromCheckout.isDefault("master", defaultBranch: nil))
    #expect(!SpaceFromCheckout.isDefault("main", defaultBranch: "develop"))
  }

  @Test func aCheckoutOnTheDefaultBranchIsNotOffered() throws {
    let workspace = try Workspace()
    let infra = try workspace.repo("org/infra")
    #expect(SpaceFromCheckout.checkout(at: infra.path, clones: [infra]) == nil)
  }

  @Test func findsTheCheckoutOfASubfolder() throws {
    let workspace = try Workspace()
    let infra = try workspace.repo("org/infra")
    try SpaceGit.git(["switch", "--quiet", "--create", "feat/x"], in: infra.path)
    let folder = try workspace.temp.folder("src/github.com/org/infra/docs")
    #expect(
      SpaceFromCheckout.checkout(at: folder, clones: [infra])
        == SpaceCheckout(folder: infra.path, repo: infra, branch: "feat/x"))
  }

  @Test func movesTheBranchToAWorktreeOfTheSpace() throws {
    let workspace = try Workspace()
    let infra = try workspace.repo("org/infra")
    let checkout = try onBranch("feat/PLT-1/fix-login", infra)
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "PLT-1 fix login", from: checkout, date: date)
    #expect(space.config.repos.map(\.branch) == ["feat/PLT-1/fix-login"])
  }

  @Test func detachesTheCheckout() throws {
    let workspace = try Workspace()
    let infra = try workspace.repo("org/infra")
    let checkout = try onBranch("feat/x", infra)
    _ = try workspace.actions(ScriptedPrompter()).create(typed: "x", from: checkout, date: date)
    #expect(SpaceGit.branch(at: infra.path) == nil)
  }

  @Test func movesTheUncommittedChangesAlong() throws {
    let workspace = try Workspace()
    let infra = try workspace.repo("org/infra")
    let checkout = try onBranch("feat/x", infra)
    try workspace.temp.file("src/github.com/org/infra/notes.md", "wip")
    let prompter = ScriptedPrompter()
    prompter.picks = [[0]]
    let space = try workspace.actions(prompter).create(typed: "x", from: checkout, date: date)
    let folder = space.path + "/" + (space.config.repos.first?.path ?? "")
    #expect(FileManager.default.fileExists(atPath: folder + "/notes.md"))
  }

  @Test func linksADirtyCheckoutWhenAsked() throws {
    let workspace = try Workspace()
    let infra = try workspace.repo("org/infra")
    let checkout = try onBranch("feat/x", infra)
    try workspace.temp.file("src/github.com/org/infra/notes.md", "wip")
    let prompter = ScriptedPrompter()
    prompter.picks = [[1]]
    let space = try workspace.actions(prompter).create(typed: "x", from: checkout, date: date)
    #expect(space.config.repos.map(\.kind) == [.symlink])
  }

  @Test func cancellingLeavesADirtyCheckoutOnItsBranch() throws {
    let workspace = try Workspace()
    let infra = try workspace.repo("org/infra")
    let checkout = try onBranch("feat/x", infra)
    try workspace.temp.file("src/github.com/org/infra/notes.md", "wip")
    let prompter = ScriptedPrompter()
    prompter.picks = [[2]]
    _ = try? workspace.actions(prompter).create(typed: "x", from: checkout, date: date)
    #expect(SpaceGit.branch(at: infra.path) == "feat/x")
  }

  @Test func aFailedCreatePutsTheCheckoutBack() throws {
    let workspace = try Workspace()
    let infra = try workspace.repo("org/infra")
    let checkout = try onBranch("feat/x", infra)
    try workspace.temp.folder("spaces/" + SpaceName.folder(name: "x", date: date))
    _ = try? workspace.actions(ScriptedPrompter()).create(typed: "x", from: checkout, date: date)
    #expect(SpaceGit.branch(at: infra.path) == "feat/x")
  }
}
