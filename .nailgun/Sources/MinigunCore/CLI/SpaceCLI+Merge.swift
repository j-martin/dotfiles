import Foundation

extension SpaceCLI {
  /// Runs `space merge [space]`: syncs the space (the current one by default), merges the open PRs picked (all but the
  /// drafts preselected) with `gh pr merge` and the repository's method (`SpaceMerge.plan`: now when ready, else `--auto`),
  /// then, once every PR is merged, asks to remove the space (offering Done for its tickets), else offers Done only.
  static func merge(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    return try merge(
      try givenOrCurrentSpace(arguments, settings: settings, prompter: prompter), settings: settings,
      prompter: prompter)
  }

  /// Merges the PRs of `space` then offers to remove it, see `merge(_:settings:prompter:)`; what `space rm` runs when
  /// asked to merge its open PRs first.
  static func merge(_ given: Space, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let store = SpaceStore(root: settings.root)
    let sync = networkSync(settings: settings, prompter: prompter)
    var space = try sync.sync(given, store: store)
    let open = space.config.prs.filter(SpaceMerge.isOpen)
    if !open.isEmpty {
      let picked = try prompter.pick(
        "Pull requests of \(space.displayName) to merge",
        items: open.map { ($0.title ?? $0.url) + ($0.state == "draft" ? " (draft)" : "") + "  " + $0.url },
        multiple: true, preselected: Set(open.indices.filter { open[$0].state != "draft" })
      ).map { open[$0] }
      guard !picked.isEmpty else {
        throw PromptCancelled("No pull request picked")
      }
      for pr in picked {
        mergeOne(pr.url)
      }
      space = try sync.sync(space, store: store)
    }
    guard SpaceMerge.allMerged(space.config.prs) else {
      printError(
        space.config.prs.isEmpty
          ? "\(space.displayName) has no pull request"
          : "Some PRs of \(space.displayName) are not merged yet: the sync reminds you to close its tickets once they are"
      )
      print(space.path)
      return 0
    }
    let removal = SpaceRemoval(
      actions: trackedActions(settings: settings, prompter: prompter), terminals: HerdrTerminals())
    if try prompter.confirm(
      "The PRs of \(space.displayName) are merged: remove it (offering Done for its tickets)?", default: true)
    {
      if let archived = try removal.remove(space) {
        print(archived)
      }
      return 0
    }
    try removal.offerDone(space)
    print(space.path)
    return 0
  }

  /// Merges the pull request at `url` as `SpaceMerge.plan` says, a failure only reported.
  static func mergeOne(_ url: String) {
    do {
      let state = try Shell.runJSON(
        SpaceMerge.PullRequestState.self, "gh", ["pr", "view", url, "--json", "state,isDraft,mergeStateStatus"])
      let methods = SpaceReview.reference(url).flatMap { reference in
        try? Shell.runJSON(
          SpaceMerge.Methods.self, "gh",
          [
            "repo", "view", "\(reference.owner)/\(reference.repository)", "--json",
            "squashMergeAllowed,mergeCommitAllowed,rebaseMergeAllowed",
          ])
      }
      switch SpaceMerge.plan(state, methods: methods) {
      case .merge(let flag):
        _ = try Shell.run("gh", ["pr", "merge", url, flag])
        printError("Merged \(url)")
      case .auto(let flag):
        _ = try Shell.run("gh", ["pr", "merge", url, flag, "--auto"])
        printError("\(url) merges once its checks and reviews pass (\(state.mergeStateStatus.lowercased()))")
      case .skip(let reason):
        printError("Skipped \(url): \(reason)")
      }
    } catch {
      printError("Could not merge \(url): \(error)")
    }
  }
}
