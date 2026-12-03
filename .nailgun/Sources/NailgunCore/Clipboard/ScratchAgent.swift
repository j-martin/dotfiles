import Foundation

/// Starts a scratch agent on a copied text in a new Herdr space with the shell's `atmp`, which asks for the agent and
/// works in a new temporary folder.
public enum ScratchAgent {
  /// Returns the command of the space: an interactive zsh running `atmp --edit <text>`, the text being the agent's
  /// prompt, edited first, in this space instead of a new tab, then a zsh. The text is an argument, so it is never parsed as shell.
  public static func argv(prompt: String) -> [String] {
    return [
      "/usr/bin/env", "__AGENT_RUN_HERE=1", "__HOME_SYNC_QUIET=1", "/bin/zsh", "-ic",
      #"atmp --edit "$1"; unset __AGENT_RUN_HERE; exec zsh -i"#, "zsh", prompt,
    ]
  }
}
