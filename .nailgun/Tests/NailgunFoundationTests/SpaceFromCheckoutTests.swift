import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceFromCheckoutTests {
  let date = Date(timeIntervalSince1970: 1_796_000_000)

  private func onBranch(_ branch: String, _ repository: LocalRepository) throws -> SpaceCheckout {
    try SpaceGit.git(["switch", "--quiet", "--create", branch], in: repository.path)
    return try #require(SpaceFromCheckout.checkout(at: repository.path, clones: [repository]))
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
    let infra = try workspace.repository("org/infra")
    #expect(SpaceFromCheckout.checkout(at: infra.path, clones: [infra]) == nil)
  }

  @Test func findsTheCheckoutOfASubdirectory() throws {
    let workspace = try Workspace()
    let infra = try workspace.repository("org/infra")
    try SpaceGit.git(["switch", "--quiet", "--create", "feat/x"], in: infra.path)
    let directory = try workspace.temp.directory("src/github.com/org/infra/docs")
    #expect(
      SpaceFromCheckout.checkout(at: directory, clones: [infra])
        == SpaceCheckout(directory: infra.path, repository: infra, branch: "feat/x"))
  }

  @Test func movesTheBranchToAWorktreeOfTheSpace() throws {
    let workspace = try Workspace()
    let infra = try workspace.repository("org/infra")
    let checkout = try onBranch("feat/PLT-1/fix-login", infra)
    let space = try workspace.actions(ScriptedPrompter()).create(typed: "PLT-1 fix login", from: checkout, date: date)
    #expect(space.config.repositories.map(\.branch) == ["feat/PLT-1/fix-login"])
  }

  @Test func detachesTheCheckout() throws {
    let workspace = try Workspace()
    let infra = try workspace.repository("org/infra")
    let checkout = try onBranch("feat/x", infra)
    _ = try workspace.actions(ScriptedPrompter()).create(typed: "x", from: checkout, date: date)
    #expect(SpaceGit.branch(at: infra.path) == nil)
  }

  @Test func movesTheUncommittedChangesAlong() throws {
    let workspace = try Workspace()
    let infra = try workspace.repository("org/infra")
    let checkout = try onBranch("feat/x", infra)
    try workspace.temp.file("src/github.com/org/infra/notes.md", "wip")
    let prompter = ScriptedPrompter()
    prompter.picks = [[0]]
    let space = try workspace.actions(prompter).create(typed: "x", from: checkout, date: date)
    let directory = space.path + "/" + (space.config.repositories.first?.path ?? "")
    #expect(FileManager.default.fileExists(atPath: directory + "/notes.md"))
  }

  @Test func cancellingLeavesADirtyCheckoutOnItsBranch() throws {
    let workspace = try Workspace()
    let infra = try workspace.repository("org/infra")
    let checkout = try onBranch("feat/x", infra)
    try workspace.temp.file("src/github.com/org/infra/notes.md", "wip")
    let prompter = ScriptedPrompter()
    prompter.picks = [[1]]
    _ = try? workspace.actions(prompter).create(typed: "x", from: checkout, date: date)
    #expect(SpaceGit.branch(at: infra.path) == "feat/x")
  }

  @Test func aFailedCreatePutsTheCheckoutBack() throws {
    let workspace = try Workspace()
    let infra = try workspace.repository("org/infra")
    let checkout = try onBranch("feat/x", infra)
    try workspace.temp.directory("spaces/" + SpaceName.directory(name: "x", date: date))
    _ = try? workspace.actions(ScriptedPrompter()).create(typed: "x", from: checkout, date: date)
    #expect(SpaceGit.branch(at: infra.path) == "feat/x")
  }
}
