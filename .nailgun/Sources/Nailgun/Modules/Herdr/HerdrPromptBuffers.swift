import Foundation
import MinigunCore
import NailgunCore

/// The unsent prompts of one agent, in the `prompts.yaml` of a space.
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

  /// Returns the agent in the terminal at `address` as its buffers know it: the pid of its foreground program, the
  /// agent, else the terminal's own.
  static func agent(_ address: String, details: HcDetails?) -> PromptAgent {
    return PromptAgent(address: address, pid: details?.foreground?.pid ?? details?.pid, name: details?.name)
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
    for space in store.list() {
      let buffer: PromptBuffer
      do {
        guard let loaded = try load(space.path) else {
          continue
        }
        buffer = loaded
      } catch {
        log("Could not read \(PromptBuffer.path(inSpace: space.path)): \(error)", "error")
        continue
      }
      for agent in agents {
        guard let group = buffer.group(for: agent),
          !found.contains(where: { $0.space == space.path && $0.group == group })
        else {
          continue
        }
        let unsent = buffer.groups[group].unsent
        if !unsent.isEmpty {
          found.append(HerdrPendingPrompts(space: space.path, group: group, agent: agent, prompts: unsent))
        }
      }
    }
    return found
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
    return client.run("hc", ["send", address, text]) != nil
  }

  /// Sends the unsent prompts of `pending` to its agent as one message, then stamps them sent, leaving any added
  /// since alone. Returns whether they were sent.
  func submit(_ pending: HerdrPendingPrompts) -> Bool {
    guard send(PromptBuffer.message(pending.prompts), to: pending.agent.address) else {
      return false
    }
    do {
      try SpaceLock.with(space: pending.space) {
        guard var buffer = try load(pending.space), let group = buffer.group(for: pending.agent) else {
          return
        }
        buffer.markSent(group: group, count: pending.prompts.count, at: Date())
        try save(buffer, in: pending.space)
      }
    } catch {
      log("Sent the buffered prompts to \(pending.agent.address) but could not mark them sent: \(error)", "error")
    }
    return true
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
