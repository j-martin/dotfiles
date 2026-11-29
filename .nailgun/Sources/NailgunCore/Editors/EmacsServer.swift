import Foundation

/// The Emacs server protocol `emacsclient` speaks over the server socket: space separated `-command argument`
/// requests on one line, arguments quoted, answered by `-print`, `-print-nonl` and `-error` lines.
public enum EmacsServer {
  /// An answer of the server.
  public enum Answer: Equatable, Sendable {
    /// What an `-eval` printed, unquoted, empty for none.
    case value(String)
    case error(String)
  }

  /// Returns the server socket of Emacs, `server` in `emacs<uid>` of the temporary directory, like `emacsclient`.
  public static func socketPath(temporaryDirectory: String, uid: UInt32) -> String {
    return (temporaryDirectory as NSString).appendingPathComponent("emacs\(uid)/server")
  }

  /// Returns `argument` quoted: `&` doubled, spaces as `&_`, newlines as `&n`, and a leading `-` as `&-`.
  public static func quote(_ argument: String) -> String {
    var quoted = ""
    for (index, character) in argument.enumerated() {
      switch character {
      case "&": quoted += "&&"
      case " ": quoted += "&_"
      case "\n": quoted += "&n"
      case "-" where index == 0: quoted += "&-"
      default: quoted.append(character)
      }
    }
    return quoted
  }

  /// Returns `argument` unquoted, the reverse of `quote`.
  public static func unquote(_ argument: Substring) -> String {
    var unquoted = ""
    var escaping = false
    for character in argument {
      if escaping {
        switch character {
        case "_": unquoted.append(" ")
        case "n": unquoted.append("\n")
        default: unquoted.append(character)
        }
        escaping = false
      } else if character == "&" {
        escaping = true
      } else {
        unquoted.append(character)
      }
    }
    return unquoted
  }

  /// Returns the request evaluating `sexp` in the current frame, not waiting for it when `wait` is false.
  public static func evalRequest(_ sexp: String, wait: Bool) -> String {
    return "-current-frame " + (wait ? "" : "-nowait ") + "-eval " + quote(sexp) + " \n"
  }

  /// Returns the request visiting `file`, e.g. an `org-protocol://` URL, without waiting.
  public static func visitRequest(_ file: String) -> String {
    return "-current-frame -nowait -file " + quote(file) + " \n"
  }

  /// Returns the answer of the server's `response`: the first error, else the printed value.
  public static func answer(_ response: String) -> Answer {
    var value = ""
    for line in response.split(separator: "\n") {
      if line.hasPrefix("-error ") {
        return .error(unquote(line.dropFirst("-error ".count)))
      }
      if line.hasPrefix("-print ") {
        value = unquote(line.dropFirst("-print ".count))
      } else if line.hasPrefix("-print-nonl ") {
        value += unquote(line.dropFirst("-print-nonl ".count))
      }
    }
    return .value(value.hasSuffix("\n") ? String(value.dropLast()) : value)
  }
}
