import Foundation

/// The folders `space cd` offers in a space: its root first, then each repo with its branch and the PR of that branch.
public enum SpaceCd {
  /// A folder to go to and its row in the picker.
  public struct Choice: Equatable, Sendable {
    public var label: String
    public var path: String
  }

  /// Returns the root of `space`, then its repos, each repo's branch read by `branch` (its folder given), else the one
  /// `space.yaml` recorded.
  public static func choices(in space: Space, branch: (String) -> String? = currentBranch) -> [Choice] {
    let root = Choice(label: "⏎ \(space.displayName) (the space root)", path: space.root)
    let repos = space.config.repos.map { repo in
      let path = space.path + "/" + repo.path
      let name = branch(path) ?? repo.branch
      var label = repo.path
      if let name {
        label += "  ⎇ " + name
      }
      if let pr = pullRequest(of: repo, branch: name, in: space.config.prs) {
        label += "  " + describe(pr)
      }
      return Choice(label: label, path: path)
    }
    return [root] + repos
  }

  /// Returns the PR of `repo` on `branch`, else its only PR when sync has not read its branch yet.
  static func pullRequest(of repo: SpaceRepo, branch: String?, in prs: [SpacePullRequest]) -> SpacePullRequest? {
    let name = (repo.repo as NSString).lastPathComponent.lowercased()
    let ofRepo = prs.filter { SpaceReview.reference($0.url)?.repo.lowercased() == name }
    if let branch, let match = ofRepo.first(where: { $0.branch == branch }) {
      return match
    }
    return ofRepo.count == 1 && ofRepo[0].branch == nil ? ofRepo[0] : nil
  }

  /// Returns e.g. `#12 open: Fix the login`.
  static func describe(_ pr: SpacePullRequest) -> String {
    var text = SpaceReview.reference(pr.url).map { "#\($0.number)" } ?? pr.url
    if let state = pr.state {
      text += " " + state
    }
    if let title = pr.title, !title.isEmpty {
      text += ": " + title
    }
    return text
  }

  /// Returns the branch checked out in `folder`, nil when detached or not a repo.
  public static func currentBranch(_ folder: String) -> String? {
    guard let name = try? SpaceGit.git(["branch", "--show-current"], in: folder), !name.isEmpty else {
      return nil
    }
    return name
  }
}
