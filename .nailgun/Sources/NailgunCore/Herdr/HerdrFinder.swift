import CoreGraphics
import Foundation

/// An agent `focusNext` goes to.
public struct HerdrTarget: Equatable, Sendable {
  public var terminal: String
  /// Its own pane, or its parent's for a sub-agent without one.
  public var pane: String
  /// Set for a sub-agent without a pane, peeked over its parent's pane.
  public var parent: String?

  public init(terminal: String, pane: String, parent: String? = nil) {
    self.terminal = terminal
    self.pane = pane
    self.parent = parent
  }
}

/// A pane about a path.
public struct HerdrMatch: Equatable, Sendable {
  public var terminal: HerdrTerminal
  public var space: HerdrSpace
  public var tab: HerdrTab
  /// Folder of the terminal relating to the path.
  public var folder: String
}

/// Spaces whose tabs move into `into`.
public struct HerdrMerge: Equatable, Sendable {
  public var into: HerdrSpace
  public var from: [HerdrSpace]
}

/// What a window shows, to add after a prompt.
public struct HerdrPromptContext: Equatable, Sendable {
  public var title: String
  public var url: String?
  public var details: [String]

  public init(title: String, url: String? = nil, details: [String] = []) {
    self.title = title
    self.url = url
    self.details = details
  }
}

/// Pure logic of the Herdr module: finding panes and agents in the `herdr-app ls` layout.
public enum HerdrFinder {
  /// Returns whether the terminal runs an agent matching one of `patterns`.
  public static func isAgent(_ app: String?, patterns: [String]) -> Bool {
    let app = app ?? ""
    return patterns.contains { app.contains($0) }
  }

  /// Returns the agent of the shown tab focused last according to `focusedAt`, else its first agent, the terminals of
  /// `agents` being agents whatever their app, e.g. a Claude Code named after its version until prompted.
  public static func findAgent(
    _ layout: HerdrLayout?, focusedAt: [String: Int], patterns: [String], agents: Set<String> = []
  ) -> HerdrTerminal? {
    let tab = layout?.spaces.first(where: \.active)?.tabs.first(where: \.active)
    var found: HerdrTerminal?
    var foundAt = -1
    for terminal in tab?.terminals ?? [] {
      let at = focusedAt[terminal.terminal] ?? 0
      if (agents.contains(terminal.terminal) || isAgent(terminal.app, patterns: patterns)) && at > foundAt {
        found = terminal
        foundAt = at
      }
    }
    return found
  }

  /// Returns the terminal shown in the pane.
  public static func findPane(_ layout: HerdrLayout?, pane: String?) -> HerdrTerminal? {
    guard let pane else {
      return nil
    }
    return layout?.terminals.first { $0.pane == pane }
  }

  /// Returns the terminal at the address, e.g. `t4`.
  public static func findTerminal(_ layout: HerdrLayout?, address: String) -> HerdrTerminal? {
    return layout?.terminals.first { $0.terminal == address }
  }

  private static func cycle(_ layout: HerdrLayout?, focusedPane: String?, include: (HerdrTerminal) -> Bool)
    -> HerdrTerminal?
  {
    var waiting: [HerdrTerminal] = []
    var focusedIndex = 0
    for terminal in layout?.terminals ?? [] where terminal.pane != nil && include(terminal) {
      waiting.append(terminal)
      if terminal.pane == focusedPane {
        focusedIndex = waiting.count
      }
    }
    if waiting.isEmpty {
      return nil
    }
    return waiting[focusedIndex % waiting.count]
  }

  private static func needsYou(_ status: String?) -> Bool {
    return status == "blocked" || status == "error"
  }

  private static func waitingSubAgents(
    parent: String, pane: String, subAgents: [HcTerminal], panes: Set<String>, found: inout [HerdrTarget]
  ) {
    for sub in subAgents where sub.parent == parent && sub.state == "live" && !panes.contains(sub.address) {
      if needsYou(sub.status) {
        found.append(HerdrTarget(terminal: sub.address, pane: pane, parent: parent))
      }
      waitingSubAgents(parent: sub.address, pane: pane, subAgents: subAgents, panes: panes, found: &found)
    }
  }

  /// Returns the agent waiting for input (`blocked`) in any space that comes after the current one, wrapping around,
  /// so repeated calls cycle through them. Sub-agents without a pane needing you follow their parent, with its pane
  /// and their `parent`, to be peeked over it. The current one is `peeked` when it is a sub-agent of the focused
  /// pane, else the focused pane.
  public static func findWaiting(
    _ layout: HerdrLayout?, focusedPane: String?, subAgents: [HcTerminal]?, peeked: String?
  ) -> HerdrTarget? {
    let terminals = layout?.terminals ?? []
    let panes = Set(terminals.filter { $0.pane != nil }.map(\.terminal))
    var waiting: [HerdrTarget] = []
    for terminal in terminals {
      guard let pane = terminal.pane else {
        continue
      }
      if terminal.status == "blocked" {
        waiting.append(HerdrTarget(terminal: terminal.terminal, pane: pane))
      }
      waitingSubAgents(
        parent: terminal.terminal, pane: pane, subAgents: subAgents ?? [], panes: panes, found: &waiting)
    }
    if waiting.isEmpty {
      return nil
    }
    var currentIndex = 0
    for (offset, target) in waiting.enumerated() where target.pane == focusedPane {
      if target.terminal == peeked {
        currentIndex = offset + 1
        break
      } else if target.parent == nil && currentIndex == 0 {
        currentIndex = offset + 1
      }
    }
    return waiting[currentIndex % waiting.count]
  }

  /// Returns the agent that finished its turn and was not seen since (`done`, the blue dot) in any space that comes
  /// after the focused pane, wrapping around.
  public static func findDone(_ layout: HerdrLayout?, focusedPane: String?) -> HerdrTerminal? {
    return cycle(layout, focusedPane: focusedPane) { $0.status == "done" }
  }

  /// Returns the agent still running its turn (`working`) in any space that comes after the focused pane, wrapping
  /// around.
  public static func findWorking(_ layout: HerdrLayout?, focusedPane: String?) -> HerdrTerminal? {
    return cycle(layout, focusedPane: focusedPane) { $0.status == "working" }
  }

  /// Returns the agent after the focused one from the youngest to the oldest in every space, wrapping around, else
  /// the youngest. `createdAt` is when each terminal was created by address, missing ones count as oldest.
  public static func nextAgent(
    _ layout: HerdrLayout?, focusedPane: String?, createdAt: [String: Int], patterns: [String]
  ) -> HerdrTerminal? {
    var agents = (layout?.terminals ?? []).filter { $0.pane != nil && isAgent($0.app, patterns: patterns) }
    if agents.isEmpty {
      return nil
    }
    agents.sort { first, second in
      let firstAt = createdAt[first.terminal] ?? 0
      let secondAt = createdAt[second.terminal] ?? 0
      if firstAt != secondAt {
        return firstAt > secondAt
      }
      return first.terminal < second.terminal
    }
    let focusedIndex = agents.lastIndex { $0.pane == focusedPane }.map { $0 + 1 } ?? 0
    return agents[focusedIndex % agents.count]
  }

  /// Returns the spaces sharing a name on the same machine, e.g. two spaces Herdr named after where their first
  /// terminal is, to merge into the shown one of them, else the first.
  public static func duplicateSpaces(_ layout: HerdrLayout?) -> [HerdrMerge] {
    var groups: [String: [HerdrSpace]] = [:]
    var keys: [String] = []
    for space in layout?.spaces ?? [] {
      guard let name = space.name, !name.isEmpty else {
        continue
      }
      let key = (space.machine ?? "") + "\n" + name
      if groups[key] == nil {
        groups[key] = []
        keys.append(key)
      }
      groups[key]?.append(space)
    }
    var merges: [HerdrMerge] = []
    for key in keys {
      let spaces = groups[key] ?? []
      guard spaces.count > 1 else {
        continue
      }
      let intoIndex = spaces.firstIndex(where: \.active) ?? 0
      let from = spaces.enumerated().filter { $0.offset != intoIndex }.map(\.element)
      merges.append(HerdrMerge(into: spaces[intoIndex], from: from))
    }
    return merges
  }

  /// Returns how long ago a session started at `createdMs`, in its largest unit: `45s`, `12m`, `3h` or `2d`.
  public static func age(createdMs: Int, nowMs: Int) -> String {
    let seconds = max(0, (nowMs - createdMs) / 1000)
    if seconds < 60 {
      return "\(seconds)s"
    }
    if seconds < 3600 {
      return "\(seconds / 60)m"
    }
    if seconds < 86400 {
      return "\(seconds / 3600)h"
    }
    return "\(seconds / 86400)d"
  }

  /// Returns the `@` file reference for agents, relative to their folder when inside it, with `#L<line>` or
  /// `#L<line>-<endLine>`. Folders end with `/`, the agent folder itself is `./`.
  public static func reference(path: String, line: Int? = nil, endLine: Int? = nil, cwd: String? = nil) -> String {
    var file = path
    if let cwd, !cwd.isEmpty {
      let trimmed = cwd.hasSuffix("/") ? String(cwd.dropLast()) : cwd
      let prefix = trimmed + "/"
      if file.hasPrefix(prefix) {
        file = String(file.dropFirst(prefix.count))
        if file.isEmpty {
          file = "./"
        }
      }
    }
    var lines = ""
    if let line {
      lines = "#L\(line)"
      if let endLine, endLine > line {
        lines += "-\(endLine)"
      }
    }
    return "@" + file + lines
  }

  /// Orders the live `hc` agents: `preferred` (the agent of the shown Herdr tab focused last), then the one picked
  /// last, then the others as listed. Terminals not running an agent are left out. `hc ls` only names the agent once
  /// it reported a status, else it names the foreground process, e.g. `2.1.332` for a Claude Code not prompted yet,
  /// so `program` gives the command the terminal's foreground process was started with, to recognize those.
  public static func orderAgents(
    _ terminals: [HcTerminal], last: String?, preferred: String?, patterns: [String],
    program: ((String) -> String?)? = nil
  ) -> [HcTerminal] {
    let agents = terminals.filter { terminal in
      terminal.state == "live"
        && (isAgent(terminal.agent, patterns: patterns)
          || (program.map { isAgent($0(terminal.address), patterns: patterns) } ?? false))
    }
    func rank(_ terminal: HcTerminal) -> Int {
      return terminal.address == preferred ? 0 : terminal.address == last ? 1 : 2
    }
    return agents.enumerated().sorted { first, second in
      let firstRank = rank(first.element)
      let secondRank = rank(second.element)
      return firstRank != secondRank ? firstRank < secondRank : first.offset < second.offset
    }.map(\.element)
  }

  /// Whether nothing was typed besides the `reference` the prompt is about, e.g. `@file.swift#12`.
  public static func isBlank(prompt: String, reference: String) -> Bool {
    let typed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    return typed.isEmpty || typed == reference.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Replaces the leading `reference` of the prompt with `replacement`, e.g. relative to the folder of another agent.
  public static func rebase(prompt: String, reference: String, replacement: String) -> String {
    if prompt.hasPrefix(reference) {
      return replacement + prompt.dropFirst(reference.count)
    }
    return prompt
  }

  /// Returns the prompt followed by what the window shows, its title, URL and details, and the selection as a quote.
  public static func withContext(prompt: String, context: HerdrPromptContext?, selected: String?) -> String {
    var parts: [String] = []
    var typed = prompt
    while let last = typed.last, last.isWhitespace {
      typed.removeLast()
    }
    if !typed.isEmpty {
      parts.append(typed)
    }
    if let context {
      var lines = [context.title]
      if let url = context.url {
        lines.append(url)
      }
      lines += context.details
      parts.append(lines.joined(separator: "\n"))
    }
    if let selected, selected.contains(where: { !$0.isWhitespace }) {
      parts.append(Markdown.quote(dropLeadingBlankLines(selected)))
    }
    return parts.joined(separator: "\n\n")
  }

  private static func dropLeadingBlankLines(_ text: String) -> String {
    var lastNewline: String.Index?
    var index = text.startIndex
    while index < text.endIndex, text[index].isWhitespace {
      if text[index].isNewline {
        lastNewline = index
      }
      index = text.index(after: index)
    }
    guard let lastNewline else {
      return text
    }
    return String(text[text.index(after: lastNewline)...])
  }

  /// Returns whether the path is the folder or inside it.
  public static func isUnder(_ path: String?, folder: String?) -> Bool {
    guard let path, let folder, !folder.isEmpty else {
      return false
    }
    let prefix = trimTrailingSlashes(folder)
    let trimmed = trimTrailingSlashes(path)
    return trimmed == prefix || trimmed.hasPrefix(prefix + "/")
  }

  private static func trimTrailingSlashes(_ text: String) -> String {
    var result = text
    while result.hasSuffix("/") {
      result.removeLast()
    }
    return result
  }

  /// Returns the closest folder holding the path with a `.git`, its repo or worktree root.
  public static func repoRoot(of path: String, exists: (String) -> Bool) -> String? {
    var directory = trimTrailingSlashes(path)
    while !directory.isEmpty {
      if exists(directory + "/.git") {
        return directory
      }
      guard let slash = directory.lastIndex(of: "/") else {
        break
      }
      directory = String(directory[..<slash])
    }
    return nil
  }

  /// Returns whether an agent or space in the folder is about the path: inside its repo root, else holding the path.
  public static func relates(folder: String?, path: String?, root: String?) -> Bool {
    if let root {
      return isUnder(folder, folder: root)
    }
    return isUnder(path, folder: folder)
  }

  /// Returns the deepest of the folders relating to the path, see `relates`.
  public static func relatedFolder(_ folders: [String], path: String, root: String?) -> String? {
    var deepest: String?
    for folder in folders where relates(folder: folder, path: path, root: root) {
      if deepest == nil || folder.count > deepest!.count {
        deepest = folder
      }
    }
    return deepest
  }

  /// Returns the space a new agent about the path goes in, and its folder relating to the path. A space relates by
  /// its folder or the live folder of one of its terminals, Herdr names it after where its first terminal is. The
  /// shown space wins when it relates, else the one with the deepest related folder. Without a path, the shown space.
  /// `cwds` holds the live and start folders of each terminal by address.
  public static func findSpace(
    _ layout: HerdrLayout?, path: String?, root: String?, cwds: [String: [String]]?
  ) -> (space: HerdrSpace, folder: String?)? {
    let spaces = layout?.spaces ?? []
    guard let path else {
      return spaces.first(where: \.active).map { ($0, $0.folder) }
    }
    var found: (space: HerdrSpace, folder: String?)?
    for space in spaces {
      var folders: [String] = space.folder.map { [$0] } ?? []
      for terminal in space.tabs.flatMap(\.terminals) {
        folders += cwds?[terminal.terminal] ?? []
      }
      guard let deepest = relatedFolder(folders, path: path, root: root) else {
        continue
      }
      if space.active {
        return (space, deepest)
      }
      if found == nil || deepest.count > (found?.folder?.count ?? 0) {
        found = (space, deepest)
      }
    }
    return found
  }

  /// Returns the panes of all spaces and tabs about the path: the agents, then the other terminals, each in layout
  /// order. A terminal relates by its live folder or the one it started in, from `cwds` by address.
  public static func findRelated(
    _ layout: HerdrLayout?, path: String, root: String?, cwds: [String: [String]], patterns: [String]
  ) -> [HerdrMatch] {
    var agents: [HerdrMatch] = []
    var others: [HerdrMatch] = []
    for space in layout?.spaces ?? [] {
      for tab in space.tabs {
        for terminal in tab.terminals where terminal.pane != nil {
          guard let folder = relatedFolder(cwds[terminal.terminal] ?? [], path: path, root: root) else {
            continue
          }
          let match = HerdrMatch(terminal: terminal, space: space, tab: tab, folder: folder)
          if isAgent(terminal.app, patterns: patterns) {
            agents.append(match)
          } else {
            others.append(match)
          }
        }
      }
    }
    return agents + others
  }

  /// Returns `<space> - <branch> - <tab> - <pane>` for a picker row, without the branch when empty. The pane is its
  /// name, else the agent and its session summary, else `shell`.
  public static func paneLabel(_ match: HerdrMatch, branch: String?, summary: String?) -> String {
    var pane = match.terminal.name ?? ""
    if pane.isEmpty {
      pane = match.terminal.app ?? "shell"
      if let summary, !summary.isEmpty {
        pane += ": " + summary
      }
    }
    var parts = [match.space.name ?? match.space.folder ?? "?"]
    if let branch, !branch.isEmpty {
      parts.append(branch)
    }
    parts.append(match.tab.name ?? "?")
    parts.append(pane)
    return parts.joined(separator: " - ")
  }

  /// Returns the terminal of `pane` with its space and tab, the folder being the space's, else empty.
  public static func findPaneMatch(_ layout: HerdrLayout?, pane: String?) -> HerdrMatch? {
    guard let layout, let pane else {
      return nil
    }
    for space in layout.spaces {
      for tab in space.tabs {
        if let terminal = tab.terminals.first(where: { $0.pane == pane }) {
          return HerdrMatch(terminal: terminal, space: space, tab: tab, folder: space.folder ?? "")
        }
      }
    }
    return nil
  }

  /// Returns what the pane of `match` shows, e.g. for a reminder: its `paneLabel` as the title, then its working
  /// directory `cwd` and git `branch` when known.
  public static func paneContext(_ match: HerdrMatch, cwd: String?, branch: String?, summary: String?)
    -> HerdrPromptContext
  {
    var details: [String] = []
    if let cwd, !cwd.isEmpty {
      details.append("Folder: " + cwd)
    }
    if let branch, !branch.isEmpty {
      details.append("Branch: " + branch)
    }
    return HerdrPromptContext(
      title: "Herdr — " + paneLabel(match, branch: branch, summary: summary), details: details)
  }

  /// Returns the command starting the agent with the prompt as its first message, without it when blank.
  public static func agentArgv(_ agent: HerdrSettings.NewAgent, prompt: String) -> [String] {
    if prompt.contains(where: { !$0.isWhitespace }) {
      return agent.argv + [prompt]
    }
    return agent.argv
  }

  /// Returns the process owning the frontmost window at `point` of `windows`, front to back as
  /// `CGWindowListCopyWindowInfo` lists them, with the origin at the top left of the main screen. Windows below the
  /// normal level, e.g. the desktop, are skipped.
  public static func windowOwner(at point: CGPoint, in windows: [[String: Any]]) -> pid_t? {
    for window in windows {
      guard let layer = window[kCGWindowLayer as String] as? Int, layer >= 0,
        let bounds = window[kCGWindowBounds as String] as? [String: Any],
        let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary), rect.contains(point)
      else {
        continue
      }
      if let alpha = window[kCGWindowAlpha as String] as? Double, alpha == 0 {
        continue
      }
      return (window[kCGWindowOwnerPID as String] as? Int).map { pid_t($0) }
    }
    return nil
  }

  /// Returns whether a click has cmd as its only modifier.
  public static func isCmdClick(cmd: Bool, alt: Bool, shift: Bool, ctrl: Bool, fn: Bool) -> Bool {
    return cmd && !(alt || shift || ctrl || fn)
  }
}
