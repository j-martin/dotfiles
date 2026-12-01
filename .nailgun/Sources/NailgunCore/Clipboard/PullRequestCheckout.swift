import Foundation

/// Checks out a copied pull request in a new Herdr tab with the shell's `gco <url>`, which clones its repository under
/// `~/src/github.com/<owner>/<name>` when missing, like `_git_clone`.
public enum PullRequestCheckout {
  /// Returns the URL of the pull request, without the comment or the tab of a copied URL.
  public static func url(_ pullRequest: ClipPullRequest) -> String {
    return "https://github.com/\(pullRequest.repository)/pull/\(pullRequest.number)"
  }

  /// Returns the clone of the repository of the pull request under `home`, as `_git_clone` names it.
  public static func repositoryFolder(_ pullRequest: ClipPullRequest, home: String) -> String {
    return "\(home)/src/github.com/\(pullRequest.repository)"
  }

  /// Returns the folder the tab starts in: the clone when it exists, else `~/src`, where `gco` clones it.
  public static func startFolder(_ pullRequest: ClipPullRequest, home: String, exists: (String) -> Bool) -> String {
    let folder = repositoryFolder(pullRequest, home: home)
    return exists(folder) ? folder : "\(home)/src"
  }

  /// Returns the command of the tab: an interactive zsh running `gco <url>`, which checks out in this tab instead of
  /// opening another with `hrun`, then a zsh in the checkout. The URL is an argument, so it is never parsed as shell.
  public static func argv(_ pullRequest: ClipPullRequest) -> [String] {
    return [
      "/usr/bin/env", "__GIT_CHECKOUT_HERE=1", "__HOME_SYNC_QUIET=1", "/bin/zsh", "-ic",
      #"gco "$1"; unset __GIT_CHECKOUT_HERE; exec zsh -i"#, "zsh", url(pullRequest),
    ]
  }
}
