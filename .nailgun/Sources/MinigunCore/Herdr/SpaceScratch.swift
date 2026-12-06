import Foundation

/// What `space scratch` (the clipboard picker's scratch agent) asks and runs: a scratch space for a prompt, an agent
/// started in a tab of its Herdr space by the shell's `atmp`.
public enum SpaceScratch {
  /// Returns the title offered for the scratch space of `prompt`: its first six words, like `atmp` offers.
  public static func title(prompt: String) -> String {
    return prompt.split(whereSeparator: \.isWhitespace).prefix(6).joined(separator: " ")
  }

  /// Returns the program of the tab: an interactive zsh running `atmp --here --edit <prompt>`, which asks for the agent
  /// and lets the prompt be edited, then starts the agent in that tab, in the space it is in, then a zsh. The prompt is
  /// an argument, so it is never parsed as shell.
  public static func program(prompt: String) -> [String] {
    return [
      "env", "__AGENT_RUN_HERE=1", "__HOME_SYNC_QUIET=1", "zsh", "-i", "-c",
      #"atmp --here --edit "$1"; unset __AGENT_RUN_HERE; exec zsh -i"#, "zsh", prompt,
    ]
  }
}
