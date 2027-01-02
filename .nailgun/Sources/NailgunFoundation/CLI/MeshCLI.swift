import Foundation

#if canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

/// `mesh <command>`: the machines whose nodes link over ssh to share events, e.g. pausing the music everywhere,
/// the same in `nailgun` and `nailgun-core`. On a Mac, nailgun's daemon runs this machine's node; elsewhere `mesh run` does.
public enum MeshCLI {
  /// Prints whether the keyboard and mouse are shared and with which machines; with `on` or `off`, turns the sharing
  /// so; with `place`, places a Mac beside this one (picked in nailgun without a machine and a side). `daemon` runs the
  /// daemon's action doing it; nil has no daemon to share them.
  private static func shareInput(
    _ arguments: [String], program: String, daemon: ((String, [String]) -> Void)?
  ) throws -> Int32 {
    guard let daemon else {
      return fail("Only nailgun's Mac app shares the keyboard and mouse: `nailgun mesh input`.")
    }
    let store = MeshInputStore()
    switch arguments.first {
    case nil:
      let settings = (try MeshInputSettings.load() ?? MeshInputSettings()).placing(store.neighbors)
      print((store.isOff ? "Off, until `\(program) input on`" : "On") + "\n" + settings.text())
      return 0
    case "on", "off":
      let on = arguments.first == "on"
      try store.set(off: !on)
      daemon(on ? "mesh.input.on" : "mesh.input.off", [])
      SpaceCLI.printError(
        on
          ? "Sharing the keyboard and mouse with the machines beside this one."
          : "Stopped sharing the keyboard and mouse.")
      return 0
    case "place":
      let rest = Array(arguments.dropFirst())
      let sides = MeshInputSettings.Side.allCases.map(\.rawValue) + ["none"]
      guard rest.isEmpty || (rest.count == 2 && sides.contains(rest[1])) else {
        return fail("Usage: \(program) input place [<machine> <\(sides.joined(separator: "|"))>]")
      }
      daemon("mesh.input.place", rest)
      return 0
    default:
      return fail("Usage: \(program) input [on|off|place [<machine> <side>]]")
    }
  }

  /// Runs `arguments` (without `mesh`), printing to stdout and stderr; returns the exit status.
  /// `copy` puts text on the clipboard, e.g. the command joining a pairing, when the program can (the full nailgun);
  /// `switched` tells the process running the node (nailgun's daemon) that `start` or `stop` (`true`) changed it;
  /// `daemon` runs an action of nailgun's daemon with its arguments (the keyboard, mouse and clipboard sharing), nil
  /// where no daemon shares them (`nailgun-core`).
  public static func run(
    _ arguments: [String], program: String, copy: ((String) -> Void)? = nil,
    switched: ((_ stopped: Bool) -> Void)? = nil, daemon: ((_ action: String, _ arguments: [String]) -> Void)? = nil
  ) -> Int32 {
    let arguments = commandTree.expand(OutputFormat.extractOrExit(arguments))
    switch commandTree.dispatch(arguments, program: program) {
    case .help(let text, let status):
      print(text)
      return status
    case .unknown(let text):
      return fail(text)
    case .run:
      break
    }
    let command = arguments.first
    let rest = Array(arguments.dropFirst())
    do {
      switch command {
      case "status":
        if rest.contains("--watch") {
          watchStatus(json: rest.contains("--json"))
        }
        let status = try Spinner.loading("the mesh status") { try fullStatus() }
        if rest.contains("--short") {
          print(status.text())
          return 0
        }
        let report = Spinner.loading("the events and builds of each machine") { nodeReport(status) }
        if rest.contains("--json") {
          let encoder = JSONEncoder()
          encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
          OutputFormat.print(json: try encoder.encode(report))
        } else {
          print(try report.yaml(), terminator: "")
        }
        return 0
      case "herdr":
        return try herdr(rest)
      case "list":
        return try list(socketPath: MeshSettings.socketPath)
      case "list-event-types":
        return try listEventTypes(socketPath: MeshSettings.socketPath)
      case "rsync":
        return try rsync(rest, socketPath: MeshSettings.socketPath)
      case "rsync-live":
        return try rsyncLive(rest)
      case "private":
        return try syncPrivate(rest)
      case "send":
        return try sendCommand(rest, program: program)
      case "sync":
        return try sync(rest)
      case "pair":
        return try pair(rest, program: program, copy: copy)
      case "bootstrap":
        return try bootstrap(rest, program: program)
      case "name":
        return try name(rest)
      case "input":
        return try shareInput(rest, program: program, daemon: daemon)
      case "ssh":
        return try ssh(rest, socketPath: MeshSettings.socketPath)
      case "clipboard":
        guard let daemon else {
          return fail("Only nailgun's Mac app shares the clipboard: `nailgun mesh clipboard`.")
        }
        daemon("mesh.clipboard.pull", [])
        return 0
      case "start", "stop":
        let stopped = command == "stop"
        try MeshNodeSwitch().set(stopped: stopped)
        switched?(stopped)
        SpaceCLI.printError(
          stopped
            ? "Stopped the mesh node here, until `\(program) start`."
            : "Started the mesh node here: it runs from now on.")
        return 0
      case "serve":
        return try serve()
      case "run":
        return try runNode()
      default:
        return 1
      }
    } catch {
      return fail("\(error)")
    }
  }

  /// Returns the machines `mesh ssh` opens a shell on, see `MeshSSH.targets`: the hosts of the setting, the machines
  /// whose tunnel opens here when the node answers, and the others the mesh's ssh config reaches (`MeshSSHConfig`).
  public static func sshTargets(socketPath: String = MeshSettings.socketPath) throws -> [MeshSSH.Target] {
    let hosts = try MeshSettings.load()?.hosts ?? []
    let here = (try? status(socketPath: socketPath))?.name
    let reach = here.flatMap { reach(here: $0, socketPath: socketPath) } ?? [:]
    let aliases = MeshSSHConfig.machines(
      in: (try? String(contentsOfFile: MeshSSHConfig.path, encoding: .utf8)) ?? "")
    return MeshSSH.targets(hosts: hosts, reach: reach, aliases: aliases.filter { $0 != here })
  }

  /// Runs `ssh [<machine> [command...]]`: replaces this process with the ssh to the machine, named or the only one
  /// matching the name, else picked among `sshTargets` (taken at once when it is the only one).
  private static func ssh(_ arguments: [String], socketPath: String) throws -> Int32 {
    let targets = try Spinner.loading("the machines of the mesh") { try sshTargets(socketPath: socketPath) }
    guard !targets.isEmpty else {
      return fail("No other machine in the mesh to open a shell on")
    }
    let target: MeshSSH.Target
    if let name = arguments.first {
      let matching = targets.filter { FuzzyMatcher.matches($0.machine, query: name) }
      guard let named = targets.first(where: { $0.machine == name }) ?? (matching.count == 1 ? matching[0] : nil)
      else {
        return fail("No machine \(name) in the mesh: \(targets.map(\.machine).joined(separator: ", "))")
      }
      target = named
    } else if targets.count == 1 {
      target = targets[0]
    } else {
      target = targets[try TerminalPrompter().pickOne("Open a shell on", items: targets.map(\.label))]
    }
    let argv = ["ssh"] + target.arguments + arguments.dropFirst()
    SpaceCLI.printError("ssh \(target.arguments.joined(separator: " ")) (\(target.machine))")
    var cArguments = argv.map { strdup($0) } + [nil]
    execvp("ssh", &cArguments)
    return fail("Could not run ssh: \(String(cString: strerror(errno)))")
  }

  /// Returns the status of this machine's node with the sshr tunnels open here and how it reaches the other
  /// machines through theirs.
  public static func fullStatus(socketPath: String = MeshSettings.socketPath) throws -> MeshStatus {
    if MeshNodeSwitch().isStopped {
      throw MeshFailure(description: "The mesh node is stopped here: `mesh start` starts it")
    }
    var status = try status(socketPath: socketPath)
    status.tunnels = (status.tunnels ?? []) + SSHReverse.openTunnels()
    status.reach = reach(here: status.name, socketPath: socketPath)
    if Shell.has("hc") {
      let known = status
      let machines = HerdrMachines()
      let seen = (try? machines.meshNames()) ?? []
      status.herdr = try? machines.states { HerdrMeshSync.isMesh($0, status: known, seen: seen) }
    }
    return status
  }

  /// Returns everything known of each machine: `status`, the hosts of the setting, the addresses learned, and each
  /// machine's events and build, asked at once, a machine silent after `eventsSeconds` left without them.
  private static func nodeReport(_ status: MeshStatus, socketPath: String = MeshSettings.socketPath) -> MeshNodeReport {
    let hosts = ((try? MeshSettings.load()) ?? nil)?.hosts ?? []
    nonisolated(unsafe) var events: [String: Set<String>] = [:]
    nonisolated(unsafe) var builds: [String: MeshBinaries.Platform] = [:]
    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global().async {
      events = (try? machineEvents(socketPath: socketPath)) ?? [:]
      // The request to every machine leaves this one out.
      let here = (try? request(MeshRouter.eventsEvent, to: status.name, socketPath: socketPath, timeout: eventsSeconds))
      events.merge(MeshHomeSync.events(here ?? [])) { $0.union($1) }
      group.leave()
    }
    group.enter()
    DispatchQueue.global().async {
      let replies = [nil, status.name].flatMap { machine in
        (try? request(MeshBinaries.pendingEvent, to: machine, socketPath: socketPath, timeout: eventsSeconds)) ?? []
      }
      for reply in replies {
        if let pending = MeshBinaries.Platform(reply: reply.arguments ?? []) {
          builds[reply.from] = pending
        }
      }
      group.leave()
    }
    group.wait()
    var learned = MeshAddresses.learned()
    learned[status.name] = MeshAddresses.own((try? MeshSettings.load()) ?? nil)
    return MeshNodeReport(status: status, hosts: hosts, learned: learned, events: events, builds: builds)
  }

  /// Asks every machine for its tunnels open (`MeshRouter.accessEvent`) and returns how `here` reaches them, giving up
  /// on the machines still silent after `accessSeconds`, e.g. a node from before it.
  private static func reach(here: String, socketPath: String) -> [String: String]? {
    let request = MeshMessage(
      kind: .request, from: "\(MeshSettings.defaultName())-access", event: MeshRouter.accessEvent)
    guard
      let response = try? UnixSocket.exchange(
        path: socketPath, payload: request.line(), timeout: accessSeconds, partial: true,
        isComplete: { data in
          data.split(separator: UInt8(ascii: "\n")).contains { MeshMessage.parse(Data($0))?.kind == .done }
        })
    else {
      return nil
    }
    let replies = response.split(separator: UInt8(ascii: "\n")).compactMap { MeshMessage.parse(Data($0)) }
    let reach = MeshStatus.reach(from: replies, here: here)
    return reach.isEmpty ? nil : reach
  }

  /// Adds the Herdr machines `names` or removes them, else those picked with `prompter`, see `HerdrMachines`.
  private static func herdr(_ names: [String], prompter: Prompter = TerminalPrompter()) throws -> Int32 {
    let machines = HerdrMachines()
    let removed = try machines.removeUnreachable()
    for name in removed {
      SpaceCLI.printError("Removed the machine \(name), unreachable: pick it to add it back.")
    }
    let reach = (try? fullStatus())?.reach ?? [:]
    var picked: [HerdrMachines.Row] = []
    if names.isEmpty {
      var marked: Set<String> = []
      while true {
        let rows = try machines.rows(reach: reach)
        guard !rows.isEmpty else {
          return fail("No Herdr machine to add or remove")
        }
        let outcome = try prompter.pick(
          "Herdr machines to add or remove", items: HerdrMachines.lines(rows), multiple: true,
          preselected: Set(rows.indices.filter { marked.contains(rows[$0].name) }), keys: [herdrDeleteKey])
        switch outcome {
        case .picked(let indices):
          picked = indices.map { rows[$0] }
        case .key(_, let highlighted, let marks):
          marked = Set(marks.map { rows[$0].name })
          SpaceCLI.printError(try machines.delete(rows[highlighted]))
          continue
        }
        break
      }
    } else {
      let rows = try machines.rows(reach: reach)
      for name in names where !removed.contains(name) {
        guard let row = rows.first(where: { $0.name == name }) else {
          return fail("No machine \(name), added, removed or in the mesh")
        }
        picked.append(row)
      }
    }
    var status: Int32 = 0
    for row in picked {
      do {
        SpaceCLI.printError(try machines.toggle(row))
      } catch {
        SpaceCLI.printError("Could not add or remove the machine \(row.name): \(error)")
        status = 1
      }
    }
    return status
  }

  /// Listens for a machine pairing without `arguments`, else joins the one `<destination> <code> [ssh options...]`
  /// names.
  private static func pair(_ arguments: [String], program: String, copy: ((String) -> Void)?) throws -> Int32 {
    let pairing = MeshPair()
    guard let destination = arguments.first else {
      let code = MeshPairing.newCode()
      let join = MeshPair.joinCommand(program: program, code: code)
      SpaceCLI.printError("Pairing code: \(code)")
      SpaceCLI.printError(
        "On the other machine: \(join), or scan this in the iOS app (Settings › Scan a Pairing Code):")
      let invitation = MeshPairQR.invitation(
        name: (try? MeshSettings.load())??.name ?? MeshSettings.defaultName(), code: code)
      SpaceCLI.printError(MeshPairQR.terminalCode(invitation.url) ?? invitation.url)
      if let copy {
        copy(join)
        SpaceCLI.printError("Copied that command to the clipboard.")
      }
      SpaceCLI.printError(
        "Listening on port \(MeshPairing.port) for \(MeshPairing.listenSeconds / 60) min, ⌃C to stop.")
      if !MeshPair.sshServerAnswers() {
        SpaceCLI.printError("⚠️ No ssh server answers on port 22 here: turn Remote Login on for the link to work.")
      }
      guard let request = try pairing.listen(code: code, report: { SpaceCLI.printError($0) }) else {
        return fail("No machine paired")
      }
      let user = request.user.map { " (\($0))" } ?? ""
      SpaceCLI.printError("Paired with \(request.name)\(user): its key may sign in here.")
      return 0
    }
    if let first = arguments.first, ["--machine", "-m"].contains(first) {
      guard arguments.count == 2 else {
        return fail("Usage: \(program) pair --machine <machine>")
      }
      let machine = try meshMachine(named: arguments[1])
      SpaceCLI.printError("Asking \(machine) to pair: confirm there within \(MeshPairInvite.confirmSeconds) s.")
      let joined = try MeshPairInvite.join(machine, pair: pairing)
      let paired = joined.paired
      SpaceCLI.printError(
        "Paired with \(paired.name) as \(paired.user): trusted its \(paired.hostKeys.count) host keys, let its"
          + " \(paired.keys.count) keys come back here.")
      guard joined.direct else {
        SpaceCLI.printError(
          "No address of \(machine) answers ssh from here: reach it through the tunnels as \(joined.destination).")
        return 0
      }
      try SSHHostKey(host: joined.destination).ensure(prompter: TerminalPrompter())
      SpaceCLI.printError("ssh \(joined.destination) signs in with \(SSHHostKey(host: joined.destination).path).")
      if try addHost(name: paired.name, destination: joined.destination, options: []) {
        SpaceCLI.printError(
          "Added \(paired.name) to the mesh hosts of \(Paths.abbreviate(YAMLSettings.privatePath)).")
      }
      return 0
    }
    guard arguments.count >= 2 else {
      return fail("Usage: \(program) pair [<destination> <code> [ssh options...] | --machine <machine>]")
    }
    let options = Array(arguments.dropFirst(2))
    let joined = try pairing.join(destination: destination, code: arguments[1], options: options)
    return try finishJoin(joined, destination: destination, options: options)
  }

  /// Tells what joining `destination` did, makes sure ssh signs in there with the key paired, and adds the machine to
  /// the mesh hosts.
  private static func finishJoin(_ joined: MeshPair.Joined, destination: String, options: [String]) throws -> Int32 {
    let reply = joined.reply
    SpaceCLI.printError(
      "Paired with \(reply.name) as \(reply.user): trusted its \(reply.hostKeys.count) host keys, let its"
        + " \(reply.keys.count) keys come back here.")
    let keys =
      [SSHHostKey(host: destination, options: options)]
      + joined.hosts.map { SSHHostKey(host: $0.destination, options: $0.options) }
    for key in keys {
      try key.ensure(prompter: TerminalPrompter())
      SpaceCLI.printError("ssh \(key.host) signs in with \(key.path).")
    }
    if try addHost(name: reply.name, destination: destination, options: options) {
      SpaceCLI.printError(
        "Added \(reply.name) to the mesh hosts of \(Paths.abbreviate(YAMLSettings.privatePath)).")
    }
    return 0
  }

  /// Prints this machine's name in the mesh, or makes `arguments`' first its name; the `name` setting wins.
  private static func name(_ arguments: [String]) throws -> Int32 {
    let settings = try MeshSettings.load()
    guard let name = arguments.first else {
      print(settings?.name ?? MeshSettings.defaultName())
      return 0
    }
    guard name.range(of: "^[a-z0-9][a-z0-9-]*$", options: .regularExpression) != nil else {
      return fail("Not a machine name: \(name), e.g. box-2 (lowercase letters, digits and -)")
    }
    if let setting = settings?.name, setting != MeshSettings.defaultName(), setting != name {
      return fail("The mesh.name setting names this machine \(setting): change it there instead.")
    }
    try MeshSettings.setDefaultName(name)
    SpaceCLI.printError(
      "This machine is \(name) in the mesh; a running node takes it once restarted (`mesh stop`, `mesh start`).")
    return 0
  }

  /// The key deleting the highlighted Herdr machine in `herdr`'s picker.
  public static let herdrDeleteKey = PromptKey(key: "d", title: "deletes it")

  /// How long `fullStatus` waits for the machines to tell their tunnels.
  static let accessSeconds = 2

  /// How often `status --watch` asks the node.
  static let watchInterval = 0.5

  /// The most lines `status --watch` asks of its Herdr pane.
  static let watchMaxLines = 20

  /// The Herdr label a pane's lines are kept in, which every balance of its tab keeps (the `jm-space` mod).
  static let linesLabel = "jm.lines"

  /// Returns the lines `status --watch` asks of its pane to show `frame` whole: its lines and the cursor's below them,
  /// at most `watchMaxLines`.
  static func watchLines(_ frame: [String]) -> Int {
    return min(frame.count + 1, watchMaxLines)
  }

  /// Prints the status every `watchInterval` until killed: alone on the screen, cleared first, the node's failure
  /// shown as it is; as a compact JSON line each time it changes when `json`. In a Herdr terminal, its pane is sized
  /// to what it shows (`linesLabel`), the label dropped once it is stopped.
  private static func watchStatus(json: Bool) -> Never {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    var previous: String?
    let pane = json ? nil : ProcessInfo.processInfo.environment["HC_TERMINAL_ID"].flatMap { $0.isEmpty ? nil : $0 }
    var sized: Int?
    var sizing: String?
    var stops: [DispatchSourceSignal] = []
    if let pane {
      for stop in [SIGINT, SIGTERM, SIGHUP] {
        signal(stop, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: stop, queue: .global())
        source.setEventHandler {
          try? HcSocket.label(pane, [linesLabel: ""])
          exit(128 + stop)
        }
        source.resume()
        stops.append(source)
      }
    }
    while true {
      let status = Result { try fullStatus() }
      if json {
        let line =
          (try? status.get()).flatMap { try? encoder.encode($0) }.map { String(decoding: $0, as: UTF8.self) }
          ?? "{\"error\":\"no status from the mesh node\"}"
        if line != previous {
          OutputFormat.print(json: line)
          if OutputFormat.current == .yaml {
            print("---")
          }
          previous = line
        }
      } else {
        let time = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        let body: String
        switch status {
        case .success(let status): body = status.text()
        case .failure(let error): body = "\(error)"
        }
        let footer = "Updated \(time), every 500 ms: ⌃C to stop" + (sizing.map { " (\($0))" } ?? "")
        let lines = watchFrame(body + "\n\n" + footer, width: terminalWidth())
        FileHandle.standardOutput.write(Data(("\u{1b}[H\u{1b}[2J" + lines.joined(separator: "\n") + "\n").utf8))
        if let pane, watchLines(lines) != sized {
          sized = watchLines(lines)
          do {
            try HcSocket.label(pane, [linesLabel: String(watchLines(lines))])
            sizing = nil
          } catch {
            sizing = "could not size its pane: \(error)"
          }
        }
      }
      Thread.sleep(forTimeInterval: watchInterval)
    }
  }

  /// Returns the lines of `text` cut to `width` columns when known, so each takes one line of the terminal.
  static func watchFrame(_ text: String, width: Int?) -> [String] {
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    guard let width, width > 1 else {
      return lines
    }
    return lines.map { $0.count > width ? String($0.prefix(width - 1)) + "…" : $0 }
  }

  /// Returns the width of the terminal stdout is, nil when it is none.
  private static func terminalWidth() -> Int? {
    var size = winsize()
    guard isatty(STDOUT_FILENO) == 1, ioctl(STDOUT_FILENO, UInt(TIOCGWINSZ), &size) == 0, size.ws_col > 0 else {
      return nil
    }
    return Int(size.ws_col)
  }

  /// Returns the status of this machine's node.
  public static func status(socketPath: String = MeshSettings.socketPath) throws -> MeshStatus {
    let request = MeshMessage(kind: .status, from: "\(MeshSettings.defaultName())-status")
    let answer = try UnixSocket.exchange(path: socketPath, payload: request.line(), timeout: 5) { data in
      data.split(separator: UInt8(ascii: "\n")).contains { MeshMessage.parse(Data($0))?.kind == .status }
    }
    for line in answer.split(separator: UInt8(ascii: "\n")) {
      if let message = MeshMessage.parse(Data(line)), message.kind == .status,
        let json = message.arguments?.first,
        let status = try? JSONDecoder().decode(MeshStatus.self, from: Data(json.utf8))
      {
        return status
      }
    }
    throw MeshFailure(description: "No status from the mesh node at \(socketPath)")
  }

  /// Runs `send [--machine <machine>] <event> [args...]`: the event to every machine, this one included, else to the
  /// machine named, or the only one matching the name.
  private static func sendCommand(_ arguments: [String], program: String) throws -> Int32 {
    let usage = "Usage: \(program) send [--machine <machine>] <event> [args...]"
    var rest = arguments
    var machine: String?
    if let first = rest.first, ["--machine", "-m"].contains(first) {
      guard rest.count > 1 else {
        return fail(usage)
      }
      machine = try meshMachine(named: rest[1])
      rest.removeFirst(2)
    }
    guard let event = rest.first else {
      return fail(usage)
    }
    try send(event, arguments: Array(rest.dropFirst()), to: machine)
    return 0
  }

  /// The machine of the mesh named `name`, else the only one matching it; fails naming the machines otherwise.
  public static func meshMachine(named name: String, socketPath: String = MeshSettings.socketPath) throws -> String {
    let machines = try status(socketPath: socketPath).machines.keys.sorted()
    let matching = machines.filter { FuzzyMatcher.matches($0, query: name) }
    guard let machine = machines.first(where: { $0 == name }) ?? (matching.count == 1 ? matching[0] : nil) else {
      throw MeshFailure(description: "No machine \(name) in the mesh: \(machines.joined(separator: ", "))")
    }
    return machine
  }

  /// Sends `event` to every machine through this machine's node, which does it too.
  public static func send(
    _ event: String, arguments: [String], to machine: String? = nil, socketPath: String = MeshSettings.socketPath
  ) throws {
    let message = MeshMessage(
      kind: .event, from: MeshSettings.defaultName(), event: event, arguments: arguments, to: machine)
    _ = try UnixSocket.exchange(path: socketPath, payload: message.line(), timeout: 5)
  }

  /// Syncs the dotfiles here (unless `--others`), then on each other machine in turn, its output shown and its
  /// questions asked here, the other `arguments` the options of `git sync`, again while a machine pushed after the
  /// first one of a round (`MeshHomeSync.maxRounds` at most). Fails when a sync fails or a machine does not answer.
  public static func sync(_ arguments: [String], socketPath: String = MeshSettings.socketPath) throws -> Int32 {
    let others = arguments.contains("--others")
    let gitArguments = arguments.filter { $0 != "--others" }
    let options = try GitCLI.syncOptions(gitArguments)
    let status = try status(socketPath: socketPath)
    let reached = status.machines.keys.filter { $0 != status.name }.sorted()
    let events = try machineEvents(socketPath: socketPath)
    let machines = reached.filter { events[$0]?.contains(MeshHomeSync.event) == true }
    for machine in reached where !machines.contains(machine) {
      GitCLI.warning(
        events[machine] == nil
          ? "\(machine): did not answer within \(eventsSeconds) s, skipped"
          : "\(machine): no dotfiles to sync (a phone or a tablet, or an older nailgun: run `daemon sync` there once),"
            + " skipped")
    }
    let builds = MeshBuilds { FileHandle.standardOutput.write(Data($0.utf8)) }
    let binaries = Set(MeshBinaries.infos.map(\.event))
    let installing = machines.filter { events[$0]?.isSuperset(of: binaries) == true }
    // The machines without dotfiles, which skip their syncs, and those whose sync failed (e.g. GitHub refusing their
    // key): they get this machine's build all the same.
    var withoutDotfiles = Set<String>()
    defer {
      rebuild(
        machines.filter { events[$0]?.contains(MeshHomeSync.rebuildEvent) == true }, events: events,
        builds: builds, withoutDotfiles: withoutDotfiles, socketPath: socketPath)
    }
    var failed: [String] = []
    for (host, reason) in status.unreached.sorted(by: { $0.key < $1.key }) {
      GitCLI.warning("\(host): not reached, skipped: \(reason)")
    }
    for round in 1...MeshHomeSync.maxRounds {
      var pushes: [Bool] = []
      if !others || round > 1 {
        heading("Syncing here (\(status.name))", round: round)
        let here = MeshHomeSync.syncHere(options, name: status.name)
        guard here.status == 0 else {
          return fail("The sync here failed: not syncing the other machines")
        }
        pushes.append(here.pushed)
      }
      prebuild(installing, builds: builds, socketPath: socketPath)
      for machine in machines {
        heading("Syncing \(machine)", round: round)
        let result = try syncThere(machine, arguments: gitArguments, socketPath: socketPath)
        if let warning = result.warning {
          GitCLI.warning("\(machine): \(warning)")
          withoutDotfiles.insert(machine)
        } else if let failure = result.failure {
          GitCLI.banner("\(machine): \(failure)")
          failed.append(machine)
          withoutDotfiles.insert(machine)
        }
        pushes.append(result.pushed)
      }
      guard MeshHomeSync.needsAnotherRound(pushes) else {
        if failed.isEmpty {
          let skipped = !status.unreached.isEmpty || machines.count < reached.count || !withoutDotfiles.isEmpty
          print(
            skipped
              ? "The machines synced are in sync; the others were skipped, see above." : "Every machine is in sync.")
        }
        return failed.isEmpty ? 0 : fail("Not synced: \(Array(Set(failed)).sorted().joined(separator: ", "))")
      }
      if round < MeshHomeSync.maxRounds {
        print("A machine pushed after others synced: syncing every machine again, so they all get its commits.")
      }
    }
    return fail("Machines still pushing after \(MeshHomeSync.maxRounds) rounds: sync again once they settle")
  }

  /// Runs the rebuilds the syncs left pending on `machines`, then here, now that no sync needs their nodes: a machine
  /// handling `MeshBinaries`' `events` installs a build made here instead, else rebuilds; their logs shown, then each
  /// machine waited for until its restarted daemon is back in the mesh.
  private static func rebuild(
    _ machines: [String], events: [String: Set<String>], builds: MeshBuilds, withoutDotfiles: Set<String>,
    socketPath: String
  ) {
    let here = MeshBinaries.here(pending: false)
    let docker = Shell.has("docker")
    let binaries = Set(MeshBinaries.infos.map(\.event))
    for machine in machines {
      if events[machine]?.isSuperset(of: binaries) == true,
        installBuild(
          on: machine, here: here, docker: docker, builds: builds, current: withoutDotfiles.contains(machine),
          socketPath: socketPath)
      {
        continue
      }
      let reply: [String]?
      do {
        reply = try session(machine, event: MeshHomeSync.rebuildEvent, arguments: [], socketPath: socketPath)
      } catch {
        print("[\(machine)] Could not ask it to rebuild: \(error)")
        continue
      }
      switch reply?.first {
      case "none":
        continue
      case .some(let failure):
        GitCLI.banner("\(machine): \(failure)")
      case nil:
        waitForRejoin(machine, socketPath: socketPath)
      }
    }
    let name = MeshSettings.defaultName()
    do {
      guard let rebuild = try HomeSync.startPendingRebuild() else {
        return
      }
      heading("Rebuilding here (\(name))", round: 1)
      var prefixer = LinePrefixer("[\(name)] ")
      FileHandle.standardOutput.write(
        prefixer.prefixed(Data("Rebuilding nailgun (\(rebuild.log)), then restarting it\n".utf8)))
      let status = rebuild.follow { FileHandle.standardOutput.write(prefixer.prefixed(Data($0.utf8))) }
      if status != 0 {
        GitCLI.banner("\(name): the rebuild failed with \(status): see \(rebuild.log)")
      }
    } catch {
      GitCLI.banner("\(name): could not start the rebuild: \(error)")
    }
  }

  /// Starts building nailgun in the background for each of `machines` whose sync is likely to need a build from here
  /// (`MeshBinaries.prebuild`), so it is ready, or nearly, once the syncs are done.
  private static func prebuild(_ machines: [String], builds: MeshBuilds, socketPath: String) {
    let here = MeshBinaries.here(pending: false)
    let docker = Shell.has("docker")
    for machine in machines {
      guard
        let reply = try? session(machine, event: MeshBinaries.pendingEvent, arguments: [], socketPath: socketPath),
        let platform = MeshBinaries.Platform(reply: reply),
        let target = MeshBinaries.prebuild(for: platform, here: here, docker: docker)
      else {
        continue
      }
      print("[\(machine)] Building nailgun for it in the background while the machines sync.")
      builds.start(target)
    }
  }

  /// Installs on `machine` a build of nailgun made here when a rebuild is pending there (`MeshBinaries`); returns
  /// whether that was all it needed, false when it must rebuild itself instead, saying why. With `current`, e.g. for a
  /// machine without dotfiles, which never pulls, it gets the build of this machine's commit whenever it runs another.
  private static func installBuild(
    on machine: String, here: MeshBinaries.Platform, docker: Bool, builds: MeshBuilds, current: Bool,
    socketPath: String
  ) -> Bool {
    let prefix = "[\(machine)] "
    do {
      guard let reply = try session(machine, event: MeshBinaries.pendingEvent, arguments: [], socketPath: socketPath),
        var platform = MeshBinaries.Platform(reply: reply)
      else {
        print(prefix + "Could not tell what it runs: it rebuilds nailgun itself")
        return false
      }
      if current, !MeshBinaries.sameCommit(platform.commit, here.commit) {
        platform.pending = true
        platform.commit = here.commit
      }
      switch MeshBinaries.plan(for: platform, here: here, docker: docker) {
      case .none:
        return true
      case .rebuild(let reason):
        print(prefix + "It rebuilds nailgun itself: \(reason)")
        return false
      case .install:
        break
      }
      let path = try builds.file(for: platform)
      let data = try Data(contentsOf: URL(fileURLWithPath: path))
      let uploads = MeshBinaries.uploads(of: data, name: platform.buildName)
      print(prefix + "Sending it the build (\(data.count / 1_000_000) MB in \(uploads.count) parts)…")
      for arguments in uploads {
        let reply = try session(machine, event: MeshBinaries.uploadEvent, arguments: arguments, socketPath: socketPath)
        guard reply?.first == "ok" else {
          throw MeshFailure(description: reply?.first ?? "no reply to the upload")
        }
      }
      let installed = try session(
        machine, event: MeshBinaries.installEvent, arguments: [platform.buildName], socketPath: socketPath)
      switch installed?.first {
      case "none":
        return true
      case .some(let failure):
        print(prefix + "\(failure): it rebuilds nailgun itself")
        return false
      case nil:
        waitForRejoin(machine, socketPath: socketPath)
        return true
      }
    } catch {
      print(prefix + "Could not install a build from here (\(error)): it rebuilds nailgun itself")
      return false
    }
  }

  /// How long a machine rebuilding gets to come back in the mesh.
  static let rejoinSeconds = 600

  /// Waits for `machine`, gone from the mesh as its daemon restarts after its rebuild, to be back, saying so.
  private static func waitForRejoin(_ machine: String, socketPath: String) {
    print("[\(machine)] Restarting nailgun: waiting for it to be back in the mesh…")
    let start = Date()
    while Date().timeIntervalSince(start) < Double(rejoinSeconds) {
      Thread.sleep(forTimeInterval: 2)
      if (try? status(socketPath: socketPath))?.machines[machine] != nil {
        print("[\(machine)] Back in the mesh after \(Int(Date().timeIntervalSince(start))) s.")
        return
      }
    }
    GitCLI.banner("\(machine): not back in the mesh after \(rejoinSeconds / 60) minutes: see its rebuild log")
  }

  private static func heading(_ title: String, round: Int) {
    print("\n\u{1b}[1m── \(title)\(round > 1 ? " (round \(round))" : "") ──\u{1b}[0m")
  }

  /// Syncs the dotfiles on `machine` through this machine's node, showing its output and asking its questions here, and
  /// returns whether it pushed, why it failed, nil when it did not, and why it skipped the sync, e.g. without dotfiles.
  static func syncThere(
    _ machine: String, arguments: [String], socketPath: String, prompter: Prompter? = nil
  ) throws -> (pushed: Bool, failure: String?, warning: String?) {
    guard
      let reply = try session(
        machine, event: MeshHomeSync.event, arguments: arguments, socketPath: socketPath, prompter: prompter)
    else {
      return (false, "no answer: it left the mesh", nil)
    }
    let reason = reply.count > 2 ? reply[2] : ""
    if reply.first == "skipped" {
      return (false, nil, reason)
    }
    return (reply.count > 1 && reply[1] == "pushed", reply.first == "ok" ? nil : reason, nil)
  }

  /// Sends `event` to `machine` through this machine's node, showing its output and asking its questions here, and
  /// returns its reply, nil when it gave none, e.g. gone from the mesh.
  static func session(
    _ machine: String, event: String, arguments: [String], socketPath: String, prompter: Prompter? = nil
  ) throws -> [String]? {
    let prompter = prompter ?? (TerminalPrompter.isInteractive() ? TerminalPrompter() : nil)
    let socket = try UnixSocket.connected(path: socketPath)
    defer { close(socket) }
    let request = MeshMessage(
      kind: .request, from: MeshSettings.defaultName(), event: event, arguments: arguments, to: machine)
    try UnixSocket.send(request.line(), to: socket, name: "mesh")
    var result: [String]?
    var buffer = Data()
    var prefixer = LinePrefixer("[\(machine)] ")
    var chunk = [UInt8](repeating: 0, count: 65_536)
    while true {
      let count = read(socket, &chunk, chunk.count)
      guard count > 0 else {
        return result
      }
      buffer.append(contentsOf: chunk[0..<count])
      while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
        let line = buffer[buffer.startIndex..<newline]
        buffer.removeSubrange(buffer.startIndex...newline)
        guard let message = MeshMessage.parse(Data(line)) else {
          continue
        }
        switch message.kind {
        case .output:
          FileHandle.standardOutput.write(prefixer.prefixed(Data((message.arguments?.first ?? "").utf8)))
        case .prompt:
          var answer = PromptAnswer()
          if let line = message.arguments?.first, var question = PromptProtocol.request(in: line), let prompter {
            question.title = "[\(machine)] \(question.title)"
            answer = PromptProtocol.answer(question, with: prompter)
          }
          let reply = MeshMessage(
            kind: .answer, from: MeshSettings.defaultName(), arguments: [PromptProtocol.line(answer)],
            replyTo: message.id, to: machine)
          try UnixSocket.send(reply.line(), to: socket, name: "mesh")
        case .reply:
          result = message.arguments ?? []
        case .done:
          return result
        default:
          break
        }
      }
    }
  }

  /// Returns the events each other machine handles, as it tells when asked.
  /// How long the machines get to tell their events, those silent by then left out.
  static let eventsSeconds = 15

  /// The events each machine handles, by machine: those that answered within `eventsSeconds`.
  private static func machineEvents(socketPath: String) throws -> [String: Set<String>] {
    return MeshHomeSync.events(
      try request(MeshRouter.eventsEvent, socketPath: socketPath, timeout: eventsSeconds))
  }

  /// Copies stdin to this machine's node and what it answers to stdout until either closes.
  private static func serve() throws -> Int32 {
    guard let socket = (try? UnixSocket.connected(path: MeshSettings.socketPath)) ?? startNode() else {
      throw MeshFailure(
        description: "No mesh node runs there: its nailgun daemon (or `mesh run`) is not "
          + "running, or its node was stopped (`mesh start` starts it)")
    }
    Thread {
      var chunk = [UInt8](repeating: 0, count: 65_536)
      while true {
        let count = read(STDIN_FILENO, &chunk, chunk.count)
        guard count > 0, (try? UnixSocket.send(Data(chunk[0..<count]), to: socket, name: "mesh")) != nil else {
          break
        }
      }
      shutdown(socket, Int32(SHUT_WR))
    }.start()
    var chunk = [UInt8](repeating: 0, count: 65_536)
    while true {
      let count = read(socket, &chunk, chunk.count)
      guard count > 0 else {
        break
      }
      FileHandle.standardOutput.write(Data(chunk[0..<count]))
    }
    return 0
  }

  /// Where a node started by `serve` writes its log.
  static let nodeLogPath = Paths.expand("~/.local/state/nailgun/mesh-run.log")

  /// Starts `mesh run` in the background, detached from the ssh session, when no node runs here and none is meant to
  /// run in an app: on Linux, or a Mac without nailgun's app (e.g. a machine put in the mesh by `mesh bootstrap`,
  /// without a service), unless it was stopped (`mesh stop`). So a machine's node starts again once another machine
  /// links to it, e.g. after a reboot. Returns the socket of the node once it answers, nil when none started.
  static func startNode() -> Int32? {
    #if os(macOS)
      guard !FileManager.default.fileExists(atPath: Paths.expand("~/Applications/Nailgun.app")) else {
        return nil
      }
    #endif
    guard !MeshNodeSwitch().isStopped, let program = Bundle.main.executablePath else {
      return nil
    }
    try? FileManager.default.createDirectory(
      atPath: (nodeLogPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    let detach = Shell.which("setsid").map { Shell.quote($0) + " " } ?? "nohup "
    let command = detach + "\(Shell.quote(program)) mesh run < /dev/null >> \(Shell.quote(nodeLogPath)) 2>&1 &"
    // Neither `Shell.capture`, which would wait for the node to close its pipes, nor `Process`, whose wait needs a run
    // loop on Linux: spawned and waited for by hand.
    let null = open("/dev/null", O_RDWR)
    defer { close(null) }
    guard
      let shell = try? AttachedProcess(
        path: "/bin/sh", arguments: ["-c", command], in: NSHomeDirectory(),
        environment: ProcessInfo.processInfo.environment, input: null, output: null)
    else {
      return nil
    }
    shell.wait()
    for _ in 0..<50 {
      if let socket = try? UnixSocket.connected(path: MeshSettings.socketPath) {
        return socket
      }
      usleep(200_000)
    }
    return nil
  }

  /// Runs this machine's node, relaying the other machines' events without doing them, until killed.
  /// How often `run` checks whether the node was started or stopped (`MeshNodeSwitch`).
  static let switchSeconds = 5

  private static func runNode() throws -> Int32 {
    let settings = try MeshSettings.load() ?? MeshSettings()
    let log = { (message: String, level: String) in
      FileHandle.standardError.write(Data("[\(level)] \(message)\n".utf8))
    }
    var node: MeshNode?
    let apply = {
      let stopped = MeshNodeSwitch().isStopped
      if stopped, let running = node {
        running.stop()
        node = nil
        log("Stopped the mesh node: `mesh start` starts it again", "info")
      } else if !stopped, node == nil {
        let started = makeNode(settings: settings, log: log)
        do {
          try started.start()
          node = started
        } catch {
          log("Could not start the mesh node: \(error)", "error")
        }
      }
    }
    apply()
    if node == nil {
      log("The mesh node is stopped here: `mesh start` starts it", "info")
    }
    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(deadline: .now() + .seconds(switchSeconds), repeating: .seconds(switchSeconds))
    timer.setEventHandler { apply() }
    timer.resume()
    dispatchMain()
  }

  private static func makeNode(settings: MeshSettings, log: @escaping (String, String) -> Void) -> MeshNode {
    let node = MeshNode(settings: settings, log: log)
    node.describe(MeshHomeSync.info)
    node.describe(MeshHomeSync.rebuildInfo)
    MeshBinaries.infos.forEach(node.describe)
    node.describe(MeshAuthorize.info)
    node.describe(MeshPairInvite.info)
    node.onEvent = { event, _, _, session in
      switch event {
      case MeshHomeSync.event: MeshHomeSync.handle(session)
      case MeshHomeSync.rebuildEvent: MeshHomeSync.handleRebuild(session)
      case MeshBinaries.pendingEvent: MeshBinaries.handlePending(session)
      case MeshBinaries.uploadEvent: MeshBinaries.handleUpload(session)
      case MeshBinaries.installEvent: MeshBinaries.handleInstall(session)
      case MeshAuthorize.event: MeshAuthorize.handle(session)
      case MeshPairInvite.event:
        MeshPairInvite.refuse(session, "no one here to confirm: run `mesh pair` there and join it with its code")
      case MeshAddresses.event: MeshAddresses.handle(session, settings: settings)
      default: break
      }
    }
    if Shell.has("hc") {
      node.herdr = HerdrMeshSync { log($0, "info") }
    }
    return node
  }

  static func fail(_ message: String) -> Int32 {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    return 1
  }
}
