import Foundation

/// A running agent (Claude, Copilot, OpenCode) `space send` can prompt.
public struct SpaceAgent: Equatable, Sendable {
  public var address: String
  /// Its program, e.g. `claude`.
  public var program: String
  public var cwd: String
  /// Its `jm.space` label.
  public var space: String?
  /// What it says it is doing, e.g. `working`.
  public var status: String?

  /// Returns an agent.
  public init(address: String, program: String, cwd: String, space: String? = nil, status: String? = nil) {
    self.address = address
    self.program = program
    self.cwd = cwd
    self.space = space
    self.status = status
  }

  /// Returns the agent a Herdr terminal runs, nil for another program or a helper terminal of an agent.
  public static func of(_ terminal: HcCoreTerminal) -> SpaceAgent? {
    guard terminal.parent == nil, terminal.state == nil || terminal.state == "live",
      let program = terminal.details.foreground?.argv?.first.map({ ($0 as NSString).lastPathComponent }),
      AgentSession.tools.contains(program)
    else {
      return nil
    }
    return SpaceAgent(
      address: terminal.address, program: program, cwd: terminal.details.liveCwd ?? terminal.details.cwd ?? "",
      space: terminal.details.labels?["jm.space"], status: terminal.status?.state)
  }
}

/// What `space send` sends a prompt to: the agents running in a space.
public enum SpaceSend {
  /// Returns the agents of `space` among `agents`: labeled with it, or running in its directory.
  public static func agents(of space: Space, among agents: [SpaceAgent]) -> [SpaceAgent] {
    return agents.filter { $0.space == space.path || AgentSessionFinder.isInside($0.cwd, [space.path]) }
  }

  /// Returns the picker row of `agent`: its program and address, its directory within `space`, and its status.
  public static func label(_ agent: SpaceAgent, in space: Space) -> String {
    let directory =
      agent.cwd.hasPrefix(space.path + "/") ? String(agent.cwd.dropFirst(space.path.count + 1)) : "(root)"
    return ["\(agent.program) \(agent.address)", directory, agent.status].compactMap { $0 }.joined(separator: " · ")
  }
}
