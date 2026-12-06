import Foundation

/// What a space deleted without `space rm` leaves behind: its finished `hc` terminals, its Herdr space, and its
/// worktrees still registered in their main checkouts.
public struct SpaceOrphans: Equatable, Sendable {
  /// A terminal as `hc ls --all` lists it.
  public struct Terminal: Equatable, Sendable {
    public var address: String
    public var finished: Bool
    public var busy: Bool
    public var cwd: String
    /// Its `jm.space` label, empty without one.
    public var label: String

    /// Returns a terminal.
    public init(address: String, finished: Bool = false, busy: Bool = false, cwd: String = "", label: String = "") {
      self.address = address
      self.finished = finished
      self.busy = busy
      self.cwd = cwd
      self.label = label
    }
  }

  /// The ids of the Herdr spaces of deleted spaces.
  public var herdrSpaces: [String]
  /// The finished terminals of deleted spaces.
  public var terminals: [String]

  /// Returns orphans.
  public init(herdrSpaces: [String] = [], terminals: [String] = []) {
    self.herdrSpaces = herdrSpaces
    self.terminals = terminals
  }

  /// Returns whether `path` is in a space folder of `root` that no longer exists, `.archive` excluded.
  static func isGone(_ path: String, root: String, exists: (String) -> Bool) -> Bool {
    guard path.hasPrefix(root + "/") else {
      return false
    }
    guard let folder = path.dropFirst(root.count + 1).split(separator: "/").first, folder != ".archive" else {
      return false
    }
    return !exists(root + "/" + folder)
  }

  /// Returns the orphans of the spaces of `root` deleted without `space rm`: the finished terminals labeled with or
  /// working in a space folder that is gone, and the Herdr spaces of this machine made in such a folder that are
  /// named after no space and hold no terminal of a space or busy.
  public static func find(
    root: String, spaces: [Space], window: HerdrWindow, terminals: [Terminal], exists: (String) -> Bool
  ) -> SpaceOrphans {
    func gone(_ path: String) -> Bool {
      return isGone(path, root: root, exists: exists)
    }
    let byAddress = Dictionary(terminals.map { ($0.address, $0) }, uniquingKeysWith: { first, _ in first })
    let names = Set(spaces.map(\.displayName))
    let finished = terminals.filter { terminal in
      terminal.finished && (gone(terminal.label) || (terminal.label.isEmpty && gone(terminal.cwd)))
    }
    let herdrSpaces = window.spaces.filter { herdrSpace in
      guard herdrSpace.machine == nil, let folder = herdrSpace.folder, gone(folder), !names.contains(herdrSpace.name)
      else {
        return false
      }
      return herdrSpace.tabs.flatMap(\.terminals).allSatisfy { shown in
        guard let terminal = byAddress[shown.terminal] else {
          return true
        }
        let inSpace = [terminal.label, terminal.cwd].contains { $0.hasPrefix(root + "/") && !gone($0) }
        return !terminal.busy && !inSpace
      }
    }
    return SpaceOrphans(herdrSpaces: herdrSpaces.map(\.id), terminals: finished.map(\.address))
  }

  /// Returns the worktrees `git worktree list --porcelain` lists in `listing` that were in a space folder of `root`
  /// that is gone.
  public static func worktrees(in listing: String, root: String, exists: (String) -> Bool) -> [String] {
    return listing.components(separatedBy: "\n\n").compactMap { block in
      let lines = block.split(separator: "\n").map(String.init)
      guard let first = lines.first, first.hasPrefix("worktree ") else {
        return nil
      }
      let path = String(first.dropFirst("worktree ".count))
      return isGone(path, root: root, exists: exists) ? path : nil
    }
  }
}

/// Removes the orphans of deleted spaces through `hc`, `herdr-app` and `git`, reporting each.
public struct SpaceOrphanRemoval {
  public var root: String
  public var checkouts: String
  public var report: (String) -> Void

  /// Returns the removal of the orphans of the spaces of `root`, whose repos are cloned in `checkouts`.
  public init(root: String, checkouts: String, report: @escaping (String) -> Void) {
    self.root = root
    self.checkouts = checkouts
    self.report = report
  }

  struct Listing: Decodable {
    struct Terminal: Decodable {
      var address: String
      var state: String?
      var status: String?
      var cwd: String?
      var labels: [String: String]?
    }

    var terminals: [Terminal]
  }

  /// Closes the Herdr spaces and removes the finished terminals of deleted spaces, then unregisters their worktrees.
  public func remove(spaces: [Space]) {
    let exists = { (path: String) in FileManager.default.fileExists(atPath: path) }
    removeWorktrees(exists: exists)
    guard Shell.which("hc") != nil,
      let data = try? Shell.run("hc", ["ls", "--all", "--json"]),
      let listing = try? JSONDecoder().decode(Listing.self, from: data)
    else {
      return
    }
    let terminals = listing.terminals.map {
      SpaceOrphans.Terminal(
        address: $0.address, finished: $0.state == "finished", busy: ["working", "blocked"].contains($0.status ?? ""),
        cwd: $0.cwd ?? "", label: $0.labels?["jm.space"] ?? "")
    }
    let window =
      Shell.which("herdr-app") == nil ? HerdrWindow(spaces: []) : (try? LiveHerdr().layout()) ?? HerdrWindow(spaces: [])
    let orphans = SpaceOrphans.find(root: root, spaces: spaces, window: window, terminals: terminals, exists: exists)
    for id in orphans.herdrSpaces {
      let name = window.spaces.first { $0.id == id }?.name ?? id
      let data = (try? JSONSerialization.data(withJSONObject: ["id": id, "confirmed": true])) ?? Data()
      if (try? Shell.run("herdr-app", ["do", "space.close", String(decoding: data, as: UTF8.self)])) != nil {
        report("Closed the Herdr space \(name), its space is gone")
      }
    }
    var removed = 0
    for address in orphans.terminals where (try? Shell.run("hc", ["rm", address])) != nil {
      removed += 1
    }
    if removed > 0 {
      report("Removed \(removed) finished terminals of gone spaces")
    }
  }

  private func removeWorktrees(exists: (String) -> Bool) {
    for repo in LocalRepos.list(checkouts: checkouts) {
      let listing = (try? SpaceGit.git(["worktree", "list", "--porcelain"], in: repo.path)) ?? ""
      for path in SpaceOrphans.worktrees(in: listing, root: root, exists: exists) {
        if (try? SpaceGit.git(["worktree", "remove", "--force", path], in: repo.path)) != nil {
          report("Unregistered the worktree \(Paths.abbreviate(path)) of \(repo.name), its space is gone")
        }
      }
    }
  }
}
