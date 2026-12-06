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

  /// What `hc get` tells of a terminal: `hc ls` leaves its labels out.
  struct Details: Decodable {
    var labels: [String: String]?
  }

  /// Closes the Herdr spaces and removes the finished terminals of deleted spaces, then unregisters their worktrees.
  public func remove(spaces: [Space]) {
    let exists = { (path: String) in FileManager.default.fileExists(atPath: path) }
    removeWorktrees(exists: exists)
    report("Looking for the Herdr spaces and terminals of gone spaces…")
    guard Shell.which("hc") != nil,
      let data = try? Shell.run("hc", ["ls", "--all", "--json"]),
      let listing = try? JSONDecoder().decode(Listing.self, from: data)
    else {
      return
    }
    let finished = listing.terminals.filter { $0.state == "finished" }.map(\.address)
    let labels = Concurrent.Locked([String: String]())
    Concurrent.perform(finished.count) { index in
      guard let data = try? Shell.run("hc", ["get", finished[index], "--json"]),
        let label = (try? JSONDecoder().decode(Details.self, from: data))?.labels?["jm.space"]
      else {
        return
      }
      labels.withLock { $0[finished[index]] = label }
    }
    let found = labels.withLock { $0 }
    let terminals = listing.terminals.map {
      SpaceOrphans.Terminal(
        address: $0.address, finished: $0.state == "finished", busy: ["working", "blocked"].contains($0.status ?? ""),
        cwd: $0.cwd ?? "", label: found[$0.address] ?? $0.labels?["jm.space"] ?? "")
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
    let removed = Concurrent.Locked(0)
    let addresses = orphans.terminals
    Concurrent.perform(addresses.count) { index in
      if (try? Shell.run("hc", ["rm", addresses[index]])) != nil {
        removed.withLock { $0 += 1 }
      }
    }
    if removed.withLock({ $0 }) > 0 {
      report("Removed \(removed.withLock { $0 }) finished terminals of gone spaces")
    }
  }

  /// Returns the worktrees registered in the repo at `path`, read from `.git/worktrees/*/gitdir` rather than by
  /// running `git` in each clone.
  static func registeredWorktrees(of path: String) -> [String] {
    let folder = path + "/.git/worktrees"
    return ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).compactMap { name in
      guard let gitdir = try? String(contentsOfFile: folder + "/" + name + "/gitdir", encoding: .utf8) else {
        return nil
      }
      let file = gitdir.trimmingCharacters(in: .whitespacesAndNewlines)
      return file.hasSuffix("/.git") ? String(file.dropLast("/.git".count)) : nil
    }
  }

  private func removeWorktrees(exists: (String) -> Bool) {
    let repos = LocalRepos.list(checkouts: checkouts)
    report("Looking for the worktrees of gone spaces in \(repos.count) clones…")
    let gone = repos.map { repo in
      Self.registeredWorktrees(of: repo.path).filter { SpaceOrphans.isGone($0, root: root, exists: exists) }
    }
    let removal = Concurrent.Shared(self)
    Concurrent.perform(repos.count) { index in
      for path in gone[index] {
        if (try? SpaceGit.git(["worktree", "remove", "--force", path], in: repos[index].path)) != nil {
          removal.value.report(
            "Unregistered the worktree \(Paths.abbreviate(path)) of \(repos[index].name), its space is gone")
        }
      }
    }
  }

}
