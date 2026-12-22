import Testing

@testable import NailgunFoundation

@Suite struct GitRepositoryTests {
  @Test func readsTheBranchOfHEAD() {
    #expect(GitRepository.branch(head: "ref: refs/heads/feat/a-b\n") == "feat/a-b")
    #expect(GitRepository.branch(head: "4b825dc642cb6eb9a060e54bf8d69288fbee4904\n") == "")
  }

  @Test func followsTheGitFileOfAWorktree() {
    let files = ["/w/infra-x/.git": "gitdir: /src/infra/.git/worktrees/infra-x\n"]
    #expect(GitRepository.gitDirectory(root: "/w/infra-x", read: { files[$0] }) == "/src/infra/.git/worktrees/infra-x")
    #expect(GitRepository.gitDirectory(root: "/src/infra", read: { files[$0] }) == "/src/infra/.git")
    let relative = ["/r/sub/.git": "gitdir: ../.git/modules/sub"]
    #expect(GitRepository.gitDirectory(root: "/r/sub", read: { relative[$0] }) == "/r/sub/../.git/modules/sub")
  }

  @Test func readsTheBranchOfTheRepositoryHoldingAPath() {
    let files = [
      "/w/infra-x/.git": "gitdir: /src/infra/.git/worktrees/infra-x",
      "/src/infra/.git/worktrees/infra-x/HEAD": "ref: refs/heads/PLT-1\n",
    ]
    let exists: (String) -> Bool = { $0 == "/w/infra-x/.git" }
    #expect(GitRepository.branch(of: "/w/infra-x/tools/pu", exists: exists, read: { files[$0] }) == "PLT-1")
    #expect(GitRepository.branch(of: "/tmp", exists: exists, read: { files[$0] }) == "")
  }

  @Test func asksForTheBranchOfAReftableRepository() {
    let files = ["/src/infra/.git/HEAD": "ref: refs/heads/.invalid\n"]
    let branch = GitRepository.branch(
      of: "/src/infra/tools", exists: { $0 == "/src/infra/.git" }, read: { files[$0] },
      reftable: { $0 == "/src/infra" ? "PLT-1" : "" })
    #expect(branch == "PLT-1")
  }

  @Test func readsTheBranchOfARealReftableRepository() throws {
    let temp = try TemporaryDirectory()
    try Shell.run("git", ["init", "--quiet", "--ref-format=reftable", "--initial-branch=feat/x", temp.path])
    #expect(SpaceGit.branch(at: temp.path) == "feat/x")
  }
}

@Suite struct BranchCaseClashTests {
  @Test func clashesWithADirectoryDifferingByCase() {
    #expect(SpaceGit.caseClash("fix/plt-1/b", among: ["main", "fix/PLT-1/a"]) == "fix/PLT-1/a")
  }

  @Test func clashesWithANameDifferingByCase() {
    #expect(SpaceGit.caseClash("feat/Login", among: ["feat/login"]) == "feat/login")
  }

  @Test func doesNotClashWithASiblingOrItself() {
    #expect(SpaceGit.caseClash("fix/PLT-1/b", among: ["fix/PLT-1/a", "fix/PLT-1/b", "fix/plt-2/c"]) == nil)
  }
}

@Suite struct BranchRefConflictTests {
  @Test func conflictsWithABranchUnderIt() {
    #expect(SpaceGit.refConflict("feat/login", among: ["main", "feat/login/allow-x"]) == "feat/login/allow-x")
  }

  @Test func conflictsWithABranchAboveIt() {
    #expect(SpaceGit.refConflict("feat/login/x", among: ["feat/login"]) == "feat/login")
  }

  @Test func freesANameUnderABranchByJoiningItsParts() {
    #expect(SpaceGit.freeRefName("fix/a/b/c", conflict: "fix/a", among: ["fix/a"]) == "fix/a-b-c")
  }

  @Test func freesANameAboveABranchWithASuffix() {
    #expect(SpaceGit.freeRefName("feat/login", conflict: "feat/login/x", among: ["feat/login/x"]) == "feat/login-2")
  }

  @Test func doesNotConflictWithASiblingOrAPrefixOfItsName() {
    #expect(SpaceGit.refConflict("feat/login", among: ["feat/login-2", "feat/log", "feat/login"]) == nil)
  }
}

@Suite struct FreeBranchTests {
  @Test func skipsTheBranchesAboutToBeCheckedOut() throws {
    let temp = try TemporaryDirectory()
    #expect(SpaceGit.freeBranch("feat/a", in: temp.path, taken: ["feat/a", "feat/a-2"]) == "feat/a-3")
  }
}
