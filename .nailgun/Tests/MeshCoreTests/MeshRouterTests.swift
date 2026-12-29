import Foundation
import MeshCore
import Testing

@Suite struct MeshRouterTests {
  /// Links `a` and `b` in memory, as an ssh link from `a` to the host `b` would, and waits for their hellos. The lines
  /// wait until both ends are attached, as a transport attaches a link before reading it.
  @discardableResult
  private func link(_ a: MeshRouter, _ b: MeshRouter) -> LinkBox {
    let box = LinkBox()
    let toB = MeshLink(host: b.name, write: { line in box.deliver { b.receive(line, on: box.toA!) } }, close: {})
    let toA = MeshLink(host: nil, write: { line in box.deliver { a.receive(line, on: box.toB!) } }, close: {})
    box.toA = toA
    box.toB = toB
    b.queue.sync { b.attach(toA) }
    a.queue.sync { a.attach(toB) }
    box.open()
    settle(a, b)
    return box
  }

  /// Waits for the messages in flight between `routers`, each hop going through a queue.
  private func settle(_ routers: MeshRouter...) {
    for _ in 0..<5 {
      for router in routers {
        router.queue.sync {}
      }
    }
  }

  /// The two ends of a link in memory, holding the lines written until both are attached.
  private final class LinkBox: @unchecked Sendable {
    var toA: MeshLink?
    var toB: MeshLink?
    private let lock = NSLock()
    private var held: [() -> Void]? = []
    /// Whether its lines are lost, as on a link whose other end is gone without this end knowing.
    var dead = false

    func deliver(_ line: @escaping () -> Void) {
      let now: Bool = lock.withLock {
        guard !dead else {
          return false
        }
        guard held != nil else {
          return true
        }
        held?.append(line)
        return false
      }
      if now {
        line()
      }
    }

    func open() {
      let lines = lock.withLock {
        defer { held = nil }
        return held ?? []
      }
      for line in lines {
        line()
      }
    }
  }

  @Test func linkedRoutersSeeEachOther() {
    let a = MeshRouter(name: "a") { _, _ in }
    let b = MeshRouter(name: "b") { _, _ in }
    link(a, b)
    #expect(a.status().links == ["b"])
    #expect(b.status().links == ["a"])
    #expect(Set(a.status().machines.keys) == ["a", "b"])
  }

  @Test func aRequestGetsTheReplyOfTheOtherMachine() async {
    let a = MeshRouter(name: "a") { _, _ in }
    let b = MeshRouter(name: "b") { _, _ in }
    b.onEvent = { event, arguments, from, session in
      session.reply([event, from] + arguments)
    }
    link(a, b)
    let replies = await withCheckedContinuation { continuation in
      a.request("ping", arguments: ["1"], timeout: 5) { continuation.resume(returning: $0) }
    }
    #expect(replies == [MeshRouter.Reply(from: "b", arguments: ["ping", "a", "1"])])
  }

  @Test func aReplyTakesTheNewestLinkOfAMachineLinkedAgain() async {
    let a = MeshRouter(name: "a") { _, _ in }
    let b = MeshRouter(name: "b") { _, _ in }
    b.onEvent = { event, _, _, session in session.reply([event]) }
    let first = link(a, b)
    first.dead = true
    link(a, b)
    let replies = await withCheckedContinuation { continuation in
      a.request("ping", to: "b", timeout: 5) { continuation.resume(returning: $0) }
    }
    #expect(replies == [MeshRouter.Reply(from: "b", arguments: ["ping"])])
  }

  @Test func anEventReachesAMachineLinkedThroughAnother() {
    let a = MeshRouter(name: "a") { _, _ in }
    let b = MeshRouter(name: "b") { _, _ in }
    let c = MeshRouter(name: "c") { _, _ in }
    let received = Received()
    c.onEvent = { event, _, from, _ in received.add("\(from):\(event)") }
    link(a, b)
    link(b, c)
    settle(a, b, c)
    a.send("hello.c")
    settle(a, b, c)
    #expect(received.events == ["a:hello.c"])
    #expect(Set(a.status().machines.keys) == ["a", "b", "c"])
  }

  @Test func anEventForALinkedMachineGoesOnlyToIt() {
    let a = MeshRouter(name: "a") { _, _ in }
    let b = MeshRouter(name: "b") { _, _ in }
    let atB = Received()
    b.onEvent = { event, _, from, _ in atB.add("\(from):\(event)") }
    link(a, b)
    let toC = Received()
    let c = MeshLink(
      host: "c",
      write: { line in
        if let message = try? JSONDecoder().decode(MeshMessage.self, from: line), let event = message.event {
          toC.add(event)
        }
      }, close: {})
    a.queue.sync { a.attach(c) }
    a.receive(MeshMessage(kind: .hello, from: "c", peers: ["a"]).line(), on: c)
    settle(a, b)
    a.send("input.move", arguments: ["1", "2"], to: "b")
    a.send("media.pause")
    settle(a, b)
    #expect(atB.events == ["a:input.move", "a:media.pause"])
    #expect(toC.events == ["media.pause"])
  }

  @Test func aMachineKnownOnlyAsAPeerIsReachable() {
    var graph = MeshGraph()
    graph.update("a", links: ["b"])
    graph.update("b", links: ["a", "c"])
    #expect(graph.reachable(from: "a") == ["a": ["b"], "b": ["a", "c"], "c": []])
  }

  @Test func aMachineThatLinksLearnsTheWholeMesh() {
    let a = MeshRouter(name: "a") { _, _ in }
    let b = MeshRouter(name: "b") { _, _ in }
    let c = MeshRouter(name: "c") { _, _ in }
    let d = MeshRouter(name: "d") { _, _ in }
    let e = MeshRouter(name: "e") { _, _ in }
    link(a, b)
    link(b, c)
    link(c, d)
    settle(a, b, c, d)
    link(e, a)
    settle(a, b, c, d, e)
    #expect(Set(e.status().machines.keys) == ["a", "b", "c", "d", "e"])
  }

  @Test func everyMachineDescribesTheEventsItHandles() async {
    let a = MeshRouter(name: "a") { _, _ in }
    let b = MeshRouter(name: "b") { _, _ in }
    let pause = MeshEventInfo(event: "media.pause", summary: "Pauses", reply: "players paused")
    b.describe(pause)
    b.describe(MeshEventInfo(event: "clipboard.set", summary: "Copies", arguments: [.init(name: "text", summary: "")]))
    link(a, b)
    let replies = await withCheckedContinuation { continuation in
      a.request(MeshRouter.eventsEvent, timeout: 5) { continuation.resume(returning: $0) }
    }
    #expect(replies.map(\.from) == ["b"])
    #expect(replies.first?.arguments.compactMap(MeshEventInfo.parse).map(\.event) == ["clipboard.set", "media.pause"])
    #expect(replies.first?.arguments.last.flatMap(MeshEventInfo.parse) == pause)
  }

  @Test func aRequestToNoMachineEndsAtOnce() async {
    let a = MeshRouter(name: "a") { _, _ in }
    let replies = await withCheckedContinuation { continuation in
      a.request("ping", timeout: 60) { continuation.resume(returning: $0) }
    }
    #expect(replies.isEmpty)
  }

  @Test func aRequestEndsOnceItsMachineLeavesTheMesh() async {
    let a = MeshRouter(name: "a") { _, _ in }
    let b = MeshRouter(name: "b") { _, _ in }
    b.onEvent = { _, _, _, _ in }
    let box = link(a, b)
    let replies = await withCheckedContinuation { continuation in
      a.request("rebuild", to: "b", timeout: 3600) { continuation.resume(returning: $0) }
      settle(a, b)
      a.queue.sync { a.detach(box.toB!) }
    }
    #expect(replies.isEmpty)
  }

  @Test func aHostDownIsInTheStatusUntilItLinks() {
    let a = MeshRouter(name: "a") { _, _ in }
    let b = MeshRouter(name: "b") { _, _ in }
    a.queue.sync { a.setDown("b", "refused") }
    #expect(a.status().down == ["b": "refused"])
    link(a, b)
    #expect(a.status().down.isEmpty)
  }

  private final class Received: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [String] = []

    func add(_ event: String) {
      lock.withLock { list.append(event) }
    }

    var events: [String] {
      return lock.withLock { list }
    }
  }
}
