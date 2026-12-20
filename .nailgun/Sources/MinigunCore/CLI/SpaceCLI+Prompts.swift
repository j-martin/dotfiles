import Foundation

extension SpaceCLI {
  /// Runs `space agents prompts <add|list|submit|delete|deliver>` on the prompts buffered for the agents of a space,
  /// its `prompts.yaml` (`PromptBuffer`), the buffer hyper+shift+i fills too: `list` without a command.
  static func dispatchPrompts(_ arguments: [String], settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let verb = arguments.first.flatMap { $0.hasPrefix("-") ? nil : $0 } ?? "list"
    let parsed = try parseArguments(Array(arguments.first == verb ? arguments.dropFirst() : arguments[...]))
    if verb == "deliver" {
      return try submitIdlePrompts(spaces: SpaceStore(root: settings.root).list().map(\.path))
    }
    let space = try promptSpace(parsed, settings: settings, prompter: prompter)
    let file = PromptBufferFile(space: space.path)
    switch verb {
    case "add":
      let text = try promptText(parsed, title: "Prompt to buffer in \(space.displayName)", prompter: prompter)
      let agent = try promptAgent(try pickAgent(of: space, arguments: parsed, prompter: prompter))
      try file.add(text, for: agent)
      let buffer = try file.load()
      let count = buffer.flatMap { buffer in buffer.group(for: agent).map { buffer.groups[$0].unsent.count } } ?? 1
      printError("Buffered for \(agent.program ?? "the agent") \(agent.address): \(count) unsent")
      if parsed.flag("when-idle") {
        try submitWhenIdle(file, agent: agent)
      }
    case "list":
      let buffer = try file.load() ?? PromptBuffer()
      if parsed.flag("json") {
        printJSON(buffer.groups)
        return 0
      }
      let live = (try? HcSocket.terminals(labels: [:])) ?? []
      let lines = promptLines(buffer, live: live)
      if lines.isEmpty {
        printError("No unsent prompts buffered in \(space.displayName)")
      }
      print(lines.joined(separator: "\n"), terminator: lines.isEmpty ? "" : "\n")
    case "submit":
      let agent = try bufferedAgent(of: space, file: file, arguments: parsed, prompter: prompter)
      if parsed.flag("when-idle") {
        try submitWhenIdle(file, agent: agent)
        return 0
      }
      guard let buffer = try file.load(), let group = buffer.group(for: agent), !buffer.groups[group].unsent.isEmpty
      else {
        throw SpaceStore.Failure(description: "No unsent prompts buffered for \(agent.address)")
      }
      let unsent = buffer.groups[group].unsent
      try HcSocket.send(agent.address, PromptBuffer.message(unsent))
      try file.markSent(unsent.count, for: agent)
      printError("Sent \(unsent.count) buffered prompt(s) to \(agent.program ?? "the agent") \(agent.address)")
    case "delete":
      let agent = try bufferedAgent(of: space, file: file, arguments: parsed, prompter: prompter)
      try file.discard(for: agent)
      printError("Discarded the unsent prompts of \(agent.address)")
    default:
      throw SpaceStore.Failure(description: "Unknown prompts command: \(verb)")
    }
    return 0
  }

  /// Returns the space of `--space`, else the one holding the current directory, else the one the Herdr terminal is
  /// labeled with (`jm.space`), else the `root: ~` one holding the directory (the dotfiles), the undated ones included,
  /// else the one picked: the space whose agents the caller most likely means.
  private static func promptSpace(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Space
  {
    if arguments.value("space") == nil, !arguments.flag("all") {
      let store = SpaceStore(root: settings.root)
      let directory = FileManager.default.currentDirectoryPath
      if let holding = store.holding(directory) {
        return holding
      }
      let terminal = ProcessInfo.processInfo.environment["HC_TERMINAL_ID"] ?? ""
      if !terminal.isEmpty, HcSocket.isAvailable,
        let label = (try? HcSocket.terminal(terminal))?.details.labels?["jm.space"],
        let labeled = store.list().first(where: { $0.path == label })
      {
        return labeled
      }
      let home = store.which(directory, homeRoot: true)
      if home.count == 1 {
        return home[0].space
      }
    }
    return try currentSpace(arguments, settings: settings, prompter: prompter)
  }

  /// Returns the buffer's agent for the live agent `agent` of a space.
  private static func promptAgent(_ agent: SpaceAgent) throws -> PromptAgent {
    guard let terminal = try HcSocket.terminals(labels: [:]).first(where: { $0.address == agent.address }) else {
      throw SpaceStore.Failure(description: "The agent \(agent.address) is gone")
    }
    return PromptAgent.of(terminal)
  }

  /// Returns the agent of `space` named by `--agent`, else the only one with unsent prompts, else the one picked.
  private static func bufferedAgent(
    of space: Space, file: PromptBufferFile, arguments: Arguments, prompter: Prompter
  ) throws -> PromptAgent {
    if arguments.value("agent") != nil {
      return try promptAgent(try pickAgent(of: space, arguments: arguments, prompter: prompter))
    }
    let buffer = try file.load() ?? PromptBuffer()
    let live = try HcSocket.terminals(labels: [:]).map(PromptAgent.of)
    let waiting = live.filter { agent in buffer.group(for: agent).map { !buffer.groups[$0].unsent.isEmpty } ?? false }
    guard !waiting.isEmpty else {
      throw SpaceStore.Failure(
        description: "No live agent of \(space.displayName) has unsent prompts (gone agents' are in hyper+shift+i)")
    }
    if waiting.count == 1 {
      return waiting[0]
    }
    let labels = waiting.map { agent in
      "\(agent.program ?? "agent") \(agent.address) · \(buffer.group(for: agent).map { buffer.groups[$0].unsent.count } ?? 0) unsent"
    }
    return waiting[try prompter.pickOne("Agent of \(space.displayName)", items: labels)]
  }

  /// Marks the buffer of `agent` to be sent once it is idle, sending it now when it already is.
  private static func submitWhenIdle(_ file: PromptBufferFile, agent: PromptAgent) throws {
    try file.submitWhenIdle(true, for: agent)
    printError("Sent once \(agent.address) is idle (nailgun checks every few seconds, or space agents prompts deliver)")
    _ = try submitIdlePrompts(spaces: [file.space])
  }

  /// Sends the buffers marked `submitWhenIdle` of `spaces` to their agents that are idle, telling what was sent.
  static func submitIdlePrompts(spaces: [String]) throws -> Int32 {
    guard HcSocket.isAvailable else {
      throw SpaceStore.Failure(description: "Sending prompts needs Herdr, and Herdr is not running")
    }
    let sent = try PromptBufferFile.submitIdle(
      spaces: spaces, terminals: { try HcSocket.terminals(labels: [:]) }, send: { try HcSocket.send($0, $1) })
    for item in sent {
      printError("Sent \(item.count) buffered prompt(s) to \(item.agent.program ?? "the agent") \(item.agent.address)")
    }
    return 0
  }

  /// Returns the lines `space agents prompts list` prints: each agent with unsent prompts, live (its address and
  /// status) or gone, then its prompts numbered from 1, the first line of each.
  static func promptLines(_ buffer: PromptBuffer, live: [HcCoreTerminal]) -> [String] {
    var lines: [String] = []
    for group in buffer.groups where !group.unsent.isEmpty {
      let terminal = live.first { group.matches(PromptAgent.of($0)) }
      let who = terminal.map { "\($0.address) (\($0.status?.state ?? "?"))" } ?? "\(group.agent.session) (gone)"
      let program = group.agent.name.isEmpty ? "agent" : group.agent.name
      lines.append("\(program) \(who)" + (group.submitWhenIdle ? " · sent once idle" : ""))
      for (index, prompt) in group.unsent.enumerated() {
        let first = prompt.prompt.components(separatedBy: .newlines).first ?? ""
        lines.append("  \(index + 1). \(first)" + (prompt.prompt.contains("\n") ? " …" : ""))
      }
    }
    return lines
  }
}
