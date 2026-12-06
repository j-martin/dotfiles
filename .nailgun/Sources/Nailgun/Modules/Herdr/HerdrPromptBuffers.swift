import Foundation
import MinigunCore
import NailgunCore

/// The unsent prompts of one agent, in the `prompts.yaml` of a space: a live one, or an orphaned group's, its agent
/// as recorded then.
struct HerdrPendingPrompts {
  /// The space folder holding the buffer.
  var space: String
  var group: Int
  var agent: PromptAgent
  var prompts: [PromptBuffer.Prompt]
}

/// Buffers prompts for agents in the `prompts.yaml` of their space, and sends an agent its unsent ones as one
/// message. Every method runs `hc` or reads files: call them off the main thread.
struct HerdrPromptBuffers {
  let client: HerdrClient
  let store: SpaceStore
  let log: (String, String) -> Void

  /// Returns the agent `program` in the terminal at `address` as its buffers know it: the pid of its foreground
  /// program, the agent, else the terminal's own, and its live folder.
  static func agent(_ address: String, details: HcDetails?, program: String?) -> PromptAgent {
    return PromptAgent(
      address: address, pid: details?.foreground?.pid ?? details?.pid, name: details?.name, cwd: details?.liveCwd,
      program: program)
  }

  /// Returns the space of the agent at `address` (see `HerdrSpaceFinder.agentSpace`), else `catchall`.
  func space(of address: String, details: HcDetails?, layout: HerdrLayout?) throws -> Space {
    let spaces = store.list()
    let found = HerdrSpaceFinder.agentSpace(
      terminal: address, label: details?.labels?["jm.space"], cwd: details?.liveCwd, spaces: spaces, layout: layout
    ) { store.which($0, homeRoot: false, among: spaces) }
    return try found ?? store.ensureCatchall()
  }

  /// Returns the unsent prompts of the live `agents`, across the buffers of every space.
  func pending(for agents: [PromptAgent]) -> [HerdrPendingPrompts] {
    var found: [HerdrPendingPrompts] = []
    for (space, buffer) in buffers() {
      for agent in agents {
        guard let group = buffer.group(for: agent), !found.contains(where: { $0.space == space && $0.group == group })
        else {
          continue
        }
        let unsent = buffer.groups[group].unsent
        if !unsent.isEmpty {
          found.append(HerdrPendingPrompts(space: space, group: group, agent: agent, prompts: unsent))
        }
      }
    }
    return found
  }

  /// Returns the unsent prompts whose agent is none of the live `agents`, across the buffers of every space, each with
  /// its agent as recorded.
  func orphans(live agents: [PromptAgent]) -> [HerdrPendingPrompts] {
    return buffers().flatMap { space, buffer in
      buffer.orphans(live: agents).map { group in
        let recorded = buffer.groups[group].agent
        let agent = PromptAgent(
          address: recorded.session, pid: recorded.pid, name: recorded.session, cwd: recorded.cwd,
          program: recorded.name)
        return HerdrPendingPrompts(space: space, group: group, agent: agent, prompts: buffer.groups[group].unsent)
      }
    }
  }

  /// Removes the unsent prompts of `pending`'s group.
  func discard(_ pending: HerdrPendingPrompts) throws {
    try SpaceLock.with(space: pending.space) {
      guard var buffer = try load(pending.space), let group = buffer.group(for: pending.agent) else {
        return
      }
      buffer.discardUnsent(group: group)
      try save(buffer, in: pending.space)
    }
  }

  /// Returns the buffer of every space holding one, by space folder.
  private func buffers() -> [(String, PromptBuffer)] {
    return store.list().compactMap { space in
      do {
        return try load(space.path).map { (space.path, $0) }
      } catch {
        log("Could not read \(PromptBuffer.path(inSpace: space.path)): \(error)", "error")
        return nil
      }
    }
  }

  /// Appends `prompt` to the buffer of `agent` in the space at `space`.
  func add(_ prompt: String, source: [String: String], for agent: PromptAgent, in space: String) throws {
    try SpaceLock.with(space: space) {
      var buffer = try load(space) ?? PromptBuffer()
      buffer.add(prompt, source: source, for: agent, at: Date())
      try save(buffer, in: space)
    }
  }

  /// Types `text` into the agent at `address` and presses Enter. Returns whether it was sent.
  func send(_ text: String, to address: String) -> Bool {
    do {
      try HcSocket.send(address, text)
      return true
    } catch {
      log("Could not send to \(address): \(error)", "error")
      return false
    }
  }

  /// Sends the unsent prompts of `pending` to its agent as one message, then stamps them sent, leaving any added
  /// since alone. Returns whether they were sent.
  func submit(_ pending: HerdrPendingPrompts) -> Bool {
    guard send(PromptBuffer.message(pending.prompts), to: pending.agent.address) else {
      return false
    }
    markSent(pending)
    return true
  }

  /// Stamps the unsent prompts of `pending` sent, leaving any added since alone.
  func markSent(_ pending: HerdrPendingPrompts) {
    do {
      try SpaceLock.with(space: pending.space) {
        guard var buffer = try load(pending.space), let group = buffer.group(for: pending.agent) else {
          return
        }
        buffer.markSent(group: group, count: pending.prompts.count, at: Date())
        try save(buffer, in: pending.space)
      }
    } catch {
      log("Sent the buffered prompts of \(pending.agent.address) but could not mark them sent: \(error)", "error")
    }
  }

  /// Returns the buffer of the space at `space`, nil without one; throws when it cannot be read, so it is never
  /// overwritten.
  private func load(_ space: String) throws -> PromptBuffer? {
    let path = PromptBuffer.path(inSpace: space)
    guard FileManager.default.fileExists(atPath: path) else {
      return nil
    }
    return try PromptBuffer.parse(String(contentsOfFile: path, encoding: .utf8))
  }

  private func save(_ buffer: PromptBuffer, in space: String) throws {
    try buffer.yaml().write(toFile: PromptBuffer.path(inSpace: space), atomically: true, encoding: .utf8)
  }
}
