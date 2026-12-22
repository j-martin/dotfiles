import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceBranchTests {
  let date = Date(timeIntervalSince1970: 1_796_000_000)

  private func space(_ workspace: Workspace, typed: String) throws -> Space {
    return try workspace.actions(ScriptedPrompter()).create(
      typed: typed, date: date, repositories: [RepositoryRequest(repository: try workspace.repository("org/api"))],
      type: "feat")
  }

  @Test func namesTheBranchFromTheTemplateAndTheTicket() throws {
    let workspace = try Workspace()
    let space = try space(workspace, typed: "PLT-1 fix login")
    let prompter = ScriptedPrompter()
    prompter.picks = [[1]]
    let helper = SpaceBranch(actions: workspace.actions(prompter))
    let name = try helper.name(
      title: "PLT-1 Handle the expired token", at: space.path + "/api-plt-1", givenType: nil)
    #expect(name == "fix/PLT-1/handle-the-expired-token")
  }

  @Test func namesNothingWithoutATicket() throws {
    let workspace = try Workspace()
    let space = try space(workspace, typed: "thing")
    let helper = SpaceBranch(actions: workspace.actions(ScriptedPrompter()))
    #expect(
      try helper.name(title: "Fix", at: space.path + "/" + space.config.repositories[0].path, givenType: nil) == nil)
  }

  @Test func namesNothingOutsideASpace() throws {
    let workspace = try Workspace()
    let repository = try workspace.repository("org/web")
    let helper = SpaceBranch(actions: workspace.actions(ScriptedPrompter()))
    #expect(try helper.name(title: "Fix", at: repository.path, givenType: "fix") == nil)
  }

  @Test func locatesTheWorktreeAndItsCheckout() throws {
    let workspace = try Workspace()
    let space = try space(workspace, typed: "PLT-1 fix login")
    let location = SpaceBranch(actions: workspace.actions(ScriptedPrompter())).locate(
      space.path + "/api-plt-1/src")
    #expect(location?.repository.name == "org/api")
    #expect(location?.directory == space.path + "/api-plt-1")
  }

  @Test func addsAWorktreeBesideTheCurrentOne() throws {
    let workspace = try Workspace()
    let space = try space(workspace, typed: "PLT-1 fix login")
    let helper = SpaceBranch(actions: workspace.actions(ScriptedPrompter()))
    let directory = try helper.addWorktree(branch: "fix/PLT-1/handle-token", at: space.path + "/api-plt-1")
    #expect(directory == space.path + "/api-plt-1-handle")
    #expect(SpaceGit.branch(at: directory) == "fix/PLT-1/handle-token")
    #expect(SpaceStore(root: workspace.settings.root).load(space.path).config.repositories.count == 2)
  }

  @Test func refusesAMainCheckout() throws {
    let workspace = try Workspace()
    let repository = try workspace.repository("org/web")
    let helper = SpaceBranch(actions: workspace.actions(ScriptedPrompter()))
    #expect(throws: SpaceStore.Failure.self) { try helper.addWorktree(branch: "b", at: repository.path) }
  }
}
