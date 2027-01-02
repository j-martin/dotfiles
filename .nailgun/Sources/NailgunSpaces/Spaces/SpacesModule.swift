import AppKit
import MeshCore
import NailgunCore
import NailgunFoundation
import NailgunHerdr
import NailgunKit
import NailgunReminders

/// What a `space` command run from the UI ended with.
private struct SpaceCommandResult {
  var status: Int32
  var stdout: String
  /// Its report lines, e.g. `Created ~/src/spaces/…`.
  var reports: [String]

  /// The path it printed last, e.g. the space created.
  var path: String? {
    return stdout.split(separator: "\n").last.map(String.init).flatMap { $0.hasPrefix("/") ? $0 : nil }
  }
}

/// The spaces of `~/src/spaces` from nailgun's UI: hyper + x and the Spaces menu run the `space` commands, as
/// `nailgun space … --prompts json` with their prompts answered by nailgun's picker, then show the space in Herdr.
package final class SpacesModule: Module {
  package static let name = "spaces"
  static let syncInterval: TimeInterval = 30 * 60
  static let pruneInterval: TimeInterval = 24 * 60 * 60
  static let renameCheckInterval: TimeInterval = 60

  private let context: ModuleContext
  private let queue = DispatchQueue(label: "nailgun.spaces")
  private var upkeepTimer: Timer?
  private var renameTimer: Timer?
  /// Sends the buffered prompts waiting for their agent to be idle, see `submitIdlePrompts`.
  private var promptsTimer: Timer?
  private let promptsQueue = DispatchQueue(label: "nailgun.spaces.prompts")
  /// The last error sending them, logged once rather than every check.
  private var promptsError: String?
  private var renames = HerdrRenames()
  private var prunedAt = Date.distantPast
  private var doneSuggestedAt = Date.distantPast
  /// The directories of the spaces root when last checked, to notice a space removed.
  private var spaceDirectories: Set<String>?
  private lazy var herdr = HerdrClient { message, level in Output.log(message, level: level, logger: Self.name) }

  package init(context: ModuleContext) {
    self.context = context
  }

  package func start() {
    promptsTimer = Timer.scheduledTimer(withTimeInterval: Self.promptsInterval, repeats: true) { [weak self] _ in
      self?.submitIdlePrompts()
    }
    handleMeshEvents()
    context.automation.register("spaces.command") { [weak self] _ in self?.pickCommand() }
    context.automation.register("spaces.reviews") { [weak self] _ in self?.pickReviewRequest() }
    context.automation.register("spaces.run") { [weak self] arguments in
      let strings = arguments.compactMap { argument -> String? in
        if case .string(let text) = argument {
          return text
        }
        return nil
      }
      self?.run(arguments: strings)
    }
    for command in SpaceCommands.all {
      context.automation.register("spaces.\(command.id)") { [weak self] _ in self?.run(command) }
    }
    upkeepTimer = Timer.scheduledTimer(withTimeInterval: Self.syncInterval, repeats: true) { [weak self] _ in
      self?.upkeep()
    }
    renameTimer = Timer.scheduledTimer(withTimeInterval: Self.renameCheckInterval, repeats: true) { [weak self] _ in
      self?.followHerdrRenames()
      self?.noticeRemovedSpaces()
    }
    followHerdrRenames()
  }

  /// Writes the new name of a Herdr space renamed in Herdr to its space's `space.yaml` `name`.
  private func followHerdrRenames() {
    queue.async { [self] in
      guard let layout = herdr.layout() else {
        return
      }
      let store = Self.store()
      let renamed = renames.renamed(in: layout) { directory in
        FileManager.default.fileExists(atPath: directory + "/" + Space.configFile) ? store.load(directory) : nil
      }
      for (space, name) in renamed {
        do {
          try store.rename(space, to: name)
          context.log("Renamed \(space.directory) to \(name), as in Herdr", logger: Self.name)
        } catch {
          context.log("Could not rename \(space.directory): \(error)", level: "error", logger: Self.name)
        }
      }
    }
  }

  /// Syncs every space unattended, reminds of the woken ones and completes the reminders of the removed ones, then
  /// once a day tells about the done ones (`sync --all` prints them), which "Remove a Done Space…" removes; once a day also deletes the expired archives and tells about the idle scratch spaces and
  /// the ones whose PRs are all merged, which "Remove Idle Scratch Spaces and Merged Ones…" removes.
  private func upkeep() {
    runCLI(["sync", "--all"], unattended: true) { [self] result in
      suggestClosing(result.stdout.split(separator: "\n").map(String.init))
      remindWoken()
      completeRemovedSpacesReminders()
    }
    DispatchQueue.global().async { [self] in
      let machines = SpaceMachines()
      let connected = machines.connected()
      Concurrent.perform(connected.count) { [self] index in
        do {
          try machines.run(on: connected[index], ["sync", "--all"], timeout: 600)
        } catch {
          context.log(
            "Could not sync the spaces of \(connected[index]): \(error)", level: "warning", logger: Self.name)
        }
      }
    }
    guard Date().timeIntervalSince(prunedAt) >= Self.pruneInterval else {
      return
    }
    prunedAt = Date()
    runCLI(["prune"], unattended: true) { result in
      let lines = result.stdout.split(separator: "\n")
      let idle = lines.filter { $0.hasPrefix("scratch\t") }.count
      let merged = lines.filter { $0.hasPrefix("merged\t") }.count
      let found = [
        idle > 0 ? "\(idle) idle scratch space\(idle == 1 ? "" : "s")" : nil,
        merged > 0 ? "\(merged) space\(merged == 1 ? "" : "s") with every PR merged" : nil,
      ].compactMap { $0 }
      if result.status == 0 && !found.isEmpty {
        Alert.show(
          found.joined(separator: ", ") + ": hyper + x, Remove Idle Scratch Spaces and Merged Ones…", seconds: 5)
      }
    }
  }

  /// Adds a reminder for each space the sync woke (`woken --json`, see `SpaceWakeReminders`), then forgets them
  /// (`woken --ack`) once added.
  private func remindWoken() {
    runCLI(["wake", "--pending", "--json"], unattended: true) { [self] result in
      guard result.status == 0, let reminders = SpaceWakeReminders.reminders(fromJSON: result.stdout),
        !reminders.isEmpty
      else {
        return
      }
      let list = context.settings.remindersList(for: .spaces)
      if context.settings.remindersDryRun {
        for reminder in reminders {
          context.log(
            "create\(ScheduleOutput.destination(list: list, dryRun: true)): "
              + reminder.title, logger: Self.name)
        }
        return
      }
      RemindersStore.apply(ReminderChanges(list: list, create: reminders)) {
        [self] outcome in
        switch outcome {
        case .success:
          runCLI(["wake", "--pending", "--ack"], unattended: true) { _ in }
        case .failure(let error):
          context.log("Could not remind the woken spaces: \(error)", level: "warning", logger: Self.name)
        }
      }
    }
  }

  /// Completes the reminders of the woken spaces removed since the last check, a directory of the spaces root gone.
  private func noticeRemovedSpaces() {
    queue.async { [self] in
      let root = Self.store().root
      let directories = Set((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? [])
      DispatchQueue.main.async { [self] in
        let removed = spaceDirectories.map { !$0.subtracting(directories).isEmpty } ?? false
        spaceDirectories = directories
        if removed {
          completeRemovedSpacesReminders()
        }
      }
    }
  }

  /// Completes the reminders of the woken spaces whose directory is gone (see `SpaceWakeReminders.ofRemovedSpaces`).
  private func completeRemovedSpacesReminders() {
    let list = context.settings.remindersList(for: .spaces)
    RemindersStore.fetch(list: list, prefix: "") { [self] result in
      switch result {
      case .success(let items):
        let gone = SpaceWakeReminders.ofRemovedSpaces(items) { FileManager.default.fileExists(atPath: $0) }
        guard !gone.isEmpty else {
          return
        }
        if context.settings.remindersDryRun {
          let names = items.filter { item in gone.contains { $0.id == item.id } }.map(\.name)
          context.log(
            "complete\(ScheduleOutput.destination(list: list, dryRun: true)): "
              + names.joined(separator: ", "), logger: Self.name)
          return
        }
        RemindersStore.apply(ReminderChanges(list: list, complete: gone)) { [self] outcome in
          if case .failure(let error) = outcome {
            context.log(
              "Could not complete the removed spaces' reminders: \(error)", level: "warning", logger: Self.name)
          }
        }
      case .failure(let error):
        context.log("Could not read the spaces' reminders: \(error)", level: "warning", logger: Self.name)
      }
    }
  }

  /// Suggests closing the done spaces at `paths`, at most once a day.
  private func suggestClosing(_ paths: [String]) {
    guard !paths.isEmpty, Date().timeIntervalSince(doneSuggestedAt) >= Self.pruneInterval else {
      return
    }
    doneSuggestedAt = Date()
    let names = paths.map { SpaceName.undated(URL(fileURLWithPath: $0).lastPathComponent) }
    context.log("Spaces to close: \(names.joined(separator: ", "))", logger: Self.name)
    Alert.show(
      "\(paths.count) space\(paths.count == 1 ? "" : "s") to close (\(names.joined(separator: ", "))): hyper + x, "
        + "Remove a Done Space…", seconds: 6)
  }

  /// The picker row of `space`: its name, then its directory and status mark.
  private static func row(_ space: Space, id: Int, settings: SpacesSettings) -> PickerRow {
    let mark = SpaceStatus.of(space, settings: settings).mark.map { " · \($0)" } ?? ""
    return PickerRow(text: space.displayName, subText: space.directory + mark, id: id)
  }

  /// How often the buffers waiting for their agent to be idle are checked.
  private static let promptsInterval: TimeInterval = 10

  /// Sends each idle agent its buffered prompts marked to go once it is idle (`space agents prompts submit
  /// --when-idle`, `PromptBufferFile.submitIdle`) on a queue of its own, then tells what was sent, and labels each agent
  /// with its unsent prompts (`PromptBufferFile.countLabels`) for Herdr to show.
  private func submitIdlePrompts() {
    promptsQueue.async { [weak self, context] in
      guard HcSocket.isAvailable else {
        return
      }
      do {
        let spaces = Self.store().list().map(\.path)
        let sent = try PromptBufferFile.submitIdle(
          spaces: spaces, terminals: { try HcSocket.terminals(labels: [:]) }, send: { try HcSocket.send($0, $1) })
        let labels = PromptBufferFile.countLabels(spaces: spaces, terminals: try HcSocket.terminals(labels: [:]))
        for (address, count) in labels {
          try HcSocket.label(address, [PromptBufferFile.countLabel: count])
        }
        DispatchQueue.main.async {
          self?.promptsError = nil
          for item in sent {
            let message =
              "Sent \(item.count) buffered prompt(s) to \(item.agent.program ?? "the agent") "
              + "\(item.agent.address), idle now"
            context.log(message, level: "info", logger: Self.name)
            Alert.show(message, seconds: 3)
          }
        }
      } catch {
        DispatchQueue.main.async {
          let message = "Could not send the buffered prompts waiting for an idle agent: \(error)"
          if self?.promptsError != message {
            self?.promptsError = message
            context.log(message, level: "error", logger: Self.name)
          }
        }
      }
    }
  }

  private static func store() -> SpaceStore {
    return SpaceStore(root: SpacesSettings.load().root)
  }

  /// Shows a picker of the space commands for the space of the focused window, see `SpaceCommands.offered`.
  private func pickCommand() {
    focusedSpace { [self] space in
      let placed = SpaceMenu.places(SpaceMenu.items(SpaceCommands.offered(inSpace: space != nil)))
      let commands = placed.map(\.command)
      let rows = placed.enumerated().map { index, entry in
        PickerRow(text: entry.command.title, subText: entry.place, id: index)
      }
      Picker.shared.show(
        PickerRequest(
          placeholder: space.map { "Space \($0.displayName)" } ?? "Spaces (the focused window is in no space)",
          rows: { query in rows.filter { FuzzyMatcher.matches($0.text + " " + ($0.subText ?? ""), query: query) } },
          onChoose: { [self] row, _ in
            if let row {
              run(commands[row.id], in: space)
            }
          }))
    }
  }

  /// Calls `completion` on the main queue with the space of what the focused window shows, nil when in none.
  private func focusedSpace(_ completion: @escaping (Space?) -> Void) {
    guard let window = Window.focused() else {
      completion(nil)
      return
    }
    context.contexts.windowContext(of: window) { [self] shown in
      guard let path = shown.path, path.hasPrefix("/") else {
        completion(nil)
        return
      }
      queue.async {
        let space = Self.store().which(path, homeRoot: false).first?.space
        DispatchQueue.main.async { completion(space) }
      }
    }
  }

  private func run(_ command: SpaceCommand) {
    focusedSpace { [self] space in run(command, in: space) }
  }

  /// Runs `space <arguments>`, e.g. `context add <url>` from the clipboard picker, its prompts (the space when not
  /// given) answered with the picker.
  private func run(arguments: [String]) {
    guard let first = arguments.first else {
      return
    }
    let id = ["pr", "context", "task"].contains(first) ? arguments.prefix(2).joined(separator: " ") : first
    let command = SpaceCommand(id: id, title: id, kind: .cli(arguments), needsSpace: false)
    runCLI(arguments + ["--prompts", "json"], starting: "Space \(id)…") { [self] result in
      finish(command, space: nil, result: result)
    }
  }

  /// Runs `command` on `space`, asking for its argument first when it needs one.
  private func run(_ command: SpaceCommand, in space: Space?) {
    guard let asks = command.asks else {
      perform(command, in: space, answer: nil)
      return
    }
    answer(PromptRequest(kind: .text, title: asks)) { [self] answer in
      if let text = answer.text, !text.isEmpty {
        perform(command, in: space, answer: text)
      }
    }
  }

  private func perform(_ command: SpaceCommand, in space: Space?, answer: String?) {
    switch command.kind {
    case .open:
      openSpace()
    case .terminal(let alias):
      guard let space else {
        pickSpace { [self] picked in perform(command, in: picked, answer: answer) }
        return
      }
      let progress = SpaceProgress("\(command.title) in \(space.displayName)…")
      queue.async { [self] in
        let terminal = herdr.open(in: space, directory: space.path, argv: ["/bin/zsh", "-ic", "\(alias); exec zsh -i"])
        DispatchQueue.main.async { [self] in
          progress.close()
          if terminal == nil {
            Alert.show("Spaces: could not open Herdr, see logs")
          } else {
            activateHerdr()
          }
        }
      }
    case .cli:
      let arguments = command.arguments(space: space?.path, answer: answer)
      guard command.id == "cd", NSWorkspace.shared.frontmostApplication?.bundleIdentifier == HerdrModule.bundleID
      else {
        runCLI(arguments, starting: command.title) { [self] result in finish(command, space: space, result: result) }
        return
      }
      // With Herdr in front, `space cd` starts in the space of its focused terminal.
      queue.async { [self] in
        let terminal = herdr.focusedTerminal()
        DispatchQueue.main.async { [self] in
          runCLI(command.arguments(arguments, startingAt: terminal), starting: command.title) { [self] result in
            finish(command, space: space, result: result)
          }
        }
      }
    }
  }

  /// Tells how `command` went, then shows the space it made or moved to in Herdr.
  private func finish(_ command: SpaceCommand, space: Space?, result: SpaceCommandResult) {
    let last = result.reports.last { !$0.hasSuffix("…") } ?? ""
    guard result.status == 0 else {
      if !last.hasPrefix("Cancelled") && !last.isEmpty {
        Alert.show("Space \(command.id): \(last)", seconds: 4)
      }
      return
    }
    switch command.id {
    case "create", "create-from-checkout":
      if !last.isEmpty {
        Alert.show(last, seconds: 3)
      }
      // `create --show` showed its Herdr space and started its agent there.
      activateHerdr()
    case "review", "checkout", "restore", "move", "prs checkout", "create review", "repositories move":
      if !last.isEmpty {
        Alert.show(last, seconds: 3)
      }
      if let path = result.path {
        showInHerdr(path)
      }
    case "rename", "rename-directory", "sync":
      if let space, let path = result.path, path != space.path {
        followRename(of: space, to: path)
      } else if command.id == "sync" {
        Alert.show(last.isEmpty ? "Space sync: done" : last)
      }
    case "cd":
      // `space cd` brought Herdr to the front itself when it acted there, else opened a file or a URL.
      break
    case "rm":
      Alert.show("Archived \(space?.displayName ?? "the space")")
    case "rm-done":
      if let archived = result.path {
        let removed = Space(path: Self.store().root + "/" + URL(fileURLWithPath: archived).lastPathComponent)
        Alert.show("Archived \(removed.displayName)")
      }
    default:
      Alert.show(last.isEmpty ? "Space \(command.id): done" : last)
    }
  }

  /// Runs `nailgun space <arguments>` from the home directory in the background, answering its JSON prompts with the
  /// picker (none when `unattended`: its input is closed), and calls `completion` on the main queue once it exits.
  /// Lets the other machines of the mesh read the spaces and their agents, sync them, and prompt an agent.
  private func handleMeshEvents() {
    let commands: [(event: String, summary: String, arguments: [String])] = [
      ("space.list", "Lists the spaces.", ["list"]),
      ("space.status", "Tells each space's tasks, PRs, status and what to do next.", ["status", "--no-sync"]),
      ("space.sync", "Syncs every space: tasks, PRs, contexts and Herdr.", ["sync", "--all"]),
      (
        "herdr.putBack", "Shows the terminals of the spaces in no pane, e.g. a new shell of the phone.",
        ["herdr", "put-back"]
      ),
    ]
    for command in commands {
      let info = MeshEventInfo(event: command.event, summary: command.summary, reply: "What it printed")
      context.mesh.handle(info) { [weak self] _, from, reply in
        self?.context.log("\(command.event) for \(from)", logger: Self.name)
        self?.runCLI(command.arguments, unattended: true) { reply(Self.lines($0)) }
      }
    }
    let agents = MeshEventInfo(
      event: "space.agents", summary: "Lists the agents running in Herdr, with their space and status.",
      reply: "One line per agent: its address, space, program and status")
    context.mesh.handle(agents) { [weak self] _, _, reply in
      self?.runCLI(["herdr", "layout", "--json"], unattended: true) { result in
        reply(SpaceMeshAgents.lines(layout: Data(result.stdout.utf8)))
      }
    }
    let panes = MeshEventInfo(
      event: HerdrPanes.event, summary: "Lists the panes of the Herdr window, by space and tab.",
      reply: "One line per pane: its space, tab, terminal, title and status, tab-separated", offered: false)
    context.mesh.handle(panes, quiet: true) { [weak self] _, _, reply in
      self?.runCLI(["herdr", "layout", "--json"], unattended: true) { result in
        reply(HerdrPanes.lines(layout: Data(result.stdout.utf8)))
      }
    }
    let read = MeshEventInfo(
      event: HerdrPanes.readEvent, summary: "Tells the screen of a Herdr terminal.",
      arguments: [.init(name: "terminal", summary: "Its address")], reply: "The last lines of its screen",
      offered: false)
    context.mesh.handle(read, quiet: true) { arguments, _, reply in
      guard let terminal = arguments.first, MeshAgent.isAddress(terminal) else {
        reply(["herdr.read takes a terminal"])
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        struct Read: Decodable { var text: String }
        let lines = Result {
          try HcSocket.call("terminal.read", params: ["terminal": terminal], as: Read.self)
        }.map { HerdrPanes.screen($0.text) }
        DispatchQueue.main.async {
          switch lines {
          case .success(let lines): reply(lines)
          case .failure(let error): reply(["Could not read \(terminal): \(error)"])
          }
        }
      }
    }
    let send = MeshEventInfo(
      event: "space.agents.send", summary: "Types a prompt with Enter into an agent.",
      arguments: [
        .init(name: "agent", summary: "Its address", listedBy: "space.agents"),
        .init(name: "text", summary: "The prompt"),
      ],
      reply: "What it printed")
    context.mesh.handle(send) { [weak self] arguments, from, reply in
      let agent = MeshEventInfo.Argument.value(ofListed: arguments.first ?? "")
      guard arguments.count >= 2, !agent.isEmpty, !arguments[1].isEmpty
      else {
        reply(["space.agents.send takes an agent and a prompt"])
        return
      }
      self?.context.log("Prompting \(agent) for \(from)", logger: Self.name)
      self?.runCLI(["agents", "send", "--agent", agent, "--", arguments[1]], unattended: true) {
        reply(Self.lines($0))
      }
    }
  }

  /// The lines a command printed, its reports after them, for a mesh reply.
  private static func lines(_ result: SpaceCommandResult) -> [String] {
    let lines = result.stdout.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    return (lines.last == "" ? Array(lines.dropLast()) : lines) + result.reports
  }

  /// Unless `unattended`, an alert shows what it is doing: `starting`, then each line it reports.
  private func runCLI(
    _ arguments: [String], unattended: Bool = false, starting: String? = nil,
    completion: @escaping (SpaceCommandResult) -> Void
  ) {
    let progress = unattended ? nil : SpaceProgress(starting ?? "space \(arguments.first ?? "")…")
    let completion: (SpaceCommandResult) -> Void = { result in
      progress?.close()
      completion(result)
    }
    guard let binary = Bundle.main.executablePath else {
      return
    }
    context.log("space \(arguments.joined(separator: " "))", logger: Self.name)
    DispatchQueue.global().async { [self] in
      let process = Process()
      process.executableURL = URL(fileURLWithPath: binary)
      process.arguments = ["space"] + arguments
      process.currentDirectoryURL = URL(fileURLWithPath: Paths.expand("~"))
      let input = Pipe()
      let output = Pipe()
      let errors = Pipe()
      process.standardInput = input
      process.standardOutput = output
      process.standardError = errors
      do {
        try process.run()
      } catch {
        context.log("Could not run space: \(error)", level: "error", logger: Self.name)
        DispatchQueue.main.async { completion(SpaceCommandResult(status: 1, stdout: "", reports: ["\(error)"])) }
        return
      }
      if unattended {
        try? input.fileHandleForWriting.close()
      }
      var stdout = Data()
      let reading = DispatchGroup()
      reading.enter()
      DispatchQueue.global().async {
        stdout = output.fileHandleForReading.readDataToEndOfFile()
        reading.leave()
      }
      var reports: [String] = []
      let tabbed = TabbedPromptBox()
      var buffer = Data()
      while true {
        let chunk = errors.fileHandleForReading.availableData
        if chunk.isEmpty {
          break
        }
        buffer.append(chunk)
        while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
          let line = String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self)
          buffer.removeSubrange(buffer.startIndex...newline)
          if let request = PromptProtocol.request(in: line), request.tabs != nil {
            DispatchQueue.main.async {
              progress?.hide()
              let send = { (line: String) in
                _ = try? input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))
              }
              let prompt = SpaceTabbedPrompt(request, send: send)
              tabbed.prompt = prompt
              prompt.show { answer in
                tabbed.prompt = nil
                progress?.resume()
                send(PromptProtocol.line(answer))
              }
            }
          } else if let detail = PromptProtocol.detail(in: line) {
            DispatchQueue.main.async { tabbed.prompt?.received(detail) }
          } else if let request = PromptProtocol.request(in: line) {
            DispatchQueue.main.async { progress?.hide() }
            let reply = waitForAnswer(request)
            DispatchQueue.main.async { progress?.resume() }
            input.fileHandleForWriting.write(Data((PromptProtocol.line(reply) + "\n").utf8))
          } else if !line.isEmpty {
            reports.append(line)
            context.log(line, logger: Self.name)
            DispatchQueue.main.async { progress?.show(line) }
          }
        }
      }
      DispatchQueue.main.async {
        if tabbed.prompt != nil {
          Picker.shared.cancel()
        }
      }
      process.waitUntilExit()
      reading.wait()
      let result = SpaceCommandResult(
        status: process.terminationStatus, stdout: String(decoding: stdout, as: UTF8.self), reports: reports)
      DispatchQueue.main.async { completion(result) }
    }
  }

  /// Asks `request` with the picker from a background thread, waiting for the answer.
  private func waitForAnswer(_ request: PromptRequest) -> PromptAnswer {
    let done = DispatchSemaphore(value: 0)
    let box = AnswerBox()
    DispatchQueue.main.async { [self] in
      answer(request) { answer in
        box.answer = answer
        done.signal()
      }
    }
    done.wait()
    return box.answer
  }

  /// Asks `request` with the picker, calling `completion` with the answer, an empty one when cancelled.
  private func answer(_ request: PromptRequest, completion: @escaping (PromptAnswer) -> Void) {
    let lines = request.title.split(separator: "\n", maxSplits: 1).map(String.init)
    let placeholder = lines.first ?? request.title
    let message =
      lines.count > 1 ? lines[1] : ContextLinks.urls(in: placeholder).isEmpty ? nil : placeholder
    switch request.kind {
    case .pick:
      let items = request.items ?? []
      let marked = Set(request.preselected ?? [])
      let rows = PickerMarks.markedFirst(Array(items.indices), marked: marked).map {
        PickerRow(text: items[$0], id: $0)
      }
      var picker = PickerRequest(
        placeholder: placeholder, rows: { query in rows.filter { FuzzyMatcher.matches($0.text, query: query) } },
        onChoose: { row, _ in completion(PromptAnswer(picked: row.map { [$0.id] })) }, message: message)
      if request.multiple == true {
        picker.onChooseMany = { picked in completion(PromptAnswer(picked: picked.map(\.id))) }
        picker.marked = marked
        picker.message =
          (message.map { $0 + "\n" } ?? "")
          + "⇥ marks or unmarks, ⇧⇥ marks all or none, ⌘R inverts, ⏎ picks the marked ones"
      }
      let keys = request.keys ?? []
      picker.keyActions = keys.map { key in
        PickerKeyAction(
          key: key.key, modifiers: .command, applies: { _ in true },
          run: { row in
            completion(PromptAnswer(picked: Picker.shared.marked.sorted(), key: key.key, highlighted: row.id))
          })
      }
      if !keys.isEmpty {
        picker.message =
          (picker.message.map { $0 + "\n" } ?? "")
          + keys.map { "⌘\($0.key.uppercased()) \($0.title)" }.joined(separator: ", ")
      }
      Picker.shared.show(picker)
    case .text:
      Picker.shared.show(
        PickerRequest(
          placeholder: placeholder, query: request.initial ?? "",
          rows: { query in [PickerRow(text: query.isEmpty ? "(empty)" : query, subText: "⏎ uses this text", id: 0)] },
          onChoose: { row, query in completion(row == nil ? PromptAnswer() : PromptAnswer(text: query)) },
          message: message))
    case .confirm:
      Dialog.shared.show(
        DialogRequest(
          title: placeholder, message: message, buttons: ["No", "Yes"],
          defaultButton: request.defaultAnswer ?? true ? 1 : 0, cancelButton: nil,
          onChoose: { button in completion(PromptAnswer(confirmed: button.map { $0 == 1 })) }))
    }
  }

  /// Picks a space, most recent first, calling `completion` with it.
  private func pickSpace(_ completion: @escaping (Space) -> Void) {
    queue.async {
      let settings = SpacesSettings.load()
      let spaces = SpaceStore(root: settings.root).list()
      let rows = spaces.enumerated().map { Self.row($1, id: $0, settings: settings) }
      DispatchQueue.main.async {
        Picker.shared.show(
          PickerRequest(
            placeholder: "Space",
            rows: { query in rows.filter { FuzzyMatcher.matches($0.text + " " + ($0.subText ?? ""), query: query) } },
            onChoose: { row, _ in
              if let row {
                completion(spaces[row.id])
              }
            }))
      }
    }
  }

  /// Picks one of the pull requests awaiting my review (`GitHubReviews.defaultQuery`), then shows its review space in
  /// Herdr, created first when it has none.
  private func pickReviewRequest() {
    let progress = SpaceProgress("Looking for the review requests…")
    queue.async { [self] in
      defer { DispatchQueue.main.async { progress.close() } }
      let ignored = context.settings.value("githubIgnoredRepositories", as: [String].self)?.joined(separator: ",") ?? ""
      let requests: [PullRequest]
      do {
        requests = try GitHubReviews.search(
          GitHubClient.api(), query: GitHubReviews.defaultQuery, ignoredRepositories: ignored)
      } catch {
        context.log("Could not search the review requests: \(error)", level: "error", logger: Self.name)
        DispatchQueue.main.async { Alert.show("Could not search the review requests") }
        return
      }
      let store = Self.store()
      let spaces = requests.map { request in
        SpaceReview.reference(request.url).flatMap { SpaceReview.existing($0, in: store) }
      }
      DispatchQueue.main.async { [self] in
        guard !requests.isEmpty else {
          Alert.show("No review requests")
          return
        }
        let rows = requests.enumerated().map { index, request in
          PickerRow(
            text: "\(request.repository.nameWithOwner)#\(request.number) \(request.title)",
            subText: "@\(request.author.login)" + (spaces[index].map { " · \($0.directory)" } ?? " · no review space"),
            id: index)
        }
        Picker.shared.show(
          PickerRequest(
            placeholder: "Review requests",
            rows: { query in rows.filter { FuzzyMatcher.matches($0.text + " " + ($0.subText ?? ""), query: query) } },
            onChoose: { [self] row, _ in
              guard let row else {
                return
              }
              if let space = spaces[row.id] {
                showInHerdr(space.path)
              } else {
                run(arguments: ["create", "review", requests[row.id].url])
              }
            }))
      }
    }
  }

  /// Picks a space of this Mac or of a machine `hc` reaches (`<machine>:` before its name), then shows it in Herdr.
  private func openSpace() {
    let progress = SpaceProgress("Listing the spaces of every machine…")
    queue.async { [self] in
      defer { DispatchQueue.main.async { progress.close() } }
      let settings = SpacesSettings.load()
      let local = SpaceStore(root: settings.root).list()
      let remote = SpaceMachines().all()
      var rows = local.enumerated().map { Self.row($1, id: $0, settings: settings) }
      var picks: [(machine: String?, path: String)] = local.map { (nil, $0.path) }
      for (machine, spaces) in remote {
        guard let spaces else {
          rows.append(PickerRow(text: "\(machine): unreachable", id: picks.count))
          picks.append((machine, ""))
          continue
        }
        for space in spaces {
          rows.append(PickerRow(text: "\(machine): \(space.name)", subText: space.directory, id: picks.count))
          picks.append((machine, space.path))
        }
      }
      DispatchQueue.main.async { [self] in
        Picker.shared.show(
          PickerRequest(
            placeholder: "Open a space",
            rows: { query in rows.filter { FuzzyMatcher.matches($0.text + " " + ($0.subText ?? ""), query: query) } },
            onChoose: { [self] row, _ in
              guard let row, !picks[row.id].path.isEmpty else {
                return
              }
              let pick = picks[row.id]
              if let machine = pick.machine {
                showInHerdr(pick.path, on: machine)
              } else {
                showInHerdr(pick.path)
              }
            }))
      }
    }
  }

  /// Shows the Herdr space of the space at `path` on `machine`, else opens one there named after its directory.
  private func showInHerdr(_ path: String, on machine: String) {
    let name = SpaceName.undated(URL(fileURLWithPath: path).lastPathComponent)
    let progress = SpaceProgress("Opening \(machine): \(name) in Herdr…")
    queue.async { [self] in
      defer { DispatchQueue.main.async { progress.close() } }
      let existing = herdr.layout()?.spaces.first { $0.machine == machine && $0.directory == path }
      if let id = existing?.id {
        herdr.doCommand("space.select", flags: ["--id", id])
      } else {
        let output = herdr.doCommand("space.new", arguments: ["name": name, "folder": path, "machine": machine])
        let decoded = output.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        if let terminal = decoded?["terminal"] as? String {
          _ = try? HcSocket.label(terminal, ["jm.space": path])
        } else {
          context.log("Herdr did not open \(machine):\(path): \(output ?? "")", level: "error", logger: Self.name)
        }
      }
      DispatchQueue.main.async { [self] in activateHerdr() }
    }
  }

  /// Shows the Herdr space of the space at `path`, else opens one on it with a shell labeled with it, in its `start`
  /// directory (a review space's PR worktree), offering to resume its last sessions (`space show`).
  private func showInHerdr(_ path: String) {
    runCLI(
      ["show", path, "--prompts", "json"],
      starting: "Opening \(SpaceName.undated(URL(fileURLWithPath: path).lastPathComponent)) in Herdr…"
    ) { [self] result in
      if result.status != 0 {
        context.log(
          "space show \(path) failed: \(result.reports.joined(separator: "; "))", level: "error", logger: Self.name)
      }
      activateHerdr()
    }
  }

  /// Renames the Herdr space of `space`, whose directory was renamed to `path`, after the renamed space (Herdr keeps its
  /// old directory), then shows it.
  private func followRename(of space: Space, to path: String) {
    queue.async { [self] in
      let renamed = Self.store().load(path)
      if renamed.displayName != space.displayName,
        let id = HerdrSpaceFinder.herdrSpace(of: space, in: herdr.layout())?.id
      {
        herdr.doCommand("space.rename", arguments: ["id": id, "name": renamed.displayName])
      }
      DispatchQueue.main.async { [self] in
        Alert.show("Renamed \(space.displayName) to \(renamed.displayName)")
        showInHerdr(path)
      }
    }
  }

  private func activateHerdr() {
    NSWorkspace.shared.runningApplications.first { $0.localizedName == "Herdr" }?.activate()
  }
}

/// The pick among tabs a command run from the UI shows, which its details lines go to. Main thread only.
private final class TabbedPromptBox: @unchecked Sendable {
  var prompt: SpaceTabbedPrompt?
}

/// The answer a background thread waits for.
private final class AnswerBox: @unchecked Sendable {
  var answer = PromptAnswer()
}

/// The alert of a space command run from the UI, showing its latest report until it exits.
private final class SpaceProgress {
  /// Seconds an alert stays up when the command reports nothing more.
  private static let seconds: TimeInterval = 600
  private var alert: Alert?
  private var message: String
  private var closed = false
  private var hidden = false

  init(_ message: String) {
    self.message = message
    show(message)
  }

  /// Replaces the alert with `message`, kept hidden while a prompt shows.
  func show(_ message: String) {
    self.message = message
    guard !closed, !hidden else {
      return
    }
    alert?.close()
    alert = Alert.show(message, seconds: Self.seconds)
  }

  /// Hides the alert while a prompt shows.
  func hide() {
    hidden = true
    alert?.close()
    alert = nil
  }

  /// Shows the latest message again once the prompt is answered.
  func resume() {
    hidden = false
    show(message)
  }

  func close() {
    closed = true
    alert?.close()
    alert = nil
  }
}
