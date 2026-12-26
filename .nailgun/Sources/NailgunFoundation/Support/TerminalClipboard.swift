import Foundation

/// Copies text to the clipboard from a terminal command, without AppKit: `pbcopy` on a Mac, `wl-copy`, `xclip` or
/// `xsel` on Linux, else the terminal's own (OSC 52), e.g. over ssh.
public enum TerminalClipboard {
  /// The programs tried in turn, with their arguments.
  static let programs: [(String, [String])] = [
    ("pbcopy", []), ("wl-copy", []), ("xclip", ["-selection", "clipboard"]), ("xsel", ["--clipboard", "--input"]),
  ]

  /// Copies `text`; throws when nothing could.
  public static func copy(_ text: String) throws {
    for (program, arguments) in programs where Shell.has(program) {
      if (try? Shell.run(program, arguments, input: Data(text.utf8))) != nil {
        return
      }
    }
    guard isatty(STDERR_FILENO) == 1 else {
      throw Shell.Failure(command: "copy", status: 1, output: "No clipboard program, and no terminal to copy through")
    }
    FileHandle.standardError.write(Data(osc52(text).utf8))
  }

  /// The OSC 52 sequence asking the terminal to copy `text`.
  static func osc52(_ text: String) -> String {
    return "\u{1b}]52;c;\(Data(text.utf8).base64EncodedString())\u{7}"
  }
}
