import Foundation

extension SpaceCLI {
  /// Runs `space send [--space <space>] [--agent <address>] [--] [text...]`: sends the text (else stdin when piped,
  /// else asked) as a prompt, with Enter, to an agent running in the space (the current one by default), picked when
  /// several run, and prints its address.
  static func send(_ arguments: Arguments, settings: SpacesSettings, prompter: Prompter) throws -> Int32 {
    let space = try currentSpace(arguments, settings: settings, prompter: prompter)
    var text = arguments.positionals.joined(separator: " ")
    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, isatty(STDIN_FILENO) == 0,
      !(prompter is JSONPrompter)
    {
      text = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
    }
    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      text = try prompter.text("Prompt for an agent of \(space.displayName)", initial: "")
    }
    text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else {
      throw SpaceStore.Failure(description: "No prompt: nothing sent")
    }
    guard HcSocket.isAvailable else {
      throw SpaceStore.Failure(description: "space send prompts an agent in Herdr, and Herdr is not running")
    }
    let agents = SpaceSend.agents(
      of: space, among: try HcSocket.terminals(labels: [:]).compactMap(SpaceAgent.of))
    let agent: SpaceAgent
    if let address = arguments.value("agent") {
      guard let given = agents.first(where: { $0.address == address }) else {
        throw SpaceStore.Failure(description: "No agent \(address) runs in \(space.displayName)")
      }
      agent = given
    } else if agents.count == 1 {
      agent = agents[0]
    } else if agents.isEmpty {
      throw SpaceStore.Failure(
        description: "No agent runs in \(space.displayName): start one (space agent, msg) or resume one (msu)")
    } else {
      agent =
        agents[
          try prompter.pickOne("Agent of \(space.displayName)", items: agents.map { SpaceSend.label($0, in: space) })]
    }
    try HcSocket.send(agent.address, text)
    printError("Sent to \(agent.program) \(agent.address) in \(space.displayName)")
    print(agent.address)
    return 0
  }
}
