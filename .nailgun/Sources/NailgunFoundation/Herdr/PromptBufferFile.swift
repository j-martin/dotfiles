import Foundation

/// The `prompts.yaml` buffer of a space directory, read and written under the space's lock, shared by hyper+shift+i
/// (nailgun's Herdr module) and `space agents prompts`.
public struct PromptBufferFile {
  /// The space directory holding the buffer.
  public var space: String

  public init(space: String) {
    self.space = space
  }

  /// Returns the buffer, nil without one; throws when it cannot be read, so it is never overwritten.
  public func load() throws -> PromptBuffer? {
    let path = PromptBuffer.path(inSpace: space)
    guard FileManager.default.fileExists(atPath: path) else {
      return nil
    }
    return try PromptBuffer.parse(String(contentsOfFile: path, encoding: .utf8))
  }

  /// Changes the buffer with `change` under the space's lock, an empty one when it has none, then saves it.
  public func update(_ change: (inout PromptBuffer) throws -> Void) throws {
    try SpaceLock.with(space: space) {
      var buffer = try load() ?? PromptBuffer()
      try change(&buffer)
      try buffer.yaml().write(toFile: PromptBuffer.path(inSpace: space), atomically: true, encoding: .utf8)
    }
  }

  /// Appends `prompt` to the buffer of `agent`.
  public func add(_ prompt: String, source: [String: String] = [:], for agent: PromptAgent) throws {
    try update { $0.add(prompt, source: source, for: agent, at: Date()) }
  }

  /// Stamps the first `count` unsent prompts of `agent` sent, leaving any added since alone.
  public func markSent(_ count: Int, for agent: PromptAgent) throws {
    try update { buffer in
      if let group = buffer.group(for: agent) {
        buffer.markSent(group: group, count: count, at: Date())
      }
    }
  }

  /// Removes the unsent prompts of `agent`.
  public func discard(for agent: PromptAgent) throws {
    try update { buffer in
      if let group = buffer.group(for: agent) {
        buffer.discardUnsent(group: group)
      }
    }
  }

  /// Marks the buffer of `agent` to be sent once it is idle (`submitIdle`), or no longer.
  public func submitWhenIdle(_ on: Bool, for agent: PromptAgent) throws {
    try update { buffer in
      if let group = buffer.group(for: agent) {
        buffer.groups[group].submitWhenIdle = on
      }
    }
  }

  /// The label of an agent's terminal holding how many prompts its buffer has unsent, which the Herdr mods show.
  public static let countLabel = "jm.prompts"

  /// Returns the `countLabel` each of the live agent `terminals` needs, by address, only where it differs from the one
  /// it has: its unsent prompts across the buffers of `spaces`, an empty value removing the label.
  public static func countLabels(spaces: [String], terminals: [HcCoreTerminal]) -> [String: String] {
    let buffers = spaces.compactMap { try? PromptBufferFile(space: $0).load() }
    var changes: [String: String] = [:]
    for terminal in terminals where terminal.parent == nil {
      let agent = PromptAgent.of(terminal)
      let count = buffers.reduce(0) { total, buffer in
        total + (buffer.group(for: agent).map { buffer.groups[$0].unsent.count } ?? 0)
      }
      let wanted = count > 0 ? String(count) : ""
      if wanted != (terminal.details.labels?[countLabel] ?? "") {
        changes[terminal.address] = wanted
      }
    }
    return changes
  }

  /// Whether an agent of this Herdr status takes a prompt now: `idle` or `done`, never `working` nor `blocked`
  /// (waiting for an answer).
  public static func isReady(_ status: String?) -> Bool {
    return status == "idle" || status == "done"
  }

  /// Sends each agent among the live `terminals` that is ready (`isReady`) its unsent prompts as one message, when its
  /// buffer in one of `spaces` is marked `submitWhenIdle`, then stamps them sent; returns what was sent, by space directory.
  /// A space without a `prompts.yaml` costs a `stat`, and Herdr is only asked once a buffer waits.
  public static func submitIdle(
    spaces: [String], terminals: () throws -> [HcCoreTerminal], send: (String, String) throws -> Void
  ) throws -> [(space: String, agent: PromptAgent, count: Int)] {
    let waiting = try spaces.compactMap { space -> (PromptBufferFile, PromptBuffer)? in
      let file = PromptBufferFile(space: space)
      guard let buffer = try file.load(), buffer.groups.contains(where: { $0.submitWhenIdle && !$0.unsent.isEmpty })
      else {
        return nil
      }
      return (file, buffer)
    }
    guard !waiting.isEmpty else {
      return []
    }
    let live = try terminals().filter { $0.parent == nil && isReady($0.status?.state) }.map(PromptAgent.of)
    var sent: [(space: String, agent: PromptAgent, count: Int)] = []
    for (file, buffer) in waiting {
      for group in buffer.groups where group.submitWhenIdle && !group.unsent.isEmpty {
        guard let agent = live.first(where: group.matches) else {
          continue
        }
        try send(agent.address, PromptBuffer.message(group.unsent))
        try file.markSent(group.unsent.count, for: agent)
        sent.append((file.space, agent, group.unsent.count))
      }
    }
    return sent
  }
}
