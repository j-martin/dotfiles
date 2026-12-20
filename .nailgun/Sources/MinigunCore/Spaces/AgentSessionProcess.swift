import Foundation

/// Tells which agent session a running process is, for a terminal without a `jm.session` label, e.g. an agent started
/// outside the shell wrappers: Claude's from the file it keeps per process (`~/.claude/sessions/<pid>.json`), else
/// any agent's from the session its command line resumes.
public enum AgentSessionProcess {
  /// Returns the `jm.session` label (`<tool>:<id>`) of the process `pid` running `argv`, nil when it is not an agent
  /// or its session is unknown. `home` holds the agents' directories.
  public static func label(argv: [String], pid: Int?, home: String = NSHomeDirectory()) -> String? {
    guard let tool = tool(of: argv) else {
      return nil
    }
    if tool == "claude", let pid, let id = claudeSession(pid: pid, home: home) {
      return "claude:\(id)"
    }
    return resumed(argv).map { "\(tool):\($0)" }
  }

  /// Returns the agent `argv` runs, from its program's name, nil for another program.
  static func tool(of argv: [String]) -> String? {
    guard let program = argv.first.map({ URL(fileURLWithPath: $0).lastPathComponent }) else {
      return nil
    }
    return SpaceRun.agents.first { $0 == program }
  }

  /// Returns the session id Claude records for its process `pid`, nil when it records none.
  static func claudeSession(pid: Int, home: String) -> String? {
    let path = home + "/.claude/sessions/\(pid).json"
    guard let data = FileManager.default.contents(atPath: path),
      let decoded = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let id = decoded["sessionId"] as? String, !id.isEmpty
    else {
      return nil
    }
    return id
  }

  /// Returns the session `argv` resumes (`--resume <id>`, `--resume=<id>`, `--session <id>`, `--session=<id>`), nil
  /// when none.
  static func resumed(_ argv: [String]) -> String? {
    let options = ["--resume", "--session"]
    for (index, argument) in argv.enumerated() {
      for option in options {
        if argument.hasPrefix(option + "="), argument.count > option.count + 1 {
          return String(argument.dropFirst(option.count + 1))
        }
        if argument == option, index + 1 < argv.count, !argv[index + 1].hasPrefix("-") {
          return argv[index + 1]
        }
      }
    }
    return nil
  }
}
