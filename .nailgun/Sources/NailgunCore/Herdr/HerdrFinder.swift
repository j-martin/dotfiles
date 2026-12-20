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
  /// Directory of the terminal relating to the path.
  public var directory: String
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

  /// Returns the `@` file reference for agents, relative to their directory when inside it, with `#L<line>` or
  /// `#L<line>-<endLine>`. Directories end with `/`, the agent directory itself is `./`.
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

  /// Replaces the leading `reference` of the prompt with `replacement`, e.g. relative to the directory of another agent.
  public static func rebase(prompt: String, reference: String, replacement: String) -> String {
    if prompt.hasPrefix(reference) {
      return replacement + prompt.dropFirst(reference.count)
    }
    return prompt
  }

  /// Returns the prompt followed by what the window shows, its title, URL and details, and the selection as a quote,
  /// as it is when not `quoted` (e.g. a clip that is itself the prompt).
  public static func withContext(prompt: String, context: HerdrPromptContext?, selected: String?, quoted: Bool = true)
    -> String
  {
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
      let text = dropLeadingBlankLines(selected)
      parts.append(quoted ? Markdown.quote(text) : text.trimmingCharacters(in: .whitespacesAndNewlines))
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

  /// Returns whether the path is the directory or inside it.
  public static func isUnder(_ path: String?, directory: String?) -> Bool {
    guard let path, let directory, !directory.isEmpty else {
      return false
    }
    let prefix = trimTrailingSlashes(directory)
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

  /// Returns the closest directory holding the path with a `.git`, its repository or worktree root.
  public static func repositoryRoot(of path: String, exists: (String) -> Bool) -> String? {
    return GitRepository.root(of: path, exists: exists)
  }

  /// Returns whether an agent or space in the directory is about the path: inside its repository root, else holding the path.
  public static func relates(directory: String?, path: String?, root: String?) -> Bool {
    if let root {
      return isUnder(directory, directory: root)
    }
    return isUnder(path, directory: directory)
  }

  /// Returns the deepest of the directories relating to the path, see `relates`.
  public static func relatedDirectory(_ directories: [String], path: String, root: String?) -> String? {
    var deepest: String?
    for directory in directories where relates(directory: directory, path: path, root: root) {
      if deepest == nil || directory.count > deepest!.count {
        deepest = directory
      }
    }
    return deepest
  }

  /// Returns the panes of all spaces and tabs about the path: the agents, then the other terminals, each in layout
  /// order. A terminal relates by its live directory or the one it started in, from `cwds` by address, or by being in
  /// the path's space `inSpace`, e.g. the agent at the space root about a file of one of its repositories.
  public static func findRelated(
    _ layout: HerdrLayout?, path: String, root: String?, cwds: [String: [String]], patterns: [String],
    inSpace: HerdrSpaceMatch? = nil
  ) -> [HerdrMatch] {
    var agents: [HerdrMatch] = []
    var others: [HerdrMatch] = []
    for space in layout?.spaces ?? [] {
      for tab in space.tabs {
        for terminal in tab.terminals where terminal.pane != nil {
          let directories = cwds[terminal.terminal] ?? []
          guard
            let directory = relatedDirectory(directories, path: path, root: root)
              ?? directories.first(where: { inSpace?.holds($0) == true })
          else {
            continue
          }
          let match = HerdrMatch(terminal: terminal, space: space, tab: tab, directory: directory)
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
    var parts = [match.space.name ?? match.space.directory ?? "?"]
    if let branch, !branch.isEmpty {
      parts.append(branch)
    }
    parts.append(match.tab.name ?? "?")
    parts.append(pane)
    return parts.joined(separator: " - ")
  }

  /// Returns the terminal of `pane` with its space and tab, the directory being the space's, else empty.
  public static func findPaneMatch(_ layout: HerdrLayout?, pane: String?) -> HerdrMatch? {
    guard let layout, let pane else {
      return nil
    }
    for space in layout.spaces {
      for tab in space.tabs {
        if let terminal = tab.terminals.first(where: { $0.pane == pane }) {
          return HerdrMatch(terminal: terminal, space: space, tab: tab, directory: space.directory ?? "")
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
      details.append("Directory: " + cwd)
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

  /// What to do about a cmd-click in Herdr, `elapsed` seconds after it, until `link.js` marks it handled.
  public enum CmdClickStep: Equatable {
    /// Check again later.
    case wait
    /// `link.js` handled it.
    case handled
    /// Another app came in front of Herdr, or over the click: leave it alone.
    case skip
    /// Nothing handled it: open the word under the pointer.
    case open
  }

  /// Returns the step for a cmd-click: handled once `link.js` marked it, skipped once Herdr is no longer frontmost or
  /// under the click (a link it opened came in front), else opened after `wait` seconds.
  public static func cmdClickStep(handled: Bool, herdrUnderClick: Bool, elapsed: Double, wait: Double)
    -> CmdClickStep
  {
    if handled {
      return .handled
    }
    if !herdrUnderClick {
      return .skip
    }
    return elapsed >= wait ? .open : .wait
  }

  /// Returns whether a click has cmd as its only modifier.
  public static func isCmdClick(cmd: Bool, alt: Bool, shift: Bool, ctrl: Bool, fn: Bool) -> Bool {
    return cmd && !(alt || shift || ctrl || fn)
  }
}
