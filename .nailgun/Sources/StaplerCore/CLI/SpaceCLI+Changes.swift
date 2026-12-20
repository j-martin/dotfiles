import Foundation

extension SpaceCLI {
  /// Runs `space changes [space] [--space <space>] [--json] [--pick]`: prints the files changed in each repository of the
  /// space (`SpaceChanges`), committed on its branch or not, untracked ones included; `--pick` picks one and opens it
  /// with `nailgun open`.
  static func changes(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let space = try givenOrCurrentSpace(arguments, settings: settings, prompter: prompter)
    let changes = SpaceChanges.of(space)
    if arguments.flag("json") {
      printJSON(changes)
      return 0
    }
    guard arguments.flag("open") else {
      for change in changes {
        print(SpaceChanges.label(change))
      }
      return 0
    }
    guard !changes.isEmpty else {
      throw SpaceStore.Failure(description: "No changed files in the repositories of \(space.displayName)")
    }
    let index = try prompter.pickOne(
      "Changed file of \(space.displayName)", items: changes.map(SpaceChanges.label),
      details: SpaceCd.fileDetails(changes.map { .open($0.file) }))
    let file = changes[index].file
    try open(file: file, in: (file as NSString).deletingLastPathComponent)
    return 0
  }
}
