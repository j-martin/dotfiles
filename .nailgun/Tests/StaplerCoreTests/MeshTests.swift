import Foundation
import Testing
import Yams

@testable import StaplerCore

@Suite struct MeshTests {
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

  @Test func encodesAMessageAsOneLine() {
    let message = MeshMessage(kind: .event, from: "mini", id: "1", event: "audio.pause")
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
    let node = MeshNode(settings: MeshSettings(name: "a"), socketPath: path, retrySeconds: 3600) { _, _ in }
    node.onEvent = { event, arguments, from, reply in
      reply([event, from] + arguments)
    }
    try node.start()
    defer { node.stop() }
    let socket = try UnixSocket.connected(path: path)
    defer { close(socket) }
    let event = MeshMessage(kind: .event, from: "b", id: "e1", event: "audio.pause", arguments: ["x"])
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
    #expect(reply?.arguments == ["audio.pause", "b", "x"])
    #expect(try MeshCLI.status(socketPath: path).links == ["b"])
  }

  @Test func relaysACommandsRequestToTheOtherMachinesThenSaysWhoDidNotAnswer() throws {
    let path = "/tmp/mesh-test-\(UUID().uuidString.prefix(8)).sock"
    let node = MeshNode(settings: MeshSettings(name: "a"), socketPath: path, retrySeconds: 3600) { _, _ in }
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

  @Test func keepsTheLastLinesOfAPull() {
    #expect(MeshHomeSync.lastLines("a\n\n b \nc\nd\ne\n") == "b\nc\nd\ne")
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
}
