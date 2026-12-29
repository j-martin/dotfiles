import Foundation

/// A link to another node, or to a `mesh` command, whatever carries it: an ssh process, a socket, an SSH channel.
/// Used only on its router's queue, but handed across threads to get there.
public final class MeshLink: @unchecked Sendable {
  /// The machine at the other end, once its `hello` came; nil for a command.
  public internal(set) var machine: String?
  /// The host it was opened to, for one opened to a host.
  public let host: String?
  private let writeLine: (Data) throws -> Void
  private let shutDown: () -> Void
  /// False once it ended: its descriptor may then be another connection's.
  public internal(set) var open = true

  /// - Parameters:
  ///   - write: Writes a line, its newline included; throws when the link is gone.
  ///   - close: Ends the link; its reader then ends too, which `MeshRouter.detach` hears of.
  public init(host: String?, write: @escaping (Data) throws -> Void, close: @escaping () -> Void) {
    self.host = host
    self.writeLine = write
    self.shutDown = close
  }

  /// Ends the link; nothing once it ended.
  public func close() {
    if open {
      shutDown()
    }
  }

  fileprivate func write(_ line: Data) throws {
    try writeLine(line)
  }
}

/// The routing of a mesh node, whatever carries its links: it says hello on each, passes on the `peers`, events and
/// replies it did not see yet, so each reaches every machine however they are linked, hands the events to `onEvent`,
/// and collects the replies of its requests. Its state lives on `queue`, with that of the transports feeding it: they
/// call the methods documented as on the queue there, the others from anywhere.
public final class MeshRouter: @unchecked Sendable {
  /// Answers an event, with its arguments and the machine it comes from: `session` replies, once, and may show text and
  /// ask questions on that machine meanwhile.
  public typealias EventHandler = (
    _ event: String, _ arguments: [String], _ from: String, _ session: MeshSession
  ) -> Void
  /// An answer to a request, from a machine.
  public struct Reply: Equatable, Sendable {
    public var from: String
    public var arguments: [String]

    public init(from: String, arguments: [String]) {
      self.from = from
      self.arguments = arguments
    }
  }

  /// How long a `mesh` command's request waits for the replies, and a session for an answer, e.g. a machine syncing
  /// while its questions wait for someone to answer them.
  public static let commandRequestSeconds = 3600.0

  /// The event every node answers with the events it handles, one `MeshEventInfo` argument each.
  public static let eventsEvent = "mesh.events"
  /// The event every node answers with its tunnels open, one `SSHTunnel` JSON argument each, for the machines they
  /// open on to tell how they reach it (`MeshStatus.reach`).
  public static let accessEvent = "mesh.access"

  /// This machine's name in the mesh.
  public let name: String
  /// Called on the queue with each event another machine sends.
  public var onEvent: EventHandler?
  /// Called on the queue when the links change.
  public var onChange: (() -> Void)?
  /// Adds to the status, on the queue, what the transports know, e.g. the tunnels their links carry.
  public var decorateStatus: ((inout MeshStatus) -> Void)?
  /// Where the router's state, and the transports', lives.
  public let queue = DispatchQueue(label: "mesh")

  private let log: (String, String) -> Void
  private var links: [MeshLink] = []
  private var graph = MeshGraph()
  private var seen = MeshSeen()
  private var pending: [String: Pending] = [:]
  /// The prompts of this machine's sessions waiting for their answer, by id.
  private var waiting: [String: AnswerBox] = [:]
  private var down: [String: String] = [:]
  private var described: [String: MeshEventInfo] = [:]

  /// A request waiting for its replies.
  private struct Pending {
    var replies: [Reply] = []
    let expected: Int
    /// The machines it was sent to: once none of those yet to reply is reachable, it ends.
    let targets: Set<String>
    /// Called with each reply as it comes.
    let each: (Reply) -> Void
    let done: ([Reply]) -> Void
    /// The command that made the request, which gets the `output` and `prompt` of the machines handling it.
    var command: MeshLink?
  }

  /// The answer to a prompt, once it came.
  fileprivate final class AnswerBox: @unchecked Sendable {
    let semaphore = DispatchSemaphore(value: 0)
    var line: String?
    /// The id of its prompt, set on the queue once sent.
    var id: String?
  }

  /// - Parameter log: Logs a message at a level, e.g. `info`.
  public init(name: String, log: @escaping (String, String) -> Void) {
    self.name = name
    self.log = log
  }

  // MARK: From anywhere

  /// Sends `event` to every other machine, or the one it is `to`.
  public func send(_ event: String, arguments: [String] = [], to machine: String? = nil) {
    queue.async {
      self.originate(MeshMessage(kind: .event, from: self.name, event: event, arguments: arguments, to: machine))
    }
  }

  /// Sends `event` to every other machine, or the one it is `to`, then calls `completion` on the queue with their
  /// replies, once every machine reachable replied or after `timeout` seconds; at once with none when no machine is
  /// reachable.
  public func request(
    _ event: String, arguments: [String] = [], to machine: String? = nil, timeout: Double,
    completion: @escaping @Sendable ([Reply]) -> Void
  ) {
    queue.async {
      let reachable = Set(self.graph.reachable(from: self.name).keys).subtracting([self.name])
      let expected = machine.map { reachable.contains($0) ? 1 : 0 } ?? reachable.count
      guard expected > 0 else {
        completion([])
        return
      }
      self.ask(
        event, arguments: arguments, to: machine, expected: expected, timeout: timeout, each: { _ in },
        done: completion)
    }
  }

  /// Tells the other machines this one handles `info`'s event, when they ask (`eventsEvent`).
  public func describe(_ info: MeshEventInfo) {
    queue.async { self.described[info.event] = info }
  }

  /// Returns how the mesh is.
  public func status() -> MeshStatus {
    return queue.sync { currentStatus() }
  }

  /// Takes a line read from `link`: a message, handled on the queue in the order read; anything else is ignored.
  public func receive(_ line: Data, on link: MeshLink) {
    guard let message = MeshMessage.parse(line) else {
      return
    }
    queue.async { self.received(message, on: link) }
  }

  // MARK: On the queue

  /// Adds `link` and says hello on it. On the queue, before the lines read from it.
  public func attach(_ link: MeshLink) {
    links.append(link)
    write(MeshMessage(kind: .hello, from: name, peers: linkedMachines()), to: link)
  }

  /// Forgets `link` once its reader ended, then runs `then`, e.g. closing its descriptor: only there, so no write
  /// reaches the descriptor once it may be reused. On the queue.
  public func detach(_ link: MeshLink, then: (() -> Void)? = nil) {
    links.removeAll { $0 === link }
    link.close()
    link.open = false
    then?()
    if let machine = link.machine {
      log("Mesh link to \(machine) gone", "info")
      changed()
    }
  }

  /// Ends every link. On the queue.
  public func closeAll() {
    for link in links {
      link.close()
    }
    links = []
  }

  /// Records why `host` has no link, or that it is up again with nil. On the queue.
  public func setDown(_ host: String, _ reason: String?) {
    down[host] = reason
  }

  /// The machines linked and the hosts the links were opened to. On the queue.
  public var linkedNames: Set<String> {
    return Set(links.flatMap { [$0.machine, $0.host].compactMap { $0 } })
  }

  /// The mesh name of the machine the link opened to `host` reached, nil without one. On the queue.
  public func machine(linkedTo host: String) -> String? {
    return links.first { $0.host == host }?.machine
  }

  /// The hosts the links were opened to. On the queue.
  public var linkedHosts: Set<String> {
    return Set(links.compactMap(\.host))
  }

  /// Returns how the mesh is. On the queue.
  public func currentStatus() -> MeshStatus {
    var status = MeshStatus(
      name: name, links: linkedMachines(), machines: graph.reachable(from: name), down: down)
    decorateStatus?(&status)
    return status
  }

  // MARK: Routing

  /// Sends `event` to every other machine, or the one it is `to`, waiting for `expected` replies or `timeout` seconds;
  /// the machines' output and prompts go to `command`.
  private func ask(
    _ event: String, arguments: [String], to machine: String?, expected: Int, timeout: Double,
    command: MeshLink? = nil, each: @escaping (Reply) -> Void, done: @escaping ([Reply]) -> Void
  ) {
    let message = MeshMessage(kind: .event, from: name, event: event, arguments: arguments, to: machine)
    let targets = machine.map { Set([$0]) } ?? Set(graph.reachable(from: name).keys).subtracting([name])
    pending[message.id] = Pending(expected: expected, targets: targets, each: each, done: done, command: command)
    originate(message)
    queue.asyncAfter(deadline: .now() + timeout) {
      self.finish(message.id)
    }
  }

  /// Sends the event of `message`, a `request` from a `mesh` command on `link`, to every other machine (or the one it
  /// is `to`), writing back each reply, then `done` with the machines that did not reply.
  private func relay(_ message: MeshMessage, for link: MeshLink) {
    if message.to == name, let event = message.event {
      answerHere(event, message: message, for: link)
      return
    }
    let reachable = Set(graph.reachable(from: name).keys).subtracting([name])
    let wanted = message.to.map { Set([$0]) } ?? reachable
    let machines = wanted.intersection(reachable)
    let finish: ([Reply]) -> Void = { [weak self] replies in
      guard let self else {
        return
      }
      let silent = wanted.subtracting(replies.map(\.from)).sorted()
      self.write(MeshMessage(kind: .done, from: self.name, peers: silent), to: link)
      link.close()
    }
    guard let event = message.event, !machines.isEmpty else {
      finish([])
      return
    }
    ask(
      event, arguments: message.arguments ?? [], to: message.to, expected: machines.count,
      timeout: Self.commandRequestSeconds, command: link,
      each: { [weak self] reply in
        guard let self else {
          return
        }
        self.write(MeshMessage(kind: .reply, from: reply.from, arguments: reply.arguments), to: link)
      }, done: finish)
  }

  /// Answers a request of a command on this machine for this machine itself, e.g. `mesh list-event-types` asking
  /// its own events: handled as one from another machine, its reply written back to the command, then done.
  private func answerHere(_ event: String, message: MeshMessage, for link: MeshLink) {
    let session = MeshSession(
      router: self, event: event, arguments: message.arguments ?? [], from: name, id: message.id)
    session.local = { [weak self] arguments in
      guard let self else {
        return
      }
      self.write(MeshMessage(kind: .reply, from: self.name, arguments: arguments), to: link)
      self.write(MeshMessage(kind: .done, from: self.name, peers: []), to: link)
      link.close()
    }
    dispatch(session)
  }

  private func linkedMachines() -> [String] {
    return Array(Set(links.compactMap(\.machine))).sorted()
  }

  private func write(_ message: MeshMessage, to link: MeshLink) {
    guard link.open else {
      return
    }
    do {
      try link.write(message.line())
    } catch {
      link.close()
    }
  }

  /// Tells every machine this one's links, after they changed.
  private func changed() {
    graph.update(name, links: linkedMachines())
    originate(MeshMessage(kind: .peers, from: name, peers: linkedMachines()))
    finishUnreachable()
    onChange?()
  }

  /// Ends the requests whose machines yet to reply are all gone from the mesh, e.g. one whose daemon restarted to
  /// rebuild, rather than at their timeout.
  private func finishUnreachable() {
    let reachable = Set(graph.reachable(from: name).keys)
    let gone = pending.filter { _, request in
      request.targets.subtracting(request.replies.map(\.from)).isDisjoint(with: reachable)
    }
    for id in gone.keys {
      finish(id)
    }
  }

  private func received(_ message: MeshMessage, on link: MeshLink) {
    switch message.kind {
    case .hello:
      guard message.from != name else {
        link.close()
        return
      }
      // A link to the same machine the same way, e.g. the serve of a link its machine dropped on a network change
      // while this end still holds it, would get the replies meant for the new one.
      for stale in links where link.host == nil && stale !== link && stale.machine == message.from && stale.host == nil
      {
        log("Mesh link to \(message.from): closing an older one", "info")
        stale.close()
      }
      link.machine = message.from
      if let host = link.host, host != message.from {
        log("Mesh host \(host) says it is \(message.from): name it so in the mesh setting", "warning")
      }
      down[link.host ?? message.from] = nil
      graph.update(message.from, links: message.peers ?? [])
      log("Mesh link to \(message.from)", "info")
      changed()
      tellGraph(to: link)
      return
    case .status:
      write(
        MeshMessage(
          kind: .status, from: name,
          arguments: [String(decoding: (try? JSONEncoder().encode(currentStatus())) ?? Data(), as: UTF8.self)]),
        to: link)
      link.close()
      return
    default:
      break
    }
    guard seen.insert(message.id) else {
      return
    }
    if link.machine == nil, message.kind == .request {
      relay(message, for: link)
      return
    }
    if link.machine == nil, message.kind == .answer {
      originate(message)
      return
    }
    if link.machine == nil, message.kind == .event {
      // From `mesh send` on this machine: done here too, as it is done everywhere.
      pass(message, except: link)
      deliver(message)
      link.close()
      return
    }
    pass(message, except: link)
    switch message.kind {
    case .peers:
      graph.update(message.from, links: message.peers ?? [])
      finishUnreachable()
      onChange?()
    case .event where message.from != name && (message.to == nil || message.to == name):
      deliver(message)
    case .output where message.to == name, .prompt where message.to == name:
      if let id = message.replyTo, let command = pending[id]?.command {
        write(message, to: command)
      }
    case .answer where message.to == name:
      if let id = message.replyTo, let box = waiting[id] {
        box.line = message.arguments?.first
        box.semaphore.signal()
      }
    case .reply where message.to == name:
      if let id = message.replyTo, var request = pending[id] {
        let reply = Reply(from: message.from, arguments: message.arguments ?? [])
        request.replies.append(reply)
        pending[id] = request
        request.each(reply)
        if request.replies.count >= request.expected {
          finish(id)
        }
      }
    default:
      break
    }
  }

  /// Hands `message`, an event, to `onEvent`, with its session on the machine it came from.
  private func deliver(_ message: MeshMessage) {
    guard let event = message.event else {
      return
    }
    let session = MeshSession(
      router: self, event: event, arguments: message.arguments ?? [], from: message.from, id: message.id)
    dispatch(session)
  }

  /// Runs the handler of the event of `session`: the router's own for the events and the tunnels, else `onEvent`.
  private func dispatch(_ session: MeshSession) {
    let event = session.event
    if event == Self.eventsEvent {
      session.reply(described.keys.sorted().compactMap { described[$0]?.argument() })
      return
    }
    if event == Self.accessEvent {
      let tunnels = (currentStatus().tunnels ?? []).filter { $0.failure == nil }
      session.reply(tunnels.compactMap { try? JSONEncoder().encode($0) }.map { String(decoding: $0, as: UTF8.self) })
      return
    }
    onEvent?(event, session.arguments, session.from, session)
  }

  /// Tells a machine that just linked the links of the others, as their `peers`, so it knows the whole mesh at once
  /// rather than as each machine's links change.
  private func tellGraph(to link: MeshLink) {
    for (machine, peers) in graph.links where machine != name && machine != link.machine {
      write(MeshMessage(kind: .peers, from: machine, peers: peers), to: link)
    }
  }

  // MARK: Sessions

  /// Sends `arguments` back to the machine of `session`, once.
  fileprivate func reply(_ session: MeshSession, _ arguments: [String]) {
    queue.async {
      guard !session.replied else {
        return
      }
      if let local = session.local {
        session.replied = true
        local(arguments)
        return
      }
      guard session.from != self.name else {
        return
      }
      session.replied = true
      self.originate(
        MeshMessage(kind: .reply, from: self.name, arguments: arguments, replyTo: session.id, to: session.from))
    }
  }

  /// Sends `kind`, `output` or `prompt`, with `text` to the machine of `session`, a prompt's answer put in `box`.
  fileprivate func send(_ kind: MeshMessage.Kind, _ text: String, for session: MeshSession, waiting box: AnswerBox?) {
    queue.async {
      let message = MeshMessage(
        kind: kind, from: self.name, arguments: [text], replyTo: session.id, to: session.from)
      if let box {
        self.waiting[message.id] = box
        box.id = message.id
      }
      self.originate(message)
    }
  }

  /// Asks the prompt `line` on the machine of `session` and returns its answer, nil after `timeout` seconds. Blocks:
  /// never on the queue.
  fileprivate func ask(_ line: String, for session: MeshSession, timeout: Double) -> String? {
    let box = AnswerBox()
    send(.prompt, line, for: session, waiting: box)
    _ = box.semaphore.wait(timeout: .now() + timeout)
    queue.sync {
      if let id = box.id {
        waiting[id] = nil
      }
    }
    return box.line
  }

  /// Sends `message`, from this machine, to every link.
  private func originate(_ message: MeshMessage) {
    _ = seen.insert(message.id)
    pass(message, except: nil)
  }

  /// Passes `message` on to every other machine linked, or only to the one it is `to` when linked to it, so a stream of
  /// events for one machine (e.g. the keyboard and mouse it is lent) does not reach the others.
  private func pass(_ message: MeshMessage, except source: MeshLink?) {
    if let target = message.to, let direct = links.last(where: { $0.machine == target && $0 !== source }) {
      write(message, to: direct)
      return
    }
    for link in links where link !== source && link.machine != nil {
      write(message, to: link)
    }
  }

  private func finish(_ id: String) {
    guard let request = pending.removeValue(forKey: id) else {
      return
    }
    request.done(request.replies)
  }
}

/// The handling of an event from another machine: replies to it, once, and meanwhile shows text and asks questions on
/// that machine, e.g. `mesh sync` asking there whether to push here.
public final class MeshSession: @unchecked Sendable {
  public let event: String
  public let arguments: [String]
  /// The machine the event comes from.
  public let from: String
  /// The id of the event.
  let id: String
  private weak var router: MeshRouter?
  /// Whether it replied, read and written on the router's queue.
  fileprivate var replied = false
  /// Where its reply goes when a command on this machine asked this machine (`MeshRouter.answerHere`).
  fileprivate var local: (([String]) -> Void)?

  fileprivate init(router: MeshRouter, event: String, arguments: [String], from: String, id: String) {
    self.router = router
    self.event = event
    self.arguments = arguments
    self.from = from
    self.id = id
  }

  /// Sends `arguments` back as the reply, once.
  public func reply(_ arguments: [String]) {
    router?.reply(self, arguments)
  }

  /// Shows `text` on the machine of the event.
  public func print(_ text: String) {
    router?.send(.output, text, for: self, waiting: nil)
  }

  /// Asks the prompt `line` (see `PromptProtocol`) on the machine of the event, and returns the answer line, nil
  /// when it does not come within `timeout` seconds or the router is gone. Blocks: never on the router's queue.
  public func ask(_ line: String, timeout: Double = MeshRouter.commandRequestSeconds) -> String? {
    return router?.ask(line, for: self, timeout: timeout)
  }
}
