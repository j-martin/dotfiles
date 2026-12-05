import Foundation

/// The `space` commands shared by `minigun` and `nailgun space`.
public enum SpaceCLI {
  /// Returns the usage text of `program`, e.g. `minigun` or `nailgun space`.
  public static func usage(program: String) -> String {
    return """
      Usage: \(program) <command> [options]

      Commands:
        help                                     Show this help
      """
  }

  /// Runs the command in `arguments` and returns the exit code.
  public static func run(_ arguments: [String], program: String) -> Int32 {
    switch arguments.first {
    case nil, "help", "--help":
      print(usage(program: program))
      return 0
    default:
      FileHandle.standardError.write(Data((usage(program: program) + "\n").utf8))
      return 1
    }
  }
}
