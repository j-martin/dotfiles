import Foundation
import Testing

@testable import MinigunCore

@Suite struct SpaceBranchTests {
  let date = Date(timeIntervalSince1970: 1_796_000_000)

  private func space(_ workspace: Workspace, typed: String) throws -> Space {
    return try workspace.actions(ScriptedPrompter()).create(
      typed: typed, date: date, repos: [RepoRequest(repo: try workspace.repo("org/api"))], type: "feat")
  }

  @Test func namesTheBranchFromTheTemplateAndTheTicket() throws {
    let workspace = try Workspace()
    let space = try space(workspace, typed: "PLT-1 fix login")
    let prompter = ScriptedPrompter()
    prompter.picks = [[1]]
    let helper = SpaceBranch(actions: workspace.actions(prompter))
    let name = try helper.name(
      title: "PLT-1 Handle the expired token", at: space.path + "/api-feat-plt-1-fix-login", givenType: nil)
    #expect(name == "fix/PLT-1/handle-the-expired-token")
  }

  @Test func namesNothingWithoutATicket() throws {
    let workspace = try Workspace()
    let space = try space(workspace, typed: "thing")
    let helper = SpaceBranch(actions: workspace.actions(ScriptedPrompter()))
    #expect(try helper.name(title: "Fix", at: space.path + "/" + space.config.repos[0].path, givenType: nil) == nil)
  }

  @Test func namesNothingOutsideASpace() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/web")
    let helper = SpaceBranch(actions: workspace.actions(ScriptedPrompter()))
    #expect(try helper.name(title: "Fix", at: repo.path, givenType: "fix") == nil)
  }

  @Test func locatesTheWorktreeAndItsCheckout() throws {
    let workspace = try Workspace()
    let space = try space(workspace, typed: "PLT-1 fix login")
    let location = SpaceBranch(actions: workspace.actions(ScriptedPrompter())).locate(
      space.path + "/api-feat-plt-1-fix-login/src")
    #expect(location?.kind == .worktree)
    #expect(location?.repo.name == "org/api")
    #expect(location?.folder == space.path + "/api-feat-plt-1-fix-login")
  }

  @Test func addsAWorktreeBesideTheCurrentOne() throws {
    let workspace = try Workspace()
    let space = try space(workspace, typed: "PLT-1 fix login")
    let helper = SpaceBranch(actions: workspace.actions(ScriptedPrompter()))
    let folder = try helper.addWorktree(branch: "fix/PLT-1/handle-token", at: space.path + "/api-feat-plt-1-fix-login")
    #expect(folder == space.path + "/api-fix-plt-1-handle-token")
    #expect(SpaceGit.branch(at: folder) == "fix/PLT-1/handle-token")
    #expect(SpaceStore(root: workspace.settings.root).load(space.path).config.repos.count == 2)
  }

  @Test func refusesAMainCheckout() throws {
    let workspace = try Workspace()
    let repo = try workspace.repo("org/web")
    let helper = SpaceBranch(actions: workspace.actions(ScriptedPrompter()))
    #expect(throws: SpaceStore.Failure.self) { try helper.addWorktree(branch: "b", at: repo.path) }
  }
}
