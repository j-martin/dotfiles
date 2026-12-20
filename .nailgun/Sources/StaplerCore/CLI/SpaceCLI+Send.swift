import Foundation

extension SpaceCLI {
  /// Runs `space send [--space <space>] [--agent <address>] [--] [text...]`: sends the text (else stdin when piped,
  /// else asked) as a prompt, with Enter, to an agent running in the space (the current one by default), picked when
  /// several run, and prints its address.
  static func send(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    let text = try promptText(arguments, title: "Prompt for an agent of \(space.displayName)", prompter: prompter)
    let agent = try pickAgent(of: space, arguments: arguments, prompter: prompter)
    try HcSocket.send(agent.address, text)
    printError("Sent to \(agent.program) \(agent.address) in \(space.displayName)")
    print(agent.address)
    return 0
  }

  /// Returns the prompt of `arguments`: its positionals, else stdin when piped, else asked as `title`; fails when empty.
  static func promptText(_ arguments: Arguments, title: String, prompter: Prompter) throws -> String {
    var text = arguments.positionals.joined(separator: " ")
    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, isatty(STDIN_FILENO) == 0,
      !(prompter is JSONPrompter)
    {
      text = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
    }
    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      text = try prompter.text(title, initial: "")
    }
    text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else {
      throw SpaceStore.Failure(description: "No prompt: nothing done")
    }
    return text
  }

  /// Returns the agents running in `space`, failing without Herdr.
  static func agents(of space: Space) throws -> [SpaceAgent] {
    guard HcSocket.isAvailable else {
      throw SpaceStore.Failure(description: "Prompting an agent needs Herdr, and Herdr is not running")
    }
    return SpaceSend.agents(of: space, among: try HcSocket.terminals(labels: [:]).compactMap(SpaceAgent.of))
  }

  /// Returns the agent of `space` named by `--agent`, else its only one, else the one picked.
  static func pickAgent(of space: Space, arguments: Arguments, prompter: Prompter) throws -> SpaceAgent {
    let agents = try agents(of: space)
    if let address = arguments.value("agent") {
      guard let given = agents.first(where: { $0.address == address }) else {
        throw SpaceStore.Failure(description: "No agent \(address) runs in \(space.displayName)")
      }
      return given
    }
    if agents.count == 1 {
      return agents[0]
    }
    guard !agents.isEmpty else {
      throw SpaceStore.Failure(
        description: "No agent runs in \(space.displayName): start one (space agent, msg) or resume one (msu)")
    }
    return agents[
      try prompter.pickOne("Agent of \(space.displayName)", items: agents.map { SpaceSend.label($0, in: space) })]
  }
}
