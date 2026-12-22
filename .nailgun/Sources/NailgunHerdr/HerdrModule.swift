import AppKit
import NailgunCore
import NailgunFoundation
import NailgunKit

/// What a window shows as a file or directory to prompt an agent about.
private struct HerdrSource {
  var path: String
  var line: Int? = nil
  var endLine: Int? = nil
}

/// Where `sendFileReference` starts a new agent.
private enum HerdrNewTarget {
  /// At the root of the space of the file.
  case space(Space)
  /// In the shown Herdr space, by id, else a new one: nothing to prompt about is a file.
  case shown(String?)
  /// The repository of the file, if any, is in no space: asked.
  case stray(root: String?)
}

/// A row of the `sendFileReference` picker.
private struct HerdrChoice {
  var text: String
  var subText: String
  var address: String?
  var isNew: Bool
  /// The buffered prompts of an agent no longer running the row offers to resume or delete.
  var orphaned: HerdrPendingPrompts? = nil
  /// The name of the space of the agent, grouping it in the picker.
  var space: String? = nil
  /// Whether the row is the one of a space, above its agents.
  var isSpace = false
  /// Its place under its space, drawn with lines.
  var tree: TreeGuide? = nil
  /// Whether it is an agent of another machine while what is sent is a path of this Mac (see `HerdrRemote`).
  var localPathWarning = false
}

/// How a prompt reaches an agent picked in the `sendFileReference` picker.
/// Herdr: focuses its agents and panes, prompts agents about what the focused window shows, and
/// tracks the agent focused last while Herdr is frontmost.
package final class HerdrModule: Module {
  package static let name = "herdr"

  static let appName = "Herdr"
  package static let bundleID = "dev.herdr.app"
  private static let lastAgentKey = "herdr.lastAgent"
  /// Marks an agent holding buffered prompts in the `sendFileReference` picker, before their count.
  private static let bufferedMark = "📥"

  private let context: ModuleContext
  private let client: HerdrClient
  private let clickTap: HerdrClickTap
  private let queue = DispatchQueue(label: "nailgun.herdr")
  /// Shown while `sendFileReference` loads the agents, closed once its picker shows.
  private var loadingAlert: Alert?
  /// When `sendFileReference` started loading, to log how long its picker took to show.
  private var loadingSince = Date()
  private var settings = HerdrSettings.defaults
  private var focusedAt: [String: Int] = [:]
  /// Counts the calls of `previewFocus`, read and written on `queue` only.
  private var previewFocusCount = 0
  private var focusCount = 0
  private var lastPane: String?
  private var focusPause = AgentFocusPause()
  /// Whether focusing an agent pauses the media (`AgentFocusPauseSwitch`), read with the settings.
  private var focusPausesMedia = true
  private var pollTimer: Timer?
  private var pollInFlight = false
  private var peeked: HerdrTarget?
  private var frontmost = false

  package init(context: ModuleContext) {
    self.context = context
    let log = { (message: String, level: String) in
      context.log(message, level: level, logger: HerdrModule.name)
    }
    client = HerdrClient(log: log)
    clickTap = HerdrClickTap(log: log)
  }

  package func start() {
    loadSettings()
    context.settings.onChange { [weak self] in
      self?.loadSettings()
      if self?.frontmost == true {
        self?.poll(true)
      }
    }
    context.automation.register("herdr.focusNext") { [weak self] _ in self?.focusNext() }
    context.automation.register("herdr.toggleAgentFocusPause") { [weak self] _ in self?.toggleAgentFocusPause() }
    context.automation.register("herdr.focusSource") { [weak self] _ in self?.focusSource() }
    context.automation.register("herdr.sendFileReference") { [weak self] _ in self?.sendFileReference() }
    context.automation.register("herdr.sendToLastAgent") { [weak self] _ in
      self?.sendFileReference(toLastAgent: true)
    }
    context.automation.register("herdr.promptWith") { [weak self] arguments in
      let text = arguments.compactMap { argument -> String? in
        if case .string(let text) = argument {
          return text
        }
        return nil
      }
      self?.prompt(with: text.joined(separator: " "))
    }
    context.automation.register("herdr.promptWithImage") { [weak self] arguments in
      guard case .string(let path)? = arguments.first else {
        Alert.show("Herdr: no image to prompt with")
        return
      }
      self?.prompt(withImage: path)
    }
    context.contexts.register(bundleID: Self.bundleID) { [weak self] _, _, completion in
      guard let self else {
        completion(nil)
        return
      }
      self.focusedPaneContext(completion: completion)
    }
    context.appEvents.subscribe { [weak self] event, app in
      guard app.localizedName == Self.appName else {
        return
      }
      switch event {
      case .activated:
        self?.setFrontmost(true)
      case .deactivated, .terminated:
        self?.setFrontmost(false)
      default:
        break
      }
    }
    setFrontmost(NSWorkspace.shared.frontmostApplication?.localizedName == Self.appName)
  }

  private func loadSettings() {
    settings = context.settings.value("herdr", as: HerdrSettings.self) ?? .defaults
    focusPausesMedia = AgentFocusPauseSwitch().isEnabled(setting: settings.agentFocusPausesMedia)
  }

  /// Turns the pause of the media on focusing an agent off, resuming what it paused, or back on, kept across restarts.
  private func toggleAgentFocusPause() {
    focusPausesMedia.toggle()
    do {
      try AgentFocusPauseSwitch().set(enabled: focusPausesMedia)
    } catch {
      log("Could not keep whether focusing an agent pauses the media: \(error)", level: "error")
    }
    if !focusPausesMedia, focusPause.observe(herdrInFront: false, agentFocused: false) == .resume {
      context.automation.run(action: "media.resumeFocusPause")
    }
    focusPause = AgentFocusPause()
    let shortcut = context.automation.shortcut(forAction: "herdr.toggleAgentFocusPause")
    Alert.show(
      (focusPausesMedia ? "Focusing an agent pauses the media" : "Focusing an agent no longer pauses the media")
        + (shortcut.map { "\n\($0) turns it " + (focusPausesMedia ? "off" : "on") } ?? ""))
  }

  private func log(_ message: String, level: String = "info") {
    context.log(message, level: level, logger: Self.name)
  }

  private func herdrApp() -> NSRunningApplication? {
    return NSWorkspace.shared.runningApplications.first { $0.localizedName == Self.appName }
  }

  // MARK: Focus tracking

  private func setFrontmost(_ frontmost: Bool) {
    self.frontmost = frontmost
    if !frontmost {
      agentFocused(nil)
    }
    poll(frontmost)
    clickTap.setActive(frontmost)
  }

  private func poll(_ frontmost: Bool) {
    pollTimer?.invalidate()
    pollTimer = nil
    guard frontmost else {
      return
    }
    lastPane = nil
    recordFocus()
    let timer = Timer(timeInterval: settings.pollSeconds, repeats: true) { [weak self] _ in self?.recordFocus() }
    RunLoop.main.add(timer, forMode: .common)
    pollTimer = timer
  }

  /// Records the focused pane's terminal in `focusedAt` when it runs an agent, in the background, skipped while the
  /// previous check runs.
  private func recordFocus() {
    guard !pollInFlight else {
      return
    }
    pollInFlight = true
    let patterns = settings.agentPatterns
    let client = client
    DispatchQueue.global().async { [weak self] in
      let pane = client.status()?.focusedPane
      let focused = pane.flatMap { pane in client.layout()?.terminals.first { $0.pane == pane } }
      let isAgent = focused.map { focused in patterns.contains { (focused.app ?? "").contains($0) } } ?? false
      DispatchQueue.main.async {
        self?.pollInFlight = false
        guard let self, let pane, !pane.isEmpty, pane != self.lastPane else {
          return
        }
        self.lastPane = pane
        self.agentFocused(isAgent)
        if isAgent, let terminal = focused?.terminal, !terminal.isEmpty {
          self.focusCount += 1
          self.focusedAt[terminal] = self.focusCount
        }
      }
    }
  }

  /// Pauses the media as the focus lands on an agent, then resumes it once the focus leaves the agents (`AgentFocusPause`),
  /// unless turned off (`AgentFocusPauseSwitch`): `agent` tells whether the focused pane is an agent's, nil once Herdr is
  /// no longer in front.
  private func agentFocused(_ agent: Bool?) {
    guard focusPausesMedia else {
      return
    }
    switch focusPause.observe(herdrInFront: agent != nil, agentFocused: agent ?? false) {
    case .pause: context.automation.run(action: "media.pauseForFocus")
    case .resume: context.automation.run(action: "media.resumeFocusPause")
    case nil: break
    }
  }

  // MARK: focusNext

  /// Activates Herdr, launching it when needed, without changing its focused pane when it is not frontmost. When it
  /// is, focuses, in priority order, cycling within a level on each call and
  /// falling to the next one only when the current level has nothing else:
  /// 1. Needs you: agents of every space waiting for input (`blocked`), peeking at sub-agents without a pane that need
  ///    you (`blocked` or `error`) over their parent's.
  /// 2. Done: agents of every space done and not seen since (`done`, blue).
  /// 3. Working: agents of every space still running their turn (`working`).
  /// 4. The next agent of every space from the youngest to the oldest.
  private func focusNext() {
    guard let app = herdrApp(), NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
    else {
      AppSwitcher.launchOrCycleFocus(Self.appName)
      return
    }
    let previous = peeked
    let patterns = settings.agentPatterns
    queue.async { [self] in
      let target = nextTarget(peeked: previous, patterns: patterns)
      if let target {
        client.doCommand("pane.focus", flags: ["--pane", target.pane])
        if target.parent != nil {
          client.doCommand("terminal.peek", flags: ["--terminal", target.terminal])
        }
      }
      DispatchQueue.main.async { [self] in
        guard let target else {
          return
        }
        peeked = target.parent != nil ? target : nil
        app.activate()
      }
    }
  }

  private func nextTarget(peeked previous: HerdrTarget?, patterns: [String]) -> HerdrTarget? {
    let snapshot = client.snapshot()
    guard let layout = snapshot.layout else {
      return nil
    }
    let focusedPane = snapshot.status?.focusedPane
    let subAgents = snapshot.terminals
    let peekedTerminal = previous?.pane == focusedPane ? previous?.terminal : nil

    func current(_ shown: HerdrTarget) -> Bool {
      if shown.pane != focusedPane {
        return false
      }
      if shown.parent != nil {
        return shown.terminal == peekedTerminal
      }
      return peekedTerminal == nil
    }
    func asTarget(_ terminal: HerdrTerminal?) -> HerdrTarget? {
      return terminal.flatMap { found in found.pane.map { HerdrTarget(terminal: found.terminal, pane: $0) } }
    }

    var target = HerdrFinder.findWaiting(
      layout, focusedPane: focusedPane, subAgents: subAgents, peeked: peekedTerminal)
    if target.map(current) ?? true {
      target = asTarget(HerdrFinder.findDone(layout, focusedPane: focusedPane)) ?? target
    }
    if target.map(current) ?? true {
      target = asTarget(HerdrFinder.findWorking(layout, focusedPane: focusedPane)) ?? target
    }
    if target.map(current) ?? true {
      let created = client.createdTimes(layout, patterns: patterns)
      target = asTarget(
        HerdrFinder.nextAgent(layout, focusedPane: focusedPane, createdAt: created, patterns: patterns))
    }
    if let found = target, current(found) {
      return nil
    }
    return target
  }

  // MARK: What the focused window shows

  private func directory(_ path: String?) -> HerdrSource? {
    guard let path, !path.isEmpty else {
      return nil
    }
    return HerdrSource(path: path.hasSuffix("/") ? path : path + "/")
  }

  /// Calls `completion` on the main queue with what the focused window shows: the working directory of terminals and
  /// Finder, the active Obsidian note, or the file and selected lines of editors.
  private func source(of window: Window?, completion: @escaping (HerdrSource?, AppContext?) -> Void) {
    guard let window else {
      completion(nil, nil)
      return
    }
    switch NSRunningApplication(processIdentifier: window.pid)?.localizedName {
    case Self.appName:
      DispatchQueue.global(qos: .userInitiated).async { [self] in
        let found = directory(client.focusedCwd())
        DispatchQueue.main.async { completion(found, nil) }
      }
    case "Finder":
      DispatchQueue.global(qos: .userInitiated).async { [self] in
        let found = directory(try? AppsCommand.finderDirectory())
        DispatchQueue.main.async { completion(found, nil) }
      }
    case "Obsidian":
      DispatchQueue.global(qos: .userInitiated).async { [self] in
        let found = obsidianActiveFile()
        DispatchQueue.main.async { completion(found, nil) }
      }
    default:
      let shown = context.contexts.context(of: window)
      let found = shown?.path.map { HerdrSource(path: $0, line: shown?.line, endLine: shown?.endLine) }
      completion(found, shown)
    }
  }

  /// Returns the absolute path of the active Obsidian note, with the selected lines, or the cursor line.
  private func obsidianActiveFile() -> HerdrSource? {
    let code = """
      (() => {
        const f = app.workspace.getActiveFile();
        const e = app.workspace.activeEditor?.editor;
        return JSON.stringify(f && {
          path: app.vault.adapter.basePath + '/' + f.path,
          line: e ? e.getCursor('from').line + 1 : null,
          endLine: e ? e.getCursor('to').line + 1 : null,
        });
      })()
      """
    guard let output = client.run("obsidian", ["eval", "code=" + code]) else {
      return nil
    }
    let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.hasPrefix("=>") else {
      log("Failed to get the active file: \(trimmed)", level: "error")
      return nil
    }
    let json = trimmed.dropFirst(2).trimmingCharacters(in: .whitespaces)
    guard json != "null", let file = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
      let path = file["path"] as? String
    else {
      return nil
    }
    return HerdrSource(path: path, line: file["line"] as? Int, endLine: file["endLine"] as? Int)
  }

  private func repositoryRoot(of path: String) -> String? {
    return HerdrFinder.repositoryRoot(of: path) { FileManager.default.fileExists(atPath: $0) }
  }

  /// Calls `completion` on the main queue with what the focused pane shows: its space, tab and agent, working
  /// directory and git branch, nil when Herdr does not answer.
  private func focusedPaneContext(completion: @escaping (AppContext?) -> Void) {
    queue.async { [self] in
      var found: AppContext?
      if let pane = client.status()?.focusedPane, let match = HerdrFinder.findPaneMatch(client.layout(), pane: pane) {
        let cwd = client.details(match.terminal.terminal)?.liveCwd
        let shown = HerdrFinder.paneContext(
          match, cwd: cwd, branch: cwd.map { branch(of: $0) },
          summary: client.summaries()[match.terminal.terminal])
        found = AppContext(title: shown.title, url: shown.url, path: cwd, details: shown.details)
      }
      DispatchQueue.main.async { completion(found) }
    }
  }

  private func branch(of directory: String) -> String {
    return GitRepository.branch(
      of: directory, exists: { FileManager.default.fileExists(atPath: $0) },
      read: { try? String(contentsOfFile: $0, encoding: .utf8) }, reftable: GitRepository.currentBranch(root:))
  }

  private func focusPane(_ pane: String) {
    herdrApp()?.activate()
    queue.async { [self] in
      client.doCommand("pane.focus", flags: ["--pane", pane])
    }
  }

  // MARK: focusSource

  /// Shows the Herdr pane about what the focused window shows, e.g. the GoLand file: in its repository, else holding it, by
  /// the live or start directory of its terminal, or in its space of `~/src/spaces`, in any Herdr space and tab. A picker
  /// lists them, agents first, when several match. Without one, the Herdr space of its space, else just Herdr.
  private func focusSource() {
    source(of: Window.focused()) { [self] file, _ in
      guard let path = file?.path, path.hasPrefix("/") else {
        Alert.show("Herdr: no file or directory in the focused window")
        return
      }
      let app = herdrApp()
      let patterns = settings.agentPatterns
      queue.async { [self] in
        guard app != nil, let layout = client.layout() else {
          DispatchQueue.main.async { AppSwitcher.launchOrCycleFocus(Self.appName) }
          return
        }
        let root = repositoryRoot(of: path)
        let cwds = client.terminalDirectories(layout)
        let inSpace = HerdrSpaceFinder.find(path, store: Self.spaceStore(), layout: layout)
        let matches = HerdrFinder.findRelated(
          layout, path: path, root: root, cwds: cwds, patterns: patterns, inSpace: inSpace)
        switch matches.count {
        case 1:
          DispatchQueue.main.async { [self] in focusPane(matches[0].terminal.pane ?? "") }
        case 0:
          let space = inSpace?.herdr
          DispatchQueue.main.async { [self] in
            app?.activate()
            guard let id = space?.id else {
              Alert.show("Herdr: nothing about \(root ?? path)")
              return
            }
            queue.async { [self] in client.doCommand("space.select", flags: ["--id", id]) }
          }
        default:
          showPanes(matches, about: root ?? path)
        }
      }
    }
  }

  private func showPanes(_ matches: [HerdrMatch], about subject: String) {
    let described = client.summaries()
    var branches: [String: String] = [:]
    var rows: [PickerRow] = []
    for (index, match) in matches.enumerated() {
      if branches[match.directory] == nil {
        branches[match.directory] = branch(of: match.directory)
      }
      let terminal = match.terminal
      rows.append(
        PickerRow(
          text: HerdrFinder.paneLabel(match, branch: branches[match.directory], summary: described[terminal.terminal]),
          subText: "\(terminal.terminal) \(terminal.status ?? "")  \(match.directory)", id: index))
    }
    DispatchQueue.main.async { [self] in
      Picker.shared.show(
        PickerRequest(
          placeholder: "Herdr pane about \(subject)",
          rows: { query in rows.filter { FuzzyMatcher.matches($0.text + " " + ($0.subText ?? ""), query: query) }
          },
          onChoose: { [self] row, _ in
            if let row, let pane = matches[row.id].terminal.pane {
              focusPane(pane)
            }
          }))
    }
  }

  // MARK: sendFileReference

  /// Shows a picker to type the prompt in, about a reference to what the focused window shows: an `@` reference to the
  /// editor or Obsidian file and selected lines, or to the working directory of Herdr and Finder. Other apps,
  /// e.g. Brave, add what their window shows, like its URL, and the selection as a quote after the prompt. Lists the
  /// active agent, the one of the shown Herdr tab focused last, whatever its repository, and the agents about the same repository,
  /// else holding the path, then a row starting a new agent with the prompt in that repository and its space, then the
  /// other agents, each in order of `HerdrFinder.orderAgents`. Without a path, every agent
  /// comes first and the new one goes in the shown space. Picking an agent pastes the prompt into it without Enter,
  /// to finish it in Herdr; picking the new one starts it with the prompt. Escape goes back to the app focused before.
  /// With text selected in Herdr, it first asks what to do with it, see `askAboutSelection`. With `toLastAgent`
  /// (hyper+shift+s), it skips both: the selection, quoted, goes to the agent listed first, the one prompted last while
  /// it runs, asking only how it gets it.
  private func sendFileReference(toLastAgent: Bool = false) {
    let previousApp = NSWorkspace.shared.frontmostApplication
    let window = Window.focused()
    if previousApp?.localizedName == Self.appName {
      recordFocus()
    }
    loadingAlert?.close()
    loadingAlert = Alert.show("Herdr: loading the agents…", seconds: 10)
    loadingSince = Date()
    source(of: window) { [self] file, _ in
      if let file, file.path.hasPrefix("/") {
        guard previousApp?.localizedName == Self.appName else {
          prepare(
            file: file, context: nil, selected: nil, previousApp: previousApp, window: window,
            toLastAgent: toLastAgent)
          return
        }
        Selection.text { [self] selected in
          guard selected.contains(where: { !$0.isWhitespace }) else {
            prepare(
              file: file, context: nil, selected: nil, previousApp: previousApp, window: window,
              toLastAgent: toLastAgent)
            return
          }
          guard !toLastAgent else {
            prepare(
              file: nil, context: nil, selected: selected, previousApp: previousApp, window: window, toLastAgent: true)
            return
          }
          askAboutSelection(selected, directory: file, previousApp: previousApp, window: window)
        }
        return
      }
      let shown = window.map { self.context.contexts.windowContext(of: $0) }
      let proceed = { (selected: String) in
        if shown == nil && selected.isEmpty {
          self.closeLoadingAlert()
          Alert.show("Herdr: nothing to prompt about in the focused window")
          return
        }
        self.prepare(
          file: nil, context: shown, selected: selected, previousApp: previousApp, window: window,
          toLastAgent: toLastAgent)
      }
      if let selection = shown?.selection {
        proceed(selection)
      } else {
        Selection.text(completion: proceed)
      }
    }
  }

  /// Asks what to do with `selected`, text selected in Herdr: quote it, edit it in Emacs, then send it to the agent of
  /// the focused pane (the default, when it runs one), prompt an agent picked next about it, quoted, or prompt about
  /// `directory` without it. Escape goes back to Herdr.
  private func askAboutSelection(
    _ selected: String, directory: HerdrSource, previousApp: NSRunningApplication?, window: Window?
  ) {
    let patterns = settings.agentPatterns
    let client = client
    DispatchQueue.global(qos: .userInitiated).async { [self] in
      let pane = client.status()?.focusedPane
      let focused = pane.flatMap { pane in client.layout()?.terminals.first { $0.pane == pane } }
      let agent = focused.flatMap { focused in patterns.contains { (focused.app ?? "").contains($0) } ? focused : nil }
      DispatchQueue.main.async { [self] in
        closeLoadingAlert()
        let quote = HerdrFinder.withContext(prompt: "", context: nil, selected: selected, quoted: true)
        let agentRows =
          agent.map { agent in
            [
              PickerRow(
                text: "Quote it, edit in Emacs, then send it to \(agent.name ?? agent.app ?? agent.terminal)",
                subText: "The agent it comes from, sent once its buffer is done (C-x #)", id: 0)
            ]
          } ?? []
        let rows =
          agentRows + [
            PickerRow(text: "Prompt an agent about it", subText: "Quoted, the agent picked next", id: 1),
            PickerRow(
              text: "Prompt an agent about the directory, without it", subText: Paths.abbreviate(directory.path), id: 2),
          ]
        let restore = {
          previousApp?.activate()
          window?.focus()
        }
        Picker.shared.show(
          PickerRequest(
            placeholder: "The selection in Herdr, ⏎ picks what to do with it",
            rows: { query in rows.filter { FuzzyMatcher.matches($0.text + " " + ($0.subText ?? ""), query: query) } },
            onChoose: { [self] row, _ in
              switch row?.id {
              case 0:
                if let agent {
                  editInEmacs(quote, for: agent.terminal)
                }
              case 1:
                prepare(file: nil, context: nil, selected: selected, previousApp: previousApp, window: window)
              case 2:
                prepare(file: directory, context: nil, selected: nil, previousApp: previousApp, window: window)
              default:
                restore()
              }
            },
            message: "📎 the selection",
            preview: { row in
              row.id == 2 ? nil : .text(quote, title: row.id == 0 ? "Edited in Emacs next" : "Added to the prompt")
            }))
      }
    }
  }

  /// Opens the agent picker of `sendFileReference` on `text`, e.g. a clip, as the prompt, after what is typed: what the
  /// clipboard picker's ⌘S "Prompt an agent with it" runs.
  private func prompt(with text: String) {
    guard text.contains(where: { !$0.isWhitespace }) else {
      Alert.show("Herdr: nothing to prompt with")
      return
    }
    loadingAlert?.close()
    loadingAlert = Alert.show("Herdr: loading the agents…", seconds: 10)
    loadingSince = Date()
    prepare(
      file: nil, context: nil, selected: text, quoted: false, previousApp: NSWorkspace.shared.frontmostApplication,
      window: Window.focused())
  }

  /// Opens the agent picker of `sendFileReference` for the image at `path`, e.g. an image clip: the agent picked gets
  /// the image pasted (⌘V in its pane), then what is typed.
  private func prompt(withImage path: String) {
    guard FileManager.default.fileExists(atPath: path) else {
      Alert.show("Herdr: the image \(Paths.abbreviate(path)) is gone")
      return
    }
    loadingAlert?.close()
    loadingAlert = Alert.show("Herdr: loading the agents…", seconds: 10)
    loadingSince = Date()
    prepare(
      file: nil, context: nil, selected: nil, quoted: false, image: path,
      previousApp: NSWorkspace.shared.frontmostApplication, window: Window.focused())
  }

  private func prepare(
    file: HerdrSource?, context shown: AppContext?, selected: String?, quoted: Bool = true, image: String? = nil,
    previousApp: NSRunningApplication?, window: Window?, toLastAgent: Bool = false
  ) {
    let patterns = settings.agentPatterns
    let newAgent = settings.newAgent
    let snapshot = focusedAt
    let last = UserDefaults.standard.string(forKey: Self.lastAgentKey)
    DispatchQueue.global(qos: .userInitiated).async { [self] in
      var layout: HerdrLayout?
      var focusedPane: String?
      var core: [HcCoreTerminal] = []
      let reads = DispatchGroup()
      DispatchQueue.global(qos: .userInitiated).async(group: reads) { layout = self.client.layout() }
      DispatchQueue.global(qos: .userInitiated).async(group: reads) {
        focusedPane = self.client.status()?.focusedPane
      }
      DispatchQueue.global(qos: .userInitiated).async(group: reads) { core = self.client.coreTerminals() ?? [] }
      reads.wait()
      let terminals = core.map(\.terminal)
      let allDetails = Dictionary(core.map { ($0.address, $0.details) }) { first, _ in first }
      let program = { (address: String) -> String? in
        allDetails[address]?.foreground?.argv?.first.map { ($0 as NSString).lastPathComponent }
      }
      let live = HerdrFinder.orderAgents(terminals, last: nil, preferred: nil, patterns: patterns, program: program)
      let focusedHere = HerdrFinder.findAgent(
        layout, focusedAt: snapshot, patterns: patterns, agents: Set(live.map(\.address)))
      let agents = HerdrFinder.orderAgents(
        terminals, last: last, preferred: focusedHere?.terminal, patterns: patterns, program: program)
      let store = Self.spaceStore()
      let spaces = store.list()
      let path = file?.path
      let root = path.flatMap(repositoryRoot)
      let cwds = path != nil ? layout.map { client.terminalDirectories($0, known: allDetails) } ?? [:] : [:]
      let inSpace =
        path.flatMap { HerdrSpaceFinder.find($0, store: store, layout: layout) }
        ?? HerdrSpaceFinder.infer(
          url: shown?.url, title: shown?.title, text: selected, spaces: spaces, layout: layout
        ) { store.directories(of: $0, homeRoot: false) }
      let shownSpace = path == nil && inSpace == nil ? layout?.spaces.first(where: \.active) : nil
      let newDirectory =
        inSpace?.path ?? shownSpace?.directory ?? root
        ?? path.flatMap { full in full.lastIndex(of: "/").map { String(full[..<$0]) } }
      let target: HerdrNewTarget =
        inSpace.map { .space($0.space) } ?? (path == nil ? .shown(shownSpace?.id) : .stray(root: root))
      let newReference = Self.reference(to: file, cwd: newDirectory, inSpace: inSpace)

      var references: [String: String] = [:]
      var promptAgents: [String: PromptAgent] = [:]
      var agentDetails: [String: HcDetails] = [:]
      var metadata: [String: String] = [:]
      var exact: [HerdrChoice] = []
      var related: [HerdrChoice] = []
      var others: [HerdrChoice] = []
      let described = client.summaries()
      let attached = shown.map { "  ·  📎 " + $0.title } ?? ""
      let nowMs = Int(Date().timeIntervalSince1970 * 1000)
      let sendsLocalPath = path != nil || image != nil
      let hasContext = path != nil || inSpace != nil
      for agent in agents {
        let terminal = allDetails[agent.address]
        let cwd = cwds[agent.address]?.first ?? terminal?.liveCwd ?? agent.cwd
        let description = described[agent.address] ?? ""
        references[agent.address] = Self.reference(to: file, cwd: cwd, inSpace: inSpace)
        promptAgents[agent.address] = HerdrPromptBuffers.agent(agent.address, details: terminal, program: agent.agent)
        agentDetails[agent.address] = terminal
        let age = terminal?.createdMs.map { "  " + HerdrFinder.age(createdMs: $0, nowMs: nowMs) + " old" } ?? ""
        let details =
          "\(agent.agent ?? "") \(agent.address)  \(agent.status ?? "")\(age)  \(agent.location ?? "")  \(cwd ?? "")"
        let label = terminal?.labels?["jm.space"]
        let remote = HerdrRemote.machine(of: agent.address) != nil
        let resolvedSpace =
          remote
          ? nil
          : HerdrSpaceFinder.agentSpace(
            terminal: agent.address, label: label, cwd: cwd, spaces: spaces, layout: layout
          ) { store.which($0, homeRoot: false, among: spaces) }
        let space =
          remote
          ? HerdrRemote.spaceName(address: agent.address, label: label)
          : resolvedSpace?.displayName
        let named = description.isEmpty ? "\(agent.agent ?? "") \(agent.address)" : description
        metadata[agent.address] = HerdrAgentMetadata.text(
          agent: agent, details: terminal, cwd: cwd, description: description, space: space, nowMs: nowMs)
        let warned = remote && sendsLocalPath
        let choice = HerdrChoice(
          text: named, subText: (warned ? "Its machine cannot read this Mac's path  ·  " : "") + details + attached,
          address: agent.address, isNew: false, space: space, localPathWarning: warned)
        let matchesDirectory =
          HerdrFinder.relates(directory: cwd, path: path, root: root)
          || (inSpace != nil && inSpace?.path != inSpace?.space.path
            && HerdrFinder.isUnder(cwd, directory: inSpace?.path))
        let matchesSpace =
          inSpace != nil && (resolvedSpace?.path == inSpace?.space.path || inSpace?.holds(cwd) == true)
        if !hasContext {
          related.append(choice)
        } else if matchesDirectory {
          exact.append(choice)
        } else if matchesSpace || (inSpace == nil && agent.address == focusedHere?.terminal) {
          related.append(choice)
        } else {
          others.append(choice)
        }
      }
      let matched = exact + related
      let destination: String
      switch target {
      case .space(let space): destination = "the space \(space.displayName)"
      case .shown(let id):
        destination = id != nil ? "a new tab of \(shownSpace?.name ?? shownSpace?.directory ?? "")" : "a new space"
      case .stray: destination = "catchall or a space, asked next"
      }
      let newChoice = HerdrChoice(
        text: "New \(newAgent.name) agent", subText: "In \(destination)  ·  \(newDirectory ?? "~")" + attached,
        address: nil,
        isNew: true)
      let buffers = promptBuffers()
      let pending = buffers.pending(for: agents.compactMap { promptAgents[$0.address] })
      let orphanChoices = buffers.orphans(live: Array(promptAgents.values)).map { group in
        let count = group.prompts.count
        let who = [group.agent.program, group.agent.name].compactMap { $0 }.filter { !$0.isEmpty }
        return HerdrChoice(
          text:
            "⚠ \(count) orphaned buffered prompt\(count == 1 ? "" : "s"), \(who.joined(separator: " ")) is gone",
          subText: [group.agent.cwd ?? "", group.prompts.map(\.prompt).joined(separator: "  ·  ")]
            .filter { !$0.isEmpty }.joined(separator: "  ·  "),
          address: nil, isNew: false, orphaned: group)
      }
      let ordered: [HerdrChoice]
      if toLastAgent || !hasContext || matched.isEmpty {
        let listed = matched + others
        ordered =
          listed.filter { last != nil && $0.address == last }
          + listed.filter { last == nil || $0.address != last }
      } else {
        ordered =
          matched.filter { last != nil && $0.address == last }
          + matched.filter { last == nil || $0.address != last }
          + others
      }
      let agentChoices = ordered.map { choice in
        var choice = choice
        if let count = pending.first(where: { $0.agent.address == choice.address })?.prompts.count {
          choice.text += "  \(Self.bufferedMark) \(count)"
        }
        return choice
      }
      let tree = Self.treeChoices(agentChoices)
      let firstGroup = tree.dropFirst().firstIndex { $0.isSpace } ?? tree.count
      let choices =
        Array(tree[..<firstGroup]) + orphanChoices + (image == nil ? [newChoice] : []) + Array(tree[firstGroup...])
      let reference = matched.first?.address.flatMap { references[$0] } ?? newReference

      DispatchQueue.main.async { [self] in
        let finish = { (query: String, replacement: String) -> String in
          guard path != nil else {
            let promptContext = shown.map { HerdrPromptContext(title: $0.title, url: $0.url, details: $0.details) }
            return HerdrFinder.withContext(
              prompt: query, context: promptContext, selected: selected, quoted: quoted)
          }
          if query.hasPrefix(reference) {
            return HerdrFinder.rebase(prompt: query, reference: reference, replacement: replacement)
          }
          return replacement + " " + query
        }
        let unquotedClip = path == nil && !quoted && selected?.contains(where: { !$0.isWhitespace }) == true
        let finishQuoted: ((String) -> String)? =
          unquotedClip
          ? { query in
            let promptContext = shown.map { HerdrPromptContext(title: $0.title, url: $0.url, details: $0.details) }
            return HerdrFinder.withContext(prompt: query, context: promptContext, selected: selected, quoted: true)
          } : nil
        let rows = choices.enumerated().map { PickerRow(text: $1.text, subText: $1.subText, id: $0, tree: $1.tree) }
        let searched = choices.map { $0.text + " " + $0.subText }
        let parents = Self.treeParents(choices)
        let subject = path != nil ? reference + " " : ""
        let preview = { (row: PickerRow) -> PickerPreview? in
          let choice = choices[row.id]
          if let group = choice.orphaned {
            return .text(PromptBuffer.message(group.prompts), title: "Orphaned buffered prompts")
          }
          if choice.isNew {
            return .text(finish(subject, newReference), title: "Prompt for the new agent, edited next")
          }
          guard let address = choice.address else {
            return nil
          }
          let prompt = finish(subject, references[address] ?? "")
          guard let group = pending.first(where: { $0.agent.address == address }) else {
            return .text(prompt, title: "Prompt, edited next")
          }
          return .text(
            PromptBuffer.message(group.prompts) + "\n\n" + prompt,
            title: "Its buffered prompts, then this one, edited next")
        }
        let choose = { [self] (row: PickerRow?) in
          guard let row else {
            previewFocus(pane: focusedPane)
            DispatchQueue.main.async {
              previousApp?.activate()
              window?.focus()
            }
            return
          }
          let choice = choices[row.id]
          let restore = {
            previousApp?.activate()
            window?.focus()
          }
          let source = Self.promptSource(app: previousApp, file: file, context: shown)
          if let group = choice.orphaned {
            resolve(orphan: group, agent: newAgent, cancel: restore)
            return
          }
          let initial = subject
          let note =
            shown.map { "📎 " + $0.title }
            ?? (image != nil ? "📎 the image" : nil)
            ?? (selected?.isEmpty == false ? (quoted ? "📎 the selection" : "📎 the clip") : nil)
          DispatchQueue.main.async { [self] in
            if choice.isNew {
              startPrompt(
                newAgent, initial: initial, note: note, target: target, destination: destination, root: root,
                preview: { finish($0, newReference) }, cancel: restore
              ) { query, target in
                self.startAgent(newAgent, target: target, directory: newDirectory) { directory, inSpace in
                  finish(query, Self.reference(to: file, cwd: directory, inSpace: inSpace))
                }
              }
            } else if let address = choice.address, let agent = promptAgents[address] {
              deliver(
                initial: initial, finish: { finish($0, references[address] ?? "") }, finishQuoted: finishQuoted,
                image: image, to: agent,
                named: choiceText(of: address, among: related + others), note: note,
                buffered: pending.first { $0.agent.address == address }, source: source,
                details: agentDetails[address], layout: layout, cancel: restore)
            }
          }
        }
        closeLoadingAlert()
        log("Loaded the agents in \(Int(Date().timeIntervalSince(loadingSince) * 1000)) ms", level: "info")
        if choices.isEmpty {
          Alert.show("Herdr: no agent runs to paste the image into")
          return
        }
        if choices.count == 1, choices[0].isNew {
          choose(rows[0])
          return
        }
        if toLastAgent, let first = choices.firstIndex(where: { !$0.isNew && $0.orphaned == nil && $0.address != nil })
        {
          choose(rows[first])
          return
        }
        Picker.shared.show(
          PickerRequest(
            placeholder:
              "Agent to prompt\(subject.isEmpty ? "" : " about " + subject), type to filter, ⏎ picks it",
            rows: { query in
              guard !query.isEmpty else {
                return rows
              }
              let matches = searched.map { FuzzyMatcher.matches($0, query: query) }
              return HerdrAgentTree.filter(parents: parents, matches: matches).map { shown in
                var row = rows[shown.index]
                row.tree = shown.guide
                row.isContext = shown.context
                return row
              }
            },
            onChoose: { row, _ in choose(row) }, preview: preview,
            details: { row in
              choices[row.id].address.flatMap { metadata[$0] }.map { [.text($0, title: "Agent")] } ?? []
            },
            onHighlight: { [self] row in previewFocus(terminal: choices[row.id].address) }))
      }
    }
  }

  /// Focuses, in Herdr's background, the pane of `terminal`, else `pane`, so the agent picker shows where a prompt
  /// would go; only the last of quick calls runs.
  private func previewFocus(terminal: String? = nil, pane: String? = nil) {
    guard terminal != nil || pane != nil else {
      return
    }
    queue.async { [self] in
      previewFocusCount += 1
      let count = previewFocusCount
      queue.asyncAfter(deadline: .now() + 0.05) { [self] in
        guard count == previewFocusCount else {
          return
        }
        if let terminal {
          client.doCommand("pane.focus", arguments: ["terminal": terminal])
        } else if let pane {
          client.doCommand("pane.focus", flags: ["--pane", pane])
        }
      }
    }
  }

  /// Closes the alert shown while `sendFileReference` loads the agents.
  private func closeLoadingAlert() {
    loadingAlert?.close()
    loadingAlert = nil
  }

  /// Returns the agent rows grouped by space like `tree`: a row for each space, picking its first agent, then its
  /// agents indented; a space of a single agent is one row, `<space>  ·  <agent>`.
  private static func treeChoices(_ agents: [HerdrChoice]) -> [HerdrChoice] {
    let mark = { (choice: HerdrChoice) in choice.localPathWarning ? HerdrRemote.localPathMark : "" }
    return HerdrAgentTree.rows(agents, space: \.space, collapsing: true) { _ in [] }.map { row in
      switch row {
      case .space(let name, let items) where items.count == 1:
        var only = items[0]
        only.text = mark(only) + name + "  ·  " + only.text
        return only
      case .space(let name, let items):
        var first = items[0]
        first.text = (items.allSatisfy(\.localPathWarning) ? HerdrRemote.localPathMark : "") + name
        first.subText = "\(items.count) agent\(items.count == 1 ? "" : "s")  ·  ⏎ picks \(items[0].text)"
        first.isSpace = true
        return first
      case .item(let guide, var choice):
        choice.tree = guide
        choice.text = mark(choice) + choice.text
        return choice
      }
    }
  }

  /// Returns the index of the row each row of the picker is under, nil for a top one: an agent under its space.
  private static func treeParents(_ choices: [HerdrChoice]) -> [Int?] {
    var space: Int?
    var agent: Int?
    return choices.enumerated().map { index, choice in
      switch choice.tree?.depth {
      case 1:
        agent = index
        return space
      case 2:
        return agent
      default:
        space = choice.isSpace ? index : nil
        agent = nil
        return nil
      }
    }
  }

  /// Returns the text of the row of the agent at `address` among `choices`, else its address.
  private func choiceText(of address: String, among choices: [HerdrChoice]) -> String {
    return choices.first { $0.address == address }?.text ?? address
  }

  /// Returns the buffers of the prompts of the agents, in the spaces of `~/src/spaces`.
  private func promptBuffers() -> HerdrPromptBuffers {
    return HerdrPromptBuffers(client: client, store: Self.spaceStore()) { [context] message, level in
      context.log(message, level: level, logger: Self.name)
    }
  }

  /// Returns what is known of where a prompt was typed: the app, the file and lines, or the title and URL of what its
  /// window shows.
  private static func promptSource(app: NSRunningApplication?, file: HerdrSource?, context: AppContext?) -> [String:
    String]
  {
    var source: [String: String] = [:]
    source["app"] = app?.localizedName
    source["file"] = file?.path
    source["line"] = file?.line.map(String.init)
    source["endLine"] = file?.endLine.map(String.init)
    source["title"] = context?.title
    source["url"] = context?.url
    return source
  }

  /// Asks how `prompt` reaches `agent`: pasted into its prompt line to finish in Herdr, sent with Enter, or added to
  /// its buffer in the `prompts.yaml` of its space. When it already holds `buffered` unsent prompts, appending to them,
  /// pasting them or sending them, as one message ending with the prompt when one is typed, come first. The overlay
  /// beside the picker shows what the highlighted row sends. With `finishQuoted` (a clip sent as is), it also offers to
  /// edit the prompt it makes, the clip quoted line by line, in Emacs before sending it. Calls `cancel` on escape.
  private func deliver(
    initial: String, finish: @escaping (String) -> String, finishQuoted: ((String) -> String)? = nil,
    image: String? = nil, to agent: PromptAgent, named: String, note: String?,
    buffered group: HerdrPendingPrompts?, source: [String: String], details: HcDetails?, layout: HerdrLayout?,
    cancel: @escaping () -> Void
  ) {
    let buffered = group?.prompts.count ?? 0
    let plural = buffered == 1 ? "" : "s"
    let prompts = group?.prompts.map(\.prompt).joined(separator: "  ·  ")
    let pasteRow = PickerRow(
      text: "Paste into the prompt line", subText: "Finish it in Herdr", id: HerdrDelivery.paste.rawValue)
    let sendRow = PickerRow(text: "Send now", subText: "Paste it and press Enter", id: HerdrDelivery.send.rawValue)
    let emacsRow = PickerRow(
      text: "Edit in Emacs, then send", subText: "Sent once its buffer is done (C-x #), not when emptied",
      id: HerdrDelivery.emacs.rawValue)
    let quotedRows =
      finishQuoted == nil
      ? []
      : [
        PickerRow(
          text: "Quote it, edit in Emacs, then send",
          subText: "Each line quoted (> ) to comment on, sent once its buffer is done (C-x #)",
          id: HerdrDelivery.emacsQuoted.rawValue)
      ]
    let usual =
      group == nil
      ? [
        pasteRow, sendRow, emacsRow,
      ] + quotedRows + [
        PickerRow(
          text: "Add to the buffered prompts", subText: "Sent together later, from this menu",
          id: HerdrDelivery.buffer.rawValue)
      ]
      : [
        PickerRow(
          text: "Append to buffer", subText: "After its \(buffered) prompt\(plural): " + (prompts ?? ""),
          id: HerdrDelivery.buffer.rawValue),
        PickerRow(
          text: "Paste buffer",
          subText: "Its \(buffered) prompt\(plural), then this one when typed, to finish in Herdr",
          id: HerdrDelivery.pasteBuffer.rawValue),
        PickerRow(
          text: "Send buffer", subText: "Its \(buffered) prompt\(plural), then this one when typed, as one message",
          id: HerdrDelivery.sendBuffer.rawValue),
        pasteRow, sendRow, emacsRow,
      ] + quotedRows
    let ordered =
      image == nil
      ? usual
      : [
        PickerRow(
          text: "Paste with the image", subText: "The image (⌘V), then the prompt, to finish in Herdr",
          id: HerdrDelivery.paste.rawValue),
        PickerRow(
          text: "Send with the image", subText: "The image (⌘V), then the prompt, and Enter",
          id: HerdrDelivery.send.rawValue),
      ]
    var current = initial
    let isTyped = { (query: String) in
      query.trimmingCharacters(in: .whitespaces) != initial.trimmingCharacters(in: .whitespaces)
    }
    let bufferMessage = { (query: String) -> String in
      let message = group.map { PromptBuffer.message($0.prompts) } ?? ""
      return isTyped(query) ? message + "\n\n" + finish(query) : message
    }
    Picker.shared.show(
      PickerRequest(
        placeholder: "Prompt for \(named)", query: initial,
        rows: { query in
          current = query
          let rows = Dictionary(ordered.map { ($0.id, $0) }) { first, _ in first }
          return HerdrDelivery.ordered(ordered.compactMap { HerdrDelivery(rawValue: $0.id) }, typed: isTyped(query))
            .compactMap { rows[$0.rawValue] }
        },
        onChoose: { [self] row, query in
          guard let row, let delivery = HerdrDelivery(rawValue: row.id) else {
            cancel()
            return
          }
          let prompt = finish(query)
          UserDefaults.standard.set(agent.address, forKey: Self.lastAgentKey)
          if let image {
            pasteImage(image, into: agent.address) { [self] in
              let typed = prompt.contains { !$0.isWhitespace }
              if delivery == .send {
                queue.async { [self] in
                  let sent = promptBuffers().send(typed ? prompt : "", to: agent.address)
                  DispatchQueue.main.async { [self] in
                    if sent, typed {
                      keepInHistory(prompt)
                    }
                    Alert.show(
                      sent ? "Herdr \(agent.address): 📎 \(prompt)" : "Herdr: could not send to \(agent.address)")
                  }
                }
              } else if typed {
                paste(into: agent.address, prompt: " " + prompt)
              }
            }
            return
          }
          switch delivery {
          case .pasteBuffer:
            if let group {
              paste(into: agent.address, prompt: bufferMessage(query)) { [self] in
                queue.async { self.promptBuffers().markSent(group) }
              }
            }
          case .sendBuffer:
            if let group {
              sendBuffer(group, message: bufferMessage(query))
            }
          case .paste:
            paste(into: agent.address, prompt: prompt)
          case .emacs:
            editInEmacs(prompt, for: agent.address)
          case .emacsQuoted:
            editInEmacs(finishQuoted?(query) ?? prompt, for: agent.address)
          case .send:
            queue.async { [self] in
              let sent = promptBuffers().send(prompt, to: agent.address)
              if sent {
                showAgent(agent.address)
              }
              DispatchQueue.main.async { [self] in
                if sent {
                  keepInHistory(prompt)
                }
                Alert.show(
                  sent ? "Herdr \(agent.address): \(prompt)" : "Herdr: could not send to \(agent.address), see logs")
              }
            }
          case .buffer:
            queue.async { [self] in
              let buffers = promptBuffers()
              do {
                let space = try buffers.space(of: agent.address, details: details, layout: layout)
                try buffers.add(prompt, source: source, for: agent, in: space.path)
                DispatchQueue.main.async {
                  Alert.show("Herdr \(agent.address): buffered in \(space.displayName) (\(buffered + 1) unsent)")
                }
              } catch {
                log("Could not buffer the prompt for \(agent.address): \(error)", level: "error")
                DispatchQueue.main.async { Alert.show("Herdr: could not buffer the prompt, see logs") }
              }
            }
          }
        },
        message: Self.promptMessage(note: note, rows: "↑↓ picks how \(agent.address) gets it"),
        preview: { row in
          switch HerdrDelivery(rawValue: row.id) {
          case .buffer:
            let message = group.map { PromptBuffer.message($0.prompts) + "\n\n" } ?? ""
            return .text(message + finish(current), title: "The buffer once appended to")
          case .pasteBuffer, .sendBuffer:
            return .text(bufferMessage(current), title: "The buffer, as one message")
          case .emacsQuoted:
            return .text(finishQuoted?(current) ?? finish(current), title: "The prompt, edited in Emacs next")
          default:
            return .text(finish(current), title: "The prompt")
          }
        }))
  }

  /// Opens `prompt` in a new Emacs frame and, once its buffer is done (`emacsclient` returns), sends what it holds to
  /// the agent at `address` with Enter; an emptied buffer sends nothing.
  private func editInEmacs(_ prompt: String, for address: String) {
    let file = NSTemporaryDirectory() + HerdrEditedPrompt.fileName(address: address, date: Date())
    do {
      try (prompt + "\n").write(toFile: file, atomically: true, encoding: .utf8)
    } catch {
      log("Could not write \(file): \(error)", level: "error")
      Alert.show("Herdr: could not write the prompt to edit, see logs")
      return
    }
    NSWorkspace.shared.runningApplications.first { $0.localizedName == "Emacs" }?.activate()
    DispatchQueue.global(qos: .userInitiated).async { [self] in
      defer { try? FileManager.default.removeItem(atPath: file) }
      do {
        _ = try Shell.run("emacsclient", ["--create-frame", file])
      } catch {
        log("Could not edit the prompt in Emacs: \(error)", level: "error")
        DispatchQueue.main.async { Alert.show("Herdr: could not open Emacs (is its server running?), see logs") }
        return
      }
      let edited = (try? String(contentsOfFile: file, encoding: .utf8)).flatMap(HerdrEditedPrompt.prompt)
      guard let edited else {
        DispatchQueue.main.async { Alert.show("Herdr: the prompt was emptied, nothing sent to \(address)") }
        return
      }
      UserDefaults.standard.set(address, forKey: Self.lastAgentKey)
      let sent = promptBuffers().send(edited, to: address)
      if sent {
        showAgent(address)
      }
      DispatchQueue.main.async { [self] in
        if sent {
          keepInHistory(edited)
        }
        Alert.show(sent ? "Herdr \(address): \(edited)" : "Herdr: could not send to \(address), see logs")
      }
    }
  }

  /// Returns the message above the rows of a prompt picker: what is attached to the prompt, then what the rows do.
  private static func promptMessage(note: String?, rows: String) -> String {
    return [note.map { $0 + " is added" }, rows].compactMap { $0 }.joined(separator: "  ·  ")
  }

  /// Asks the first prompt of a new `agent`, starting with `initial`, and where it starts: `target` (described by
  /// `destination`; catchall for a repository in no space), a new space, asked its title, or a space picked next, `root`, the
  /// repository of the file, added to it. Then calls `start` with the prompt and the place; `cancel` on escape.
  private func startPrompt(
    _ agent: HerdrSettings.NewAgent, initial: String, note: String?, target: HerdrNewTarget, destination: String,
    root: String?, preview: @escaping (String) -> String, cancel: @escaping () -> Void,
    start: @escaping (String, HerdrNewTarget) -> Void
  ) {
    var typed = initial
    let stray = if case .stray = target { true } else { false }
    let rows = [
      PickerRow(text: stray ? "Start it in catchall" : "Start it in \(destination)", subText: nil, id: 0),
      PickerRow(text: "Start it in a new space", subText: "Its title asked next", id: 1),
      PickerRow(text: "Start it in an existing space", subText: "Picked next", id: 2),
    ]
    Picker.shared.show(
      PickerRequest(
        placeholder: "Prompt for a new \(agent.name) agent", query: initial,
        rows: { query in
          typed = query
          return rows
        },
        onChoose: { [self] picked, query in
          guard let picked else {
            cancel()
            return
          }
          let place = { (space: Space) in start(query, .space(space)) }
          switch picked.id {
          case 0 where stray:
            queue.async { [self] in
              do {
                place(try Self.spaceStore().ensureCatchall())
              } catch {
                log("Could not make catchall: \(error)", level: "error")
                DispatchQueue.main.async { Alert.show("Herdr: could not make catchall, see logs") }
              }
            }
          case 0: start(query, target)
          case 1:
            DispatchQueue.main.async { self.askNewSpace(prompt: query, root: root, cancel: cancel, completion: place) }
          default: DispatchQueue.main.async { self.pickSpace(root: root, cancel: cancel, completion: place) }
          }
        },
        message: Self.promptMessage(note: note, rows: "↑↓ picks where it starts"),
        preview: { _ in .text(preview(typed), title: "Its first prompt") }))
  }

  /// Asks the title of a new space, prefilled with the first words of `prompt`, creates it (`space create`) with a
  /// worktree of `root`, and calls `completion` off the main thread with it; `cancel` on escape.
  private func askNewSpace(
    prompt: String, root: String?, cancel: @escaping () -> Void, completion: @escaping (Space) -> Void
  ) {
    let row = PickerRow(
      text: "Create the space", subText: root.map { "With \(($0 as NSString).lastPathComponent)" }, id: 0)
    Picker.shared.show(
      PickerRequest(
        placeholder: "Title of the new space", query: SpaceScratch.title(prompt: prompt), rows: { _ in [row] },
        onChoose: { [self] picked, title in
          let title = title.trimmingCharacters(in: .whitespaces)
          guard picked != nil, !title.isEmpty, let binary = Bundle.main.executablePath else {
            cancel()
            return
          }
          queue.async { [self] in
            do {
              let repositories = root.map { ["--repository", $0, "--type", "feat"] } ?? ["--no-repositories"]
              let output = try Shell.run(binary, ["space", "create", title] + repositories)
              let path = String(decoding: output, as: UTF8.self).split(separator: "\n").last.map(String.init) ?? ""
              completion(Self.spaceStore().load(path))
            } catch {
              log("Could not create the space \(title): \(error)", level: "error")
              DispatchQueue.main.async { Alert.show("Herdr: could not create the space, see logs") }
            }
          }
        }))
  }

  /// Picks a space of `~/src/spaces`, adds a worktree of `root` to it unless it holds it, and calls `completion` off the
  /// main thread with it; `cancel` on escape.
  private func pickSpace(root: String?, cancel: @escaping () -> Void, completion: @escaping (Space) -> Void) {
    let store = Self.spaceStore()
    let spaces = store.list()
    let rows = spaces.enumerated().map { PickerRow(text: $1.displayName, subText: $1.path, id: $0) }
    Picker.shared.show(
      PickerRequest(
        placeholder: "Space to start the agent in",
        rows: { query in rows.filter { FuzzyMatcher.matches($0.text + " " + ($0.subText ?? ""), query: query) } },
        onChoose: { [self] picked, _ in
          guard let picked else {
            cancel()
            return
          }
          let space = spaces[picked.id]
          queue.async { [self] in
            if let root, HerdrSpaceFinder.find(root, store: store, layout: nil)?.space.path != space.path,
              let binary = Bundle.main.executablePath
            {
              do {
                _ = try Shell.run(
                  binary,
                  ["space", "repositories", "add", "--space", space.path, "--repository", root, "--type", "feat"]
                )
              } catch {
                log("Could not add \(root) to \(space.path): \(error)", level: "error")
              }
            }
            completion(store.load(space.path))
          }
        }))
  }

  /// Asks what to do with the buffered prompts of an agent no longer running: start a new `agent` in its directory, in
  /// the space of the buffer, with them as its first message, or delete them. Calls `cancel` on escape.
  private func resolve(orphan group: HerdrPendingPrompts, agent: HerdrSettings.NewAgent, cancel: @escaping () -> Void) {
    let directory = (group.agent.cwd ?? "").isEmpty ? group.space : group.agent.cwd ?? group.space
    let rows = [
      PickerRow(text: "Start a new \(agent.name) agent with them", subText: directory, id: 0),
      PickerRow(text: "Delete them", subText: PromptBuffer.path(inSpace: group.space), id: 1),
    ]
    Picker.shared.show(
      PickerRequest(
        placeholder: "The agent of these buffered prompts is gone",
        rows: { _ in rows },
        onChoose: { [self] row, _ in
          guard let row else {
            cancel()
            return
          }
          queue.async { [self] in
            let buffers = promptBuffers()
            if row.id == 1 {
              do {
                try buffers.discard(group)
                DispatchQueue.main.async { Alert.show("Herdr: deleted \(group.prompts.count) orphaned prompts") }
              } catch {
                log("Could not delete the orphaned prompts in \(group.space): \(error)", level: "error")
                DispatchQueue.main.async { Alert.show("Herdr: could not delete them, see logs") }
              }
              return
            }
            let message = PromptBuffer.message(group.prompts)
            let space = Self.spaceStore().load(group.space)
            let terminal = client.open(
              in: space, directory: directory, argv: HerdrFinder.agentArgv(agent, prompt: message))
            if terminal != nil {
              buffers.markSent(group)
            }
            report(agent, terminal, message)
          }
        },
        message: PromptBuffer.message(group.prompts)))
  }

  /// Sends `message`, the buffered prompts of `group` and maybe a typed one, to its agent, then stamps them sent.
  private func sendBuffer(_ group: HerdrPendingPrompts, message: String) {
    let address = group.agent.address
    let count = group.prompts.count
    queue.async { [self] in
      let buffers = promptBuffers()
      let sent = buffers.send(message, to: address)
      if sent {
        buffers.markSent(group)
        showAgent(address)
      }
      DispatchQueue.main.async { [self] in
        if sent {
          keepInHistory(message)
          herdrApp()?.activate()
          Alert.show("Herdr \(address): sent \(count) buffered prompt\(count == 1 ? "" : "s")")
        } else {
          Alert.show("Herdr: could not send the buffered prompts to \(address), see logs")
        }
      }
    }
  }

  /// Returns the spaces of `~/src/spaces`, as the settings place them.
  private static func spaceStore() -> SpaceStore {
    return SpaceStore(root: SpacesSettings.load().root)
  }

  /// Returns the `@` reference to the file for an agent in `cwd`, through the space directory when the agent is in it.
  private static func reference(to file: HerdrSource?, cwd: String?, inSpace: HerdrSpaceMatch?) -> String {
    guard let file else {
      return ""
    }
    let path = inSpace?.referencePath(file.path, cwd: cwd) ?? file.path
    return HerdrFinder.reference(path: path, line: file.line, endLine: file.endLine, cwd: cwd)
  }

  /// Starts the agent with the prompt `prompt(directory, space)` gives as its first message: at the root of the space,
  /// in the shown Herdr space, or, for a repository in no space, in `catchall` or at the root of a space it is added to,
  /// asked first.
  private func startAgent(
    _ agent: HerdrSettings.NewAgent, target: HerdrNewTarget, directory: String?,
    prompt: @escaping (String?, HerdrSpaceMatch?) -> String
  ) {
    switch target {
    case .space(let space):
      queue.async { [self] in
        let inSpace = HerdrSpaceFinder.find(space.path, store: Self.spaceStore(), layout: nil)
        let text = prompt(space.path, inSpace)
        report(
          agent, client.open(in: space, directory: space.path, argv: HerdrFinder.agentArgv(agent, prompt: text)), text)
      }
    case .shown(let id):
      let text = prompt(directory, nil)
      queue.async { [self] in
        let output = client.doCommand(
          id != nil ? "tab.new" : "space.new",
          arguments: ["space": id, "folder": directory, "argv": HerdrFinder.agentArgv(agent, prompt: text)])
        let decoded = output.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        report(agent, decoded?["terminal"] as? String, text)
      }
    case .stray(let root):
      askSpace(for: root, directory: directory) { [self] space in
        startAgent(agent, target: .space(space), directory: space.path, prompt: prompt)
      }
    }
  }

  /// Asks where a new agent for a repository in no space runs: in `catchall`, or in a space a worktree of the repository is added
  /// to. Calls `completion` off the main thread with the space, not at all when cancelled or failing.
  private func askSpace(for root: String?, directory: String?, completion: @escaping (Space) -> Void) {
    let store = Self.spaceStore()
    let spaces = root != nil ? store.list().filter { $0.directory != SpaceName.catchall } : []
    let repository = root.map { ($0 as NSString).lastPathComponent } ?? ""
    let rows =
      [PickerRow(text: "Run in catchall", subText: directory ?? "", id: -1)]
      + spaces.enumerated().map { PickerRow(text: "Add \(repository) to \($1.displayName)", subText: $1.path, id: $0) }
    DispatchQueue.main.async {
      Picker.shared.show(
        PickerRequest(
          placeholder: "\(root ?? directory ?? "This directory") is in no space",
          rows: { query in rows.filter { FuzzyMatcher.matches($0.text + " " + ($0.subText ?? ""), query: query) } },
          onChoose: { [self] row, _ in
            guard let row else {
              return
            }
            queue.async { [self] in
              do {
                if row.id < 0 {
                  completion(try store.ensureCatchall())
                  return
                }
                guard let root, let binary = Bundle.main.executablePath else {
                  return
                }
                _ = try Shell.run(
                  binary,
                  [
                    "space", "repositories", "add", "--space", spaces[row.id].path, "--repository", root, "--type",
                    "feat",
                  ])
                completion(store.load(spaces[row.id].path))
              } catch {
                log("Could not place \(root ?? directory ?? "") in a space: \(error)", level: "error")
                DispatchQueue.main.async { Alert.show("Herdr: could not place it in a space, see logs") }
              }
            }
          }))
    }
  }

  /// Remembers and shows the agent started in `terminal`, or tells it failed.
  private func report(_ agent: HerdrSettings.NewAgent, _ terminal: String?, _ prompt: String) {
    DispatchQueue.main.async { [self] in
      guard let terminal else {
        Alert.show("Herdr: could not start \(agent.name), see logs")
        return
      }
      keepInHistory(prompt)
      UserDefaults.standard.set(terminal, forKey: Self.lastAgentKey)
      Alert.show("Herdr \(terminal): \(prompt)")
    }
  }

  /// Pastes the image at `path` into the pane of the agent at `address` as typing ⌘V there would: focuses the pane,
  /// brings Herdr forward, puts the image on the pasteboard (marked transient, so the history does not record it
  /// again) and presses ⌘V, then restores the pasteboard and calls `done`.
  private func pasteImage(_ path: String, into address: String, done: @escaping () -> Void) {
    guard let image = NSImage(contentsOfFile: path), let tiff = image.tiffRepresentation,
      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    else {
      Alert.show("Herdr: could not read the image \(Paths.abbreviate(path))")
      return
    }
    queue.async { [self] in
      guard client.doCommand("pane.focus", flags: ["--terminal", address]) != nil else {
        DispatchQueue.main.async { Alert.show("Herdr: \(address) is not in the Herdr window") }
        return
      }
      DispatchQueue.main.async { [self] in
        herdrApp()?.activate()
        let previous = Pasteboard.snapshot()
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        item.setData(tiff, forType: .tiff)
        item.setData(Data(), forType: Pasteboard.transient)
        Pasteboard.general.clearContents()
        Pasteboard.general.writeObjects([item])
        // Herdr must be in front before ⌘V reaches it, and read the image before the pasteboard is restored.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
          KeyPoster.paste()
          DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            Pasteboard.restore(previous)
            done()
          }
        }
      }
    }
  }

  /// Switches to the pane of the agent at `address` once a prompt is sent to it: focuses it and brings Herdr forward.
  /// Runs on `queue`.
  private func showAgent(_ address: String) {
    client.doCommand("pane.focus", flags: ["--terminal", address])
    DispatchQueue.main.async { [self] in herdrApp()?.activate() }
  }

  /// Keeps `prompt`, once pasted or sent to an agent, in the clipboard history, below its latest entry so the clipboard
  /// and what ⌘V pastes are left alone.
  private func keepInHistory(_ prompt: String) {
    guard prompt.contains(where: { !$0.isWhitespace }) else {
      return
    }
    context.clipboard.recordBelowLatest(ClipboardEntry(text: prompt, date: Date(), app: Self.bundleID))
  }

  /// Pastes the prompt into the agent's Herdr pane without pressing Enter, and brings Herdr forward to finish it.
  /// herdr-core can only paste and submit, so the paste goes through the Herdr window and the pasteboard. Calls `done`
  /// once pasted.
  private func paste(into address: String, prompt: String, pasted done: (() -> Void)? = nil) {
    queue.async { [self] in
      guard client.doCommand("pane.focus", flags: ["--terminal", address]) != nil else {
        DispatchQueue.main.async { Alert.show("Herdr: \(address) is not in the Herdr window") }
        return
      }
      DispatchQueue.main.async { [self] in
        let previous = Pasteboard.snapshot()
        Pasteboard.write(prompt, record: false)
        queue.async { [self] in
          let pasted = client.doCommand("terminal.paste")
          DispatchQueue.main.async { [self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { Pasteboard.restore(previous) }
            herdrApp()?.activate()
            if pasted == nil {
              Alert.show("Herdr: could not paste into \(address), see logs")
            } else {
              keepInHistory(prompt)
              done?()
            }
          }
        }
      }
    }
  }
}
