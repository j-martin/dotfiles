import Foundation
import MeshCore
import NIOSSH
import Observation
import UIKit

/// The device's node of the mesh: links to every host it knows over SSH, relinks them every 10 seconds and when the
/// app comes back, sends events and requests, and answers the events of the other machines.
@MainActor
@Observable
final class MeshClient {
  /// An event another machine sent the device.
  struct Received: Identifiable {
    let id = UUID()
    let date: Date
    let event: String
    let arguments: [String]
    let from: String
  }

  /// An event the machines handle, with the machines handling it.
  struct EventOption: Identifiable {
    var id: String { info.event }
    let info: MeshEventInfo
    let machines: [String]
  }

  /// A line of the log shown in the app.
  struct LogLine: Identifiable {
    let id = UUID()
    let date: Date
    let level: String
    let text: String
  }

  /// How long a request waits for its replies.
  static let requestSeconds = 30.0
  /// How long pausing and resuming wait for the machines, whose pause can take seconds (Brave's tabs).
  private static let mediaSeconds = 5.0
  private static let relinkSeconds = 10.0
  private static let keptLines = 200
  private static let hostsKey = "hosts"
  private static let nameKey = "deviceName"
  private static let machinesKey = "knownMachines"
  private static let addressesKey = "learnedAddresses"
  /// The addresses kept by machine, the latest told first, as the Macs keep them (`MeshAddresses`).
  private static let maxAddresses = 16
  private static let eventsSeconds = 5.0

  private(set) var status: MeshStatus
  private(set) var received: [Received] = []
  private(set) var log: [LogLine] = []
  /// Why the device has no SSH key, when it could not be made.
  private(set) var keyFailure: String?
  /// The events the machines reachable said they handle, by name.
  private(set) var events: [EventOption] = []
  /// The lines listing the values of each event of `listedEvents`, by event then machine.
  private(set) var listings: [String: [String: [String]]] = [:]
  private(set) var loadingEvents = false
  /// The agents of every machine (`fetchAgents`), asked again every `agentsSeconds` while the app runs, whichever tab
  /// shows, so the Shells tab has them at once.
  private(set) var agents: [MeshAgent] = []
  private(set) var loadingAgents = false
  /// The agent to attach to, e.g. the one of a notification tapped; the Shells tab opens it.
  var openAgent: MeshAgent?
  @ObservationIgnored private var agentsTask: Task<Void, Never>?
  /// The machines reachable when the events were last asked, nil before the first time: once they change, e.g. a link
  /// up after the Send tab asked, the events are asked again.
  private var eventsMachines: Set<String>?
  /// Every machine the device reached once, kept to tell which are not reachable now.
  private(set) var knownMachines: Set<String> {
    didSet { UserDefaults.standard.set(knownMachines.sorted(), forKey: Self.machinesKey) }
  }
  /// The addresses each machine told (`mesh.addresses`), by machine, tried after a host's own.
  private var learnedAddresses: [String: [String]] {
    didSet { save(learnedAddresses, as: Self.addressesKey) }
  }
  /// The hosts asked their addresses since they last became reachable.
  private var askedAddresses: Set<String> = []
  var hosts: [MeshHost] {
    didSet {
      save(hosts, as: Self.hostsKey)
      for host in oldValue where !hosts.contains(host) {
        connections[host.id]?.close()
      }
      relink()
    }
  }
  /// The device's name in the mesh.
  var name: String {
    didSet {
      guard name != oldValue, !name.isEmpty else {
        return
      }
      UserDefaults.standard.set(name, forKey: Self.nameKey)
      restart()
    }
  }

  let knownHosts = KnownHosts()
  /// The audio of the other apps of the device, paused and resumed with the machines (`MediaMesh`).
  let media = DeviceMedia()
  private let key: DeviceKey?
  private let transport: SSHMeshTransport
  private var router: MeshRouter
  private var connections: [UUID: SSHMeshConnection] = [:]
  /// The index in its `addresses` of the address each host is linked to, the next one tried once a link ends before
  /// it linked.
  private var addressIndex: [UUID: Int] = [:]
  /// The hosts linked since their link was opened.
  private var linkedSinceConnect: Set<UUID> = []
  /// The other addresses of each host that answered on its ssh port when its link last opened, the quickest first:
  /// those tried next once the link closes before it linked.
  private var answering: [UUID: [String]] = [:]
  private var timer: Timer?
  private let sink = LogSink()

  init() {
    let name = UserDefaults.standard.string(forKey: Self.nameKey) ?? Self.defaultName
    self.name = name
    hosts = Self.load([MeshHost].self, as: Self.hostsKey) ?? []
    knownMachines = Set(UserDefaults.standard.stringArray(forKey: Self.machinesKey) ?? [])
    learnedAddresses = Self.load([String: [String]].self, as: Self.addressesKey) ?? [:]
    transport = SSHMeshTransport(knownHosts: knownHosts)
    router = MeshRouter(name: name, log: sink.write)
    status = MeshStatus(name: name, links: [], machines: [:], down: [:])
    do {
      key = try DeviceKey.load()
    } catch {
      key = nil
      keyFailure = "\(error)"
    }
    sink.client = self
    media.log = { [weak self] text, level in self?.write(text, level: level) }
    wire(router)
  }

  /// Pauses every player of every machine, the device's too, then calls `done` with how many machines paused one.
  func pauseEverywhere(done: @escaping @MainActor (Int) -> Void) {
    let here = media.pause() ? 1 : 0
    request(MediaMesh.pauseEvent, arguments: [], to: nil, timeout: Self.mediaSeconds) { replies in
      done(here + replies.filter { (Int($0.arguments.first ?? "") ?? 0) > 0 }.count)
    }
  }

  /// Resumes what was paused on one machine only, the device included: the one that paused last, Music losing to any
  /// other player (`MediaMesh.choose`). Calls `done` with the machine resumed, nil when none paused anything.
  func resumeOne(done: @escaping @MainActor (String?) -> Void) {
    request(MediaMesh.resumableEvent, arguments: [], to: nil, timeout: Self.mediaSeconds) { replies in
      var paused = replies.compactMap { MediaMesh.paused(by: $0.from, reply: $0.arguments) }
      if let pausedAt = self.media.pausedAt {
        paused.append(MediaMesh.Paused(machine: self.name, pausedAt: pausedAt, musicOnly: false))
      }
      guard let machine = MediaMesh.choose(paused) else {
        done(nil)
        return
      }
      if machine == self.name {
        self.media.resume()
      } else {
        self.send(MediaMesh.resumeEvent, arguments: [], to: machine)
      }
      done(machine)
    }
  }

  /// Pauses every machine, e.g. for the watch's pause button; returns what it did.
  func pauseSummary() async -> String {
    let paused = await withCheckedContinuation { continuation in
      pauseEverywhere { continuation.resume(returning: $0) }
    }
    let summary = MediaMesh.pausedSummary(paused) ?? "Nothing playing"
    write("Watch: \(summary)", level: "info")
    return summary
  }

  /// Resumes on the machine that paused last, e.g. for the watch's play button; returns what it did.
  func resumeSummary() async -> String {
    let machine = await withCheckedContinuation { continuation in
      resumeOne { continuation.resume(returning: $0) }
    }
    let summary = MediaMesh.resumedSummary(machine)
    write("Watch: \(summary)", level: "info")
    return summary
  }

  /// Locks the screen of every Mac of the mesh, e.g. for the watch's lock button; returns what it did.
  func lockEverywhere() -> String {
    let machines = reachedMachines.count
    send("screen.lock", arguments: [])
    let summary = "Locked \(machines) machine" + (machines == 1 ? "" : "s")
    write("Watch: \(summary)", level: "info")
    return summary
  }

  /// Runs `body` once a machine of the mesh is reachable, linking the mesh for a moment when the app is in the
  /// background (the watch, Siri), within `seconds`; returns what `body` did, else that no machine is reachable.
  func whileLinked(
    _ name: String, within seconds: Double = 6, _ body: @MainActor () async -> String
  ) async -> String {
    let application = UIApplication.shared
    let task = application.beginBackgroundTask(withName: name)
    defer { application.endBackgroundTask(task) }
    if application.applicationState != .active {
      start()
    }
    var text = "No machine of the mesh reachable"
    if await waitUntilLinked(within: seconds) {
      text = await body()
    }
    if application.applicationState != .active {
      stop()
    }
    return text
  }

  /// Sends the mesh action `event` with `arguments` to `machine`, else every machine; returns what it did.
  func run(_ event: String, arguments: [String], on machine: String?) -> String {
    send(event, arguments: arguments, to: machine)
    let summary = "Sent \(event) to " + (machine ?? "every machine")
    write("Siri: \(summary)", level: "info")
    return summary
  }

  /// Waits up to `seconds` for every host set to link, as the app just started them; returns whether a machine is
  /// reachable by then.
  func waitUntilLinked(within seconds: Double) async -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    let wanted = Set(hosts.filter(\.isComplete).map(\.name))
    while !wanted.isSubset(of: reachedMachines), Date() < deadline {
      try? await Task.sleep(for: .milliseconds(250))
    }
    return !reachedMachines.isEmpty
  }

  /// The line to add to `~/.ssh/authorized_keys` on each host.
  var authorizedKey: String? {
    return key?.authorizedKey(comment: "nailgun@\(name)")
  }

  /// The other machines reachable, sorted.
  var machines: [String] {
    return status.machines.keys.filter { $0 != name }.sorted()
  }

  /// The machines known, from a host or reached once, not reachable now, sorted; a former name of a machine
  /// reachable, one of its addresses before its domain (`mac1624` of `mac1624.local`), is that machine.
  var unreachableMachines: [String] {
    let known = knownMachines.union(hosts.filter(\.isComplete).map(\.name))
    let reached = Set(status.machines.keys)
    var formerNames = Set<String>()
    for machine in reached {
      for address in learnedAddresses[machine] ?? [] {
        formerNames.insert(String(address.prefix { $0 != "." }))
      }
    }
    return known.subtracting(reached).subtracting(formerNames).subtracting([name]).sorted()
  }

  /// The addresses to link `host` at, in turn: its own, then those its machine told.
  func linkAddresses(of host: MeshHost) -> [String] {
    var seen = Set<String>()
    return (host.addresses + (learnedAddresses[host.name] ?? [])).filter { seen.insert($0).inserted }
  }

  /// Asks the hosts reachable their addresses, once each time they become so, keeping what they tell before what
  /// they told before, and trusting at them the host keys paired at their own.
  private func askAddresses(reached: Set<String>) {
    askedAddresses.formIntersection(reached)
    for host in hosts where host.isComplete && reached.contains(host.name) && !askedAddresses.contains(host.name) {
      askedAddresses.insert(host.name)
      request("mesh.addresses", arguments: [], to: host.name) { replies in
        guard let told = replies.first(where: { $0.from == host.name })?.arguments, !told.isEmpty else {
          return
        }
        var seen = Set<String>()
        let merged = Array(
          (told + (self.learnedAddresses[host.name] ?? [])).filter { seen.insert($0).inserted }.prefix(
            Self.maxAddresses))
        guard merged != self.learnedAddresses[host.name] else {
          return
        }
        self.learnedAddresses[host.name] = merged
        self.knownHosts.extendPairing(of: host.endpoint, to: merged.map { host.endpoint(of: $0) })
        self.write("\(host.name) may be reached at \(merged.joined(separator: ", "))", level: "info")
      }
    }
  }

  /// The machines a message goes through to reach `machine`, empty when it is linked; nil when it is not reachable.
  func route(to machine: String) -> [String]? {
    var previous: [String: String] = [:]
    var queue = [name]
    var seen: Set<String> = [name]
    while !queue.isEmpty {
      let current = queue.removeFirst()
      if current == machine {
        var path: [String] = []
        var step = previous[machine]
        while let hop = step, hop != name {
          path.insert(hop, at: 0)
          step = previous[hop]
        }
        return path
      }
      for peer in status.machines[current] ?? [] where !seen.contains(peer) {
        seen.insert(peer)
        previous[peer] = current
        queue.append(peer)
      }
    }
    return nil
  }

  /// Asks every machine reachable which events it handles (`MeshRouter.eventsEvent`).
  func loadEvents() {
    guard !loadingEvents else {
      return
    }
    loadingEvents = true
    eventsMachines = reachedMachines
    router.request(MeshRouter.eventsEvent, timeout: Self.eventsSeconds) { replies in
      Task { @MainActor in
        var infos: [String: MeshEventInfo] = [:]
        var machines: [String: [String]] = [:]
        for reply in replies {
          for info in reply.arguments.compactMap(MeshEventInfo.parse) where info.offered != false {
            infos[info.event] = info
            machines[info.event, default: []].append(reply.from)
          }
        }
        self.events = infos.keys.sorted().compactMap { event in
          infos[event].map { EventOption(info: $0, machines: (machines[event] ?? []).sorted()) }
        }
        self.loadingEvents = false
        self.loadListings()
        if self.eventsMachines != self.reachedMachines {
          self.loadEvents()
        }
      }
    }
  }

  /// The events whose one argument that needs a value has a listing event, e.g. `jobs.run`: sent from a menu of
  /// its values, the others' arguments being optional.
  var listedEvents: [EventOption] {
    return events.filter { option in
      let needed = option.info.arguments.filter { !$0.optional }
      return needed.count == 1 && option.info.arguments.first?.listedBy != nil
    }
  }

  /// Asks each machine handling an event of `listedEvents` for the values of its first argument, into `listings`.
  private func loadListings() {
    let wanted = listedEvents
    listings = listings.filter { event, _ in wanted.contains { $0.info.event == event } }
    for option in wanted {
      guard let argument = option.info.arguments.first, let listing = argument.listedBy else {
        continue
      }
      for machine in option.machines {
        request(listing, arguments: argument.listedWith ?? [], to: machine) { [weak self] replies in
          let lines = replies.filter { $0.from == machine }.flatMap(\.arguments)
          self?.listings[option.info.event, default: [:]][machine] = lines
        }
      }
    }
  }

  /// The other machines reachable now.
  var reachedMachines: Set<String> {
    return Set(status.machines.keys).subtracting([name])
  }

  /// Saves `host`, a new one or a change of one, then links it.
  func save(_ host: MeshHost) {
    if let index = hosts.firstIndex(where: { $0.id == host.id }) {
      hosts[index] = host
    } else {
      hosts.append(host)
    }
  }

  /// Signs in to `host`, as it is set, with the device's key, and checks its command is there; throws why not.
  func test(_ host: MeshHost) async throws {
    guard let key else {
      throw MeshFailure(description: keyFailure ?? "This device has no SSH key")
    }
    let program = host.command.split(separator: " ").first.map(String.init) ?? ""
    let check =
      program.contains("=") || program.isEmpty
      ? "true" : "test -x \(program) || { echo \"\(program) is missing\" >&2; exit 1; }"
    try await transport.run(check, on: host, key: key)
  }

  /// Links the hosts now, then every 10 seconds.
  func start() {
    relink()
    agentsTask?.cancel()
    agentsTask = Task { [weak self] in
      while !Task.isCancelled {
        await self?.reloadAgents()
        try? await Task.sleep(for: .seconds(Self.agentsSeconds))
      }
    }
    timer?.invalidate()
    timer = Timer.scheduledTimer(withTimeInterval: Self.relinkSeconds, repeats: true) { _ in
      MainActor.assumeIsolated { self.relink() }
    }
  }

  /// Asks every machine for its agents again, once a machine is reachable.
  func reloadAgents() async {
    guard await waitUntilLinked(within: 10) else {
      return
    }
    loadingAgents = true
    agents = await fetchAgents()
    loadingAgents = false
  }

  /// Opens the agent of a notification tapped in the Shells tab: the one listed, else one made of its terminal.
  func open(machine: String, terminal: String) {
    openAgent =
      agents.first { $0.machine == machine && $0.address == terminal }
      ?? MeshAgent(machine: machine, address: terminal, space: terminal, app: "", status: "blocked")
  }

  /// Ends every link, e.g. as the app goes to the background.
  func stop() {
    agentsTask?.cancel()
    agentsTask = nil
    timer?.invalidate()
    timer = nil
    for connection in connections.values {
      connection.close()
    }
  }

  /// Sends `event` to every other machine, or `machine`.
  func send(_ event: String, arguments: [String], to machine: String? = nil) {
    router.send(event, arguments: arguments, to: machine)
    let target = machine.map { " to \($0)" } ?? ""
    write("Sent \(([event] + arguments).joined(separator: " "))\(target)", level: "info")
  }

  /// The device's public key, an OpenSSH line, nil when it has none.
  var devicePublicKey: String? {
    return key.map { String(openSSHPublicKey: $0.sshKey.publicKey) }
  }

  /// The device's key for an SSH shell, nil when it has none.
  var shellKey: NIOSSHPrivateKey? {
    return key?.sshKey
  }

  /// The address of `host` its link uses, see `addressIndex`.
  func linkedAddress(of host: MeshHost) -> String {
    let addresses = linkAddresses(of: host)
    return addresses[(addressIndex[host.id] ?? 0) % addresses.count]
  }

  /// Sends `event` to every other machine, or `machine`, then calls `done` with their replies.
  func request(
    _ event: String, arguments: [String], to machine: String?, timeout: Double = requestSeconds,
    done: @escaping @MainActor ([MeshRouter.Reply]) -> Void
  ) {
    router.request(event, arguments: arguments, to: machine, timeout: timeout) { replies in
      Task { @MainActor in done(replies) }
    }
  }

  /// Links the hosts that have no link nor one opening.
  func relink() {
    guard let key else {
      return
    }
    let wanted = Set(hosts.filter(\.isComplete).map(\.id))
    for (id, connection) in connections where !wanted.contains(id) {
      connection.close()
    }
    for host in hosts where host.isComplete && connections[host.id] == nil {
      let addresses = linkAddresses(of: host)
      let index = (addressIndex[host.id] ?? 0) % addresses.count
      var target = host
      target.address = addresses[index]
      write("Linking \(host.name) at \(target.address)", level: "debug")
      linkedSinceConnect.remove(host.id)
      let router = router
      connections[host.id] = transport.connect(target, key: key, router: router) { reason in
        router.queue.async { router.setDown(host.name, reason) }
        Task { @MainActor in self.ended(host, reason: reason, router: router, index: index) }
      }
      let others = addresses.filter { $0 != target.address }
      answering[host.id] = []
      if !others.isEmpty {
        Task {
          let answered = await AddressProbe.answering(others, port: host.port)
          self.answering[host.id] = answered
        }
      }
    }
  }

  /// Pairs with `host`, listening with `mesh pair` and showing `code`: its machine authorizes the device's key,
  /// and gives its user, signed in as from then on, and its host keys, the only ones trusted. Saves and links it.
  func pair(_ host: MeshHost, code: String) async throws -> MeshHost {
    guard let key = authorizedKey else {
      throw MeshFailure(description: keyFailure ?? "This device has no SSH key")
    }
    guard let code = MeshPairing.normalized(code) else {
      throw MeshFailure(description: "Not a pairing code: \(code), it looks like K7QM-2XHD-9PWA")
    }
    let request = MeshPairing.Request(name: name, user: nil, key: key, code: code)
    var reply: MeshPairing.Reply?
    var failure: Error?
    for address in host.addresses where reply == nil {
      do {
        reply = try await DevicePairing.exchange(request, address: address, code: code)
      } catch {
        failure = failure ?? error
      }
    }
    guard let reply else {
      throw failure ?? MeshFailure(description: "No address of \(host.name) answered")
    }
    var paired = host
    paired.user = reply.user
    if paired.name.trimmingCharacters(in: .whitespaces).isEmpty {
      paired.name = reply.name
    }
    if !reply.hostKeys.isEmpty {
      for address in paired.addresses {
        knownHosts.pair(reply.hostKeys, for: paired.endpoint(of: address))
      }
    }
    save(paired)
    write("Paired with \(paired.name) as \(paired.user)", level: "info")
    connections[paired.id]?.close()
    relink()
    return paired
  }

  /// Adds the host of `invitation`, a QR code `mesh pair` shows, then pairs with it, its addresses tried in turn; a
  /// host of the same name is replaced. Returns the host paired.
  func pair(_ invitation: MeshPairing.Invitation) async throws -> MeshHost {
    var host = hosts.first { $0.name == invitation.name } ?? MeshHost(name: invitation.name, address: "", user: "")
    host.address = invitation.addresses[0]
    host.alternatives = Array(invitation.addresses.dropFirst())
    host.user = invitation.user
    return try await pair(host, code: invitation.code)
  }

  /// The machines reachable through the mesh without a host here, which `pair(machine:)` can pair with.
  var unpairedMachines: [String] {
    let hosted = Set(hosts.map(\.name))
    return machines.filter { !hosted.contains($0) }
  }

  /// Pairs with `machine`, reached through the mesh, over the mesh (`mesh.pair.invite`): once its user confirms
  /// there, it authorizes the device's key and replies its user, host keys and addresses, added as a host of its
  /// name, a host of the same name replaced. Returns the host paired.
  func pair(machine: String) async throws -> MeshHost {
    guard let key = authorizedKey else {
      throw MeshFailure(description: keyFailure ?? "This device has no SSH key")
    }
    let replies = await withCheckedContinuation { continuation in
      request(
        MeshPairInvite.event, arguments: [key], to: machine,
        timeout: Double(MeshPairInvite.confirmSeconds + 10)
      ) { continuation.resume(returning: $0) }
    }
    guard let reply = replies.first(where: { $0.from == machine }), let answer = MeshPairInvite.Answer(reply.arguments)
    else {
      throw MeshFailure(description: "\(machine) did not answer: is its nailgun up to date, and its user there?")
    }
    switch answer {
    case .refused(let reason):
      throw MeshFailure(description: "\(machine) refused: \(reason)")
    case .paired(let paired):
      guard let address = paired.addresses.first else {
        throw MeshFailure(description: "\(machine) told no address to reach it at")
      }
      var host = hosts.first { $0.name == paired.name } ?? MeshHost(name: paired.name, address: "", user: "")
      host.address = address
      host.alternatives = Array(paired.addresses.dropFirst())
      host.user = paired.user
      if !paired.hostKeys.isEmpty {
        for address in host.addresses {
          knownHosts.pair(paired.hostKeys, for: host.endpoint(of: address))
        }
      }
      save(host)
      write("Paired with \(host.name) as \(host.user) over the mesh", level: "info")
      connections[host.id]?.close()
      relink()
      return host
    }
  }

  /// Removes `host`: closes its link, and forgets the host keys of its addresses, so pairing again starts afresh.
  func delete(_ host: MeshHost) {
    hosts.removeAll { $0.id == host.id }
    connections[host.id]?.close()
    connections[host.id] = nil
    addressIndex[host.id] = nil
    for address in linkAddresses(of: host) {
      knownHosts.forget(host.endpoint(of: address))
    }
    learnedAddresses[host.name] = nil
    write("Deleted the host \(host.name)", level: "info")
  }

  /// Forgets the host key of `host`, to trust the one it presents next.
  func forgetHostKey(of host: MeshHost) {
    knownHosts.forget(host.endpoint)
    write("Forgot the host key of \(host.endpoint)", level: "info")
  }

  private func ended(_ host: MeshHost, reason: String?, router: MeshRouter, index: Int) {
    guard router === self.router else {
      return
    }
    connections[host.id] = nil
    let addresses = linkAddresses(of: host)
    let at = addresses.count > 1 ? " (at \(addresses[index % addresses.count]))" : ""
    write(
      "Link to \(host.name) ended\(at)" + (reason.map { ": \($0)" } ?? ""), level: reason == nil ? "info" : "error")
    if addresses.count > 1, !linkedSinceConnect.contains(host.id) {
      let failed = addresses[index % addresses.count]
      let quickest = answering[host.id]?.first { $0 != failed }.flatMap { addresses.firstIndex(of: $0) }
      let next = quickest ?? (index + 1) % addresses.count
      addressIndex[host.id] = next
      write("Trying \(host.name) at \(addresses[next]) next", level: "info")
    }
    refresh()
  }

  private func restart() {
    let old = router
    for connection in connections.values {
      connection.close()
    }
    connections = [:]
    old.queue.async { old.closeAll() }
    router = MeshRouter(name: name, log: sink.write)
    wire(router)
    refresh()
    relink()
  }

  private func wire(_ router: MeshRouter) {
    for info in Self.mediaEvents {
      router.describe(info)
    }
    router.onEvent = { event, arguments, from, session in
      Task { @MainActor in
        session.reply(self.answer(event))
        self.receive(event, arguments: arguments, from: from)
      }
    }
    router.onChange = {
      Task { @MainActor in self.refresh() }
    }
  }

  private func refresh() {
    let router = router
    router.queue.async {
      let status = router.currentStatus()
      Task { @MainActor in
        if router === self.router {
          self.status = status
          let reached = Set(status.machines.keys).subtracting([self.name])
          let linked = Set(status.links)
          self.linkedSinceConnect.formUnion(self.hosts.filter { linked.contains($0.name) }.map(\.id))
          if !reached.isSubset(of: self.knownMachines) {
            self.knownMachines.formUnion(reached)
          }
          self.askAddresses(reached: reached)
          if let asked = self.eventsMachines, asked != reached {
            self.loadEvents()
          }
        }
      }
    }
  }

  /// The media events the device handles, as the Macs do.
  private static let mediaEvents = [
    MeshEventInfo(
      event: MediaMesh.pauseEvent, summary: "Pauses the audio of the other apps, while Nailgun is open.",
      reply: "How many players it paused"),
    MeshEventInfo(event: MediaMesh.holdPauseEvent, summary: "Keeps the other apps paused, e.g. while a Mac dictates."),
    MeshEventInfo(
      event: MediaMesh.releaseHoldPauseEvent, summary: "Lets the other apps play again after media.holdPause."),
    MeshEventInfo(
      event: MediaMesh.resumableEvent, summary: "Tells when its last pause paused something, to resume one machine.",
      reply: "When it paused, and whether it paused Music only", offered: false),
    MeshEventInfo(event: MediaMesh.resumeEvent, summary: "Lets the apps its last pause paused play again."),
  ]

  /// Handles `event` when it is a media one, returning the reply.
  private func answer(_ event: String) -> [String] {
    switch event {
    case MediaMesh.pauseEvent:
      return [media.pause() ? "1" : "0"]
    case MediaMesh.holdPauseEvent:
      media.holdPause()
    case MediaMesh.releaseHoldPauseEvent:
      media.releaseHoldPause()
    case MediaMesh.resumableEvent:
      return media.pausedAt.map { MediaMesh.reply(pausedAt: $0, musicOnly: false) } ?? []
    case MediaMesh.resumeEvent:
      media.resume()
    default:
      break
    }
    return []
  }

  private func receive(_ event: String, arguments: [String], from: String) {
    received.insert(Received(date: Date(), event: event, arguments: arguments, from: from), at: 0)
    received = Array(received.prefix(Self.keptLines))
  }

  /// The device's APNs token, sent to every machine as the app links (`APNsDevices.registerEvent`), so they push to
  /// it when an agent needs the user.
  var pushToken: String? {
    didSet { registerPushToken() }
  }

  /// Sends the push token to every machine, once linked.
  func registerPushToken() {
    guard let token = pushToken else {
      return
    }
    #if DEBUG
      let environment = "development"
    #else
      let environment = "production"
    #endif
    Task {
      if await waitUntilLinked(within: 10) {
        send(APNsDevices.registerEvent, arguments: [token, environment])
      }
    }
  }

  func write(_ text: String, level: String) {
    log.insert(LogLine(date: Date(), level: level, text: text), at: 0)
    log = Array(log.prefix(Self.keptLines))
  }

  private static var defaultName: String {
    return UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
  }

  private func save<T: Encodable>(_ value: T, as key: String) {
    UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
  }

  private static func load<T: Decodable>(_ type: T.Type, as key: String) -> T? {
    return UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
  }
}

/// Hands the router's log to the client, from any thread.
private final class LogSink: @unchecked Sendable {
  @MainActor weak var client: MeshClient?

  func write(_ text: String, _ level: String) {
    Task { @MainActor in self.client?.write(text, level: level) }
  }
}
