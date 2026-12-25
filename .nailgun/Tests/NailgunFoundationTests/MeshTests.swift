import Foundation
import Testing
import Yams

@testable import NailgunFoundation

@Suite struct MeshTests {
  @Test func skipsTheSyncOfAMachineWithoutTheDotfiles() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
    try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: home) }
    #expect(MeshHomeSync.noDotfiles(home: home)?.contains("no ~/.files.git") == true)
    try FileManager.default.createDirectory(atPath: home + "/.files.git", withIntermediateDirectories: true)
    #expect(MeshHomeSync.noDotfiles(home: home) == nil)
  }

  @Test func readsTheHostsWithTheirDefaults() throws {
    let yaml = """
      name: mini
      hosts:
        - name: studio
        - name: box
          destination: jm@box.tail
          options: [-p, "2200"]
      """
    let settings = try YAMLDecoder().decode(MeshSettings.self, from: yaml)
    #expect(settings.name == "mini")
    #expect(settings.hosts[0] == MeshSettings.Host(name: "studio", destination: "studio"))
    #expect(settings.hosts[0].command == MeshSettings.Host.defaultCommand)
    #expect(settings.hosts[1].destination == "jm@box.tail")
    #expect(settings.hosts[1].options == ["-p", "2200"])
  }

  @Test func readsTheAlternativeAddressesOfAHost() throws {
    let yaml = """
      hosts:
        - name: box
          destination: [box.local, box.tail, 192.0.2.7]
      """
    let host = try YAMLDecoder().decode(MeshSettings.self, from: yaml).hosts[0]
    #expect(host.destination == "box.local")
    #expect(host.alternatives == ["box.tail", "192.0.2.7"])
    #expect(host.addresses == ["box.local", "box.tail", "192.0.2.7"])
  }

  @Test func aLinkGoesToTheAddressTried() {
    let host = MeshSettings.Host(name: "box", destination: "box.local", alternatives: ["box.tail"])
    #expect(
      host.linkArguments(connectOptions: [], user: "jm", address: "box.tail").suffix(2) == ["box.tail", host.command])
    #expect(host.linkArguments(connectOptions: [], user: "jm").suffix(2) == ["box.local", host.command])
  }

  @Test func aSyncCountsTheHostsDownThatNoMachineReachableStandsFor() {
    let status = MeshStatus(
      name: "mac", links: ["box"], machines: ["mac": ["box"], "box": ["mac"]],
      down: ["box.local": "ssh failed", "jmbp1624.local": "no such host"])
    #expect(status.unreached == ["jmbp1624.local": "no such host"])
  }

  @Test func theStatusShowsTheTunnelsOnceKnown() {
    var status = MeshStatus(name: "mac", links: ["box"], machines: ["box": ["mac"]], down: [:])
    #expect(status.text() == "mac: links to box\nbox: links to mac")
    status.tunnels = [SSHTunnel(host: "box.local", port: 2222, mesh: true, machine: "box", user: "jm")]
    #expect(status.text() == "mac: links to box\nbox: links to mac")
    status.tunnels = [SSHTunnel(host: "pi", port: 2223, failure: "taken"), SSHTunnel(host: nil, port: 2224)]
    #expect(
      status.text()
        == "mac: links to box\nbox: links to mac\nsshr to pi: port 2223 not open there, taken")
  }

  @Test func theStatusKnowsHowToReachEachMachineThroughItsTunnelOpenHere() throws {
    func reply(_ from: String, _ tunnels: [SSHTunnel]) throws -> MeshMessage {
      let arguments = try tunnels.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
      return MeshMessage(kind: .reply, from: from, arguments: arguments)
    }
    let replies = [
      try reply("box", [SSHTunnel(host: "mac.local", port: 2222, mesh: true, machine: "mac", user: "jm")]),
      try reply("pi", [SSHTunnel(host: "other", port: 2223, mesh: true, machine: "other", user: "pi")]),
      try reply("old", [SSHTunnel(host: "mac", port: 2224, mesh: true, failure: "taken", machine: "mac")]),
    ]
    var status = MeshStatus(name: "mac", links: ["box"], machines: ["box": ["mac"]], down: [:])
    status.reach = MeshStatus.reach(from: replies, here: "mac")
    #expect(status.reach == ["box": "jm@localhost:2222"])
    #expect(status.text() == "mac: links to box\nbox: links to mac")
  }

  @Test func aLinkForwardsTheReversePortOfItsHost() {
    let plain = MeshSettings.Host(name: "box").linkArguments(connectOptions: ["-i", "key"], user: "jm")
    #expect(!plain.contains("-R"))
    #expect(plain.suffix(2) == ["box", MeshSettings.Host.defaultCommand])
    let reverse = MeshSettings.Host(name: "box", reversePort: 2223).linkArguments(connectOptions: [], user: "jm")
    #expect(reverse.contains("2223:127.0.0.1:22"))
    #expect(
      reverse.last
        == "mkdir -p ~/.cache && echo '2223 jm' > ~/.cache/sshr-back; exec \(MeshSettings.Host.defaultCommand)")
  }

  @Test func aLinkWithAReversePortCanBeAskedForItAgain() {
    let host = MeshSettings.Host(name: "box", destination: "box.local", reversePort: 2223)
    let link = host.linkArguments(connectOptions: [], user: "jm", controlPath: "/run/mesh-box.ctl")
    #expect(link.contains("ControlMaster=yes"))
    #expect(link.contains("ControlPath=/run/mesh-box.ctl"))
    #expect(
      host.forwardArguments("forward", connectOptions: ["-i", "key"], controlPath: "/run/mesh-box.ctl")
        == [
          "-i", "key", "-o", "BatchMode=yes", "-o", "ControlPath=/run/mesh-box.ctl", "-O", "forward", "-R",
          "2223:127.0.0.1:22", "box.local",
        ])
    #expect(
      host.forwardArguments("cancel", connectOptions: [], controlPath: "/run/c")?.contains("cancel") == true)
    #expect(
      MeshSettings.Host(name: "box").forwardArguments("forward", connectOptions: [], controlPath: "/run/c") == nil)
    #expect(
      !MeshSettings.Host(name: "box").linkArguments(connectOptions: [], user: "jm", controlPath: "/run/c")
        .contains("ControlMaster=yes"))
    #expect(
      MeshSettings.Host.controlPath(name: "box", socketPath: "/home/jm/.local/share/nailgun/mesh.sock")
        == "/home/jm/.local/share/nailgun/mesh-box.ctl")
  }

  @Test func readsAReversePortThatFailed() {
    let errors = "Pseudo-terminal will not be allocated\nWarning: remote port forwarding failed for listen port 2223\n"
    #expect(MeshSettings.Host.forwardFailure(errors) == "Warning: remote port forwarding failed for listen port 2223")
    #expect(MeshSettings.Host.forwardFailure("Connection closed") == nil)
  }

  @Test func showsTheTunnelOfAMeshLink() {
    #expect(SSHTunnel(host: "box", port: 2223, mesh: true).line == "sshr to box: open on port 2223 there (mesh link)")
    #expect(
      SSHTunnel(host: "box", port: 2223, mesh: true, failure: "taken").line
        == "sshr to box: port 2223 not open there (mesh link), taken")
  }

  @Test func encodesAMessageAsOneLine() {
    let message = MeshMessage(kind: .event, from: "mini", id: "1", event: "media.pause")
    let line = message.line()
    #expect(line.last == UInt8(ascii: "\n"))
    #expect(MeshMessage.parse(line.dropLast()) == message)
    #expect(MeshMessage.parse(Data("nope".utf8)) == nil)
  }

  @Test func reachesTheMachinesLinkedThroughOthers() {
    var graph = MeshGraph()
    graph.update("a", links: ["b"])
    graph.update("b", links: ["a", "c"])
    graph.update("c", links: ["b"])
    graph.update("d", links: [])
    #expect(Set(graph.reachable(from: "a").keys) == ["a", "b", "c"])
  }

  @Test func seesEachIdOnce() {
    var seen = MeshSeen(capacity: 2)
    let inserted = ["1", "1", "2", "3", "1"].map { seen.insert($0) }
    #expect(inserted == [true, false, true, true, true])
  }

  @Test func deliversAPeersEventAndSendsTheReplyBack() throws {
    let path = "/tmp/mesh-test-\(UUID().uuidString.prefix(8)).sock"
    let node = MeshNode(settings: MeshSettings(name: "a"), socketPath: path, retrySeconds: 3600, sshConfig: false) {
      _, _ in
    }
    node.onEvent = { event, arguments, from, session in
      session.reply([event, from] + arguments)
    }
    try node.start()
    defer { node.stop() }
    let socket = try UnixSocket.connected(path: path)
    defer { close(socket) }
    let event = MeshMessage(kind: .event, from: "b", id: "e1", event: "media.pause", arguments: ["x"])
    try UnixSocket.send(
      MeshMessage(kind: .hello, from: "b", peers: ["a"]).line() + event.line(), to: socket, name: "test")
    var buffer = Data()
    var chunk = [UInt8](repeating: 0, count: 4096)
    var reply: MeshMessage?
    while reply == nil {
      let count = read(socket, &chunk, chunk.count)
      guard count > 0 else {
        break
      }
      buffer.append(contentsOf: chunk[0..<count])
      reply = buffer.split(separator: UInt8(ascii: "\n")).compactMap { MeshMessage.parse(Data($0)) }
        .first { $0.kind == .reply }
    }
    #expect(reply?.replyTo == "e1")
    #expect(reply?.to == "b")
    #expect(reply?.arguments == ["media.pause", "b", "x"])
    #expect(try MeshCLI.status(socketPath: path).links == ["b"])
  }

  @Test func relaysACommandsRequestToTheOtherMachinesThenSaysWhoDidNotAnswer() throws {
    let path = "/tmp/mesh-test-\(UUID().uuidString.prefix(8)).sock"
    let node = MeshNode(settings: MeshSettings(name: "a"), socketPath: path, retrySeconds: 3600, sshConfig: false) {
      _, _ in
    }
    try node.start()
    defer { node.stop() }
    let peer = try UnixSocket.connected(path: path)
    defer { close(peer) }
    Self.timeOut(peer)
    try UnixSocket.send(MeshMessage(kind: .hello, from: "b", peers: ["a"]).line(), to: peer, name: "test")
    let deadline = Date().addingTimeInterval(5)
    while try MeshCLI.status(socketPath: path).links != ["b"], Date() < deadline {
      usleep(10_000)
    }
    #expect(try MeshCLI.status(socketPath: path).links == ["b"])

    let command = try UnixSocket.connected(path: path)
    defer { close(command) }
    Self.timeOut(command)
    try UnixSocket.send(
      MeshMessage(kind: .request, from: "a", event: MeshHomeSync.event).line(), to: command, name: "test")
    let event = try #require(Self.messages(peer) { $0.kind == .event }.last)
    #expect(event.event == MeshHomeSync.event)
    try UnixSocket.send(
      MeshMessage(kind: .reply, from: "b", arguments: ["ok", "pulled"], replyTo: event.id, to: "a").line(), to: peer,
      name: "test")

    let answers = Self.messages(command) { $0.kind == .done }.filter { $0.kind != .hello }
    #expect(answers.map(\.kind) == [.reply, .done])
    #expect(answers.first?.from == "b")
    #expect(answers.first?.arguments == ["ok", "pulled"])
    #expect(answers.last?.peers == [])
  }

  @Test func routesAMachinesOutputAndPromptToTheCommandAndTheAnswerBack() throws {
    let path = "/tmp/mesh-test-\(UUID().uuidString.prefix(8)).sock"
    let node = MeshNode(settings: MeshSettings(name: "a"), socketPath: path, retrySeconds: 3600, sshConfig: false) {
      _, _ in
    }
    try node.start()
    defer { node.stop() }
    var peers: [Int32] = []
    defer {
      for peer in peers {
        close(peer)
      }
    }
    for machine in ["b", "c"] {
      let peer = try UnixSocket.connected(path: path)
      peers.append(peer)
      Self.timeOut(peer)
      try UnixSocket.send(MeshMessage(kind: .hello, from: machine, peers: ["a"]).line(), to: peer, name: "test")
    }
    let deadline = Date().addingTimeInterval(5)
    while try MeshCLI.status(socketPath: path).links != ["b", "c"], Date() < deadline {
      usleep(10_000)
    }

    let command = try UnixSocket.connected(path: path)
    defer { close(command) }
    Self.timeOut(command)
    try UnixSocket.send(
      MeshMessage(kind: .request, from: "a", event: MeshHomeSync.event, arguments: ["--no-pull"], to: "c").line(),
      to: command, name: "test")
    let event = try #require(Self.messages(peers[1]) { $0.kind == .event }.last)
    #expect(event.to == "c")
    #expect(event.arguments == ["--no-pull"])

    let prompt = MeshMessage(kind: .prompt, from: "c", arguments: ["question"], replyTo: event.id, to: "a")
    try UnixSocket.send(
      MeshMessage(kind: .output, from: "c", arguments: ["diff"], replyTo: event.id, to: "a").line() + prompt.line(),
      to: peers[1], name: "test")
    let shown = Self.messages(command) { $0.kind == .prompt }.filter { $0.kind != .hello }
    #expect(shown.map(\.kind) == [.output, .prompt])
    #expect(shown.first?.arguments == ["diff"])

    try UnixSocket.send(
      MeshMessage(kind: .answer, from: "a", arguments: ["yes"], replyTo: prompt.id, to: "c").line(), to: command,
      name: "test")
    let answer = try #require(Self.messages(peers[1]) { $0.kind == .answer }.last)
    #expect(answer.replyTo == prompt.id)
    #expect(answer.arguments == ["yes"])

    try UnixSocket.send(
      MeshMessage(kind: .reply, from: "c", arguments: ["ok", "pushed", ""], replyTo: event.id, to: "a").line(),
      to: peers[1], name: "test")
    let end = Self.messages(command) { $0.kind == .done }
    #expect(end.first { $0.kind == .reply }?.arguments == ["ok", "pushed", ""])
    #expect(end.last?.peers == [])
  }

  @Test func syncsAgainWhenAMachinePushedAfterTheFirst() {
    #expect(!MeshHomeSync.needsAnotherRound([true, false, false]))
    #expect(MeshHomeSync.needsAnotherRound([false, true, false]))
    #expect(!MeshHomeSync.needsAnotherRound([]))
  }

  @Test func answersAPromptWithAPrompter() {
    let prompter = StubPrompter(confirmation: true, picked: [2])
    #expect(
      PromptProtocol.answer(PromptRequest(kind: .confirm, title: "Push?", defaultAnswer: false), with: prompter)
        == PromptAnswer(confirmed: true))
    #expect(
      PromptProtocol.answer(PromptRequest(kind: .pick, title: "Checks", items: ["a", "b", "c"]), with: prompter)
        == PromptAnswer(picked: [2]))
    #expect(PromptProtocol.answer(PromptRequest(kind: .pick, title: "Tabs"), with: prompter) == PromptAnswer())
  }

  /// Makes a read of `socket` fail after 5 seconds rather than wait forever.
  private static func timeOut(_ socket: Int32) {
    var timeout = timeval(tv_sec: 5, tv_usec: 0)
    setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
  }

  /// Reads the messages on `socket` until one matches `last`, it closes or a read times out.
  private static func messages(_ socket: Int32, until last: (MeshMessage) -> Bool) -> [MeshMessage] {
    var buffer = Data()
    var chunk = [UInt8](repeating: 0, count: 4096)
    while true {
      let messages = buffer.split(separator: UInt8(ascii: "\n")).compactMap { MeshMessage.parse(Data($0)) }
      if messages.contains(where: last) {
        return messages
      }
      let count = Foundation.read(socket, &chunk, chunk.count)
      guard count > 0 else {
        return messages
      }
      buffer.append(contentsOf: chunk[0..<count])
    }
  }

  @Test func readsTheEventsEachMachineHandles() {
    let replies = [
      MeshMessage(kind: .reply, from: "mini", arguments: [MeshHomeSync.info.argument()]),
      MeshMessage(kind: .reply, from: "ipad", arguments: []),
      MeshMessage(kind: .reply, from: "old", arguments: [MeshEventInfo(event: "clipboard", summary: "").argument()]),
      MeshMessage(kind: .done, from: "here"),
    ]
    let events = MeshHomeSync.events(replies)
    #expect(events["mini"] == [MeshHomeSync.event])
    #expect(events["ipad"] == [])
    #expect(events["old"] == ["clipboard"])
    #expect(events["here"] == nil)
    #expect(MeshHomeSync.info.offered == false)
  }

  @Test func keepsTheMeshSocketFromTheProgramsItsSyncsStart() throws {
    let path = "/tmp/ngct-\(getpid())"
    let listener = try UnixSocket.listening(path: path)
    defer {
      close(listener)
      unlink(path)
    }
    let client = try UnixSocket.connected(path: path)
    defer { close(client) }
    let connection = try #require(UnixSocket.accept(listener))
    defer { close(connection) }
    for descriptor in [listener, client, connection] {
      #expect(fcntl(descriptor, F_GETFD) & FD_CLOEXEC != 0)
    }
  }

  @Test func cutsEachLineOfTheWatchedStatusToTheTerminal() {
    #expect(MeshCLI.watchFrame("a: links to b\n\nUpdated", width: 8) == ["a: link…", "", "Updated"])
    #expect(MeshCLI.watchFrame("a: links to b", width: nil) == ["a: links to b"])
  }

  @Test func watchAsksItsPaneForItsLinesAndTheCursorsUpToTwenty() {
    #expect(MeshCLI.watchLines(["a", "", "Updated"]) == 4)
    #expect(MeshCLI.watchLines(Array(repeating: "a", count: 30)) == 20)
  }

  @Test func prefixesEveryLineOfAMachinesOutputAcrossItsChunks() {
    var prefixer = LinePrefixer("[mini] ")
    #expect(prefixer.prefixed(Data("one\ntw".utf8)) == Data("[mini] one\n[mini] tw".utf8))
    #expect(prefixer.prefixed(Data("o\r\nthree\n".utf8)) == Data("o\r\n[mini] three\n".utf8))
    #expect(prefixer.prefixed(Data("10%\r20%\r".utf8)) == Data("[mini] 10%\r[mini] 20%\r".utf8))
    #expect(prefixer.prefixed(Data()) == Data())
  }
}

/// Answers every confirmation and pick the same way.
private struct StubPrompter: Prompter {
  let confirmation: Bool
  let picked: [Int]

  func pick(_ title: String, items: [String], multiple: Bool, preselected: Set<Int>) throws -> [Int] { picked }
  func pickOne(_ title: String, tabs: [PickerTab], selected: Int) throws -> TabPick { TabPick(tab: 0, item: 0) }
  func text(_ title: String, initial: String) throws -> String { initial }
  func confirm(_ title: String, default: Bool) throws -> Bool { confirmation }
}
