import Foundation

/// Finds the agent sessions run in directories: Claude's (`~/.claude/projects/<directory>/<id>.jsonl`), Copilot's
/// (`~/.copilot/session-state/<id>/workspace.yaml`) and OpenCode's (`~/.local/share/opencode/opencode.db`).
public struct AgentSessionFinder {
  public var home: String
  /// Returns the rows of an OpenCode query as JSON (`sqlite3 -json`), nil when it cannot run.
  public var openCodeRows: (String) -> Data?

  /// Bytes read at each end of a Claude session file, which can be large: its directory and title are near its ends.
  static let claudeReadLength = 256 * 1024

  /// Returns the finder of `home`'s stores, OpenCode's read with `sqlite3`.
  public init(home: String = NSHomeDirectory(), openCodeRows: ((String) -> Data?)? = nil) {
    self.home = home
    let database = home + "/.local/share/opencode/opencode.db"
    self.openCodeRows =
      openCodeRows ?? { query in
        guard FileManager.default.fileExists(atPath: database) else {
          return nil
        }
        return try? Shell.run("sqlite3", ["-json", database, query])
      }
  }

  /// Returns the sessions run in one of `directories` or below, the ones already `known` (by key) with that last update
  /// left unread.
  public func sessions(in directories: [String], known: [String: Date] = [:]) -> [AgentSession] {
    let directories = directories.filter { !$0.isEmpty }
    guard !directories.isEmpty else {
      return []
    }
    return claude(in: directories, known: known) + copilot(in: directories) + openCode(in: directories)
  }

  /// Returns whether `cwd` is one of `directories` or below one.
  static func isInside(_ cwd: String, _ directories: [String]) -> Bool {
    return directories.contains { cwd == $0 || cwd.hasPrefix($0.hasSuffix("/") ? $0 : $0 + "/") }
  }

  /// Returns the name Claude gives the project directory of `path`: each character but a letter or digit made `-`.
  static func claudeDirectory(of path: String) -> String {
    return String(path.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
  }

  func claude(in directories: [String], known: [String: Date]) -> [AgentSession] {
    let projects = home + "/.claude/projects"
    let names = (try? FileManager.default.contentsOfDirectory(atPath: projects)) ?? []
    let prefixes = directories.map(Self.claudeDirectory)
    var found: [AgentSession] = []
    for name in names where prefixes.contains(where: { name.hasPrefix($0) }) {
      let directory = projects + "/" + name
      let files = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
      for file in files where file.hasSuffix(".jsonl") {
        let id = String(file.dropLast(".jsonl".count))
        let path = directory + "/" + file
        let modified = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        if let modified, let seen = known["claude:" + id], seen >= modified {
          continue
        }
        guard let (cwd, title) = Self.readClaude(path), Self.isInside(cwd, directories) else {
          continue
        }
        found.append(AgentSession(tool: "claude", id: id, title: title, cwd: cwd, updated: modified))
      }
    }
    return found
  }

  /// Returns the directory and title of the Claude session file at `path`, read at both ends: its last custom or AI
  /// title, else its first prompt; nil without a directory.
  static func readClaude(_ path: String) -> (cwd: String, title: String?)? {
    guard let handle = FileHandle(forReadingAtPath: path) else {
      return nil
    }
    defer { try? handle.close() }
    let head = String(decoding: (try? handle.read(upToCount: claudeReadLength)) ?? Data(), as: UTF8.self)
    let size = (try? handle.seekToEnd()) ?? 0
    var tail = ""
    if size > UInt64(claudeReadLength) {
      try? handle.seek(toOffset: size - UInt64(claudeReadLength))
      tail = String(decoding: (try? handle.read(upToCount: claudeReadLength)) ?? Data(), as: UTF8.self)
    }
    return parseClaude(head: head, tail: tail)
  }

  /// Returns the directory and title of a Claude session from the text at its start and end, see `readClaude`.
  static func parseClaude(head: String, tail: String) -> (cwd: String, title: String?)? {
    guard let cwd = head.firstMatch(of: /"cwd":"((?:[^"\\]|\\.)*)"/).flatMap({ unescape(String($0.1)) }) else {
      return nil
    }
    let titles = /"(?:customTitle|aiTitle)":"((?:[^"\\]|\\.)*)"/
    let title =
      (tail.matches(of: titles).last ?? head.matches(of: titles).last).flatMap { unescape(String($0.1)) }
      ?? head.firstMatch(of: /"role":"user","content":"((?:[^"\\]|\\.)*)"/).flatMap { unescape(String($0.1)) }
      .map { String($0.split(separator: "\n").first ?? "").prefix(100) }.map(String.init)
    return (cwd, title)
  }

  private static func unescape(_ text: String) -> String? {
    return (try? JSONDecoder().decode(String.self, from: Data("\"\(text)\"".utf8)))
  }

  func copilot(in directories: [String]) -> [AgentSession] {
    let states = home + "/.copilot/session-state"
    let ids = (try? FileManager.default.contentsOfDirectory(atPath: states)) ?? []
    return ids.compactMap { id in
      guard let text = try? String(contentsOfFile: states + "/" + id + "/workspace.yaml", encoding: .utf8) else {
        return nil
      }
      return Self.parseCopilot(text, id: id).flatMap { Self.isInside($0.cwd, directories) ? $0 : nil }
    }
  }

  /// Returns the session of a Copilot `workspace.yaml`, nil without a directory.
  static func parseCopilot(_ text: String, id: String) -> AgentSession? {
    var fields: [String: String] = [:]
    for line in text.split(separator: "\n") {
      guard let colon = line.firstIndex(of: ":"), !line.hasPrefix(" ") else {
        continue
      }
      fields[String(line[..<colon])] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    }
    guard let cwd = fields["cwd"], !cwd.isEmpty else {
      return nil
    }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return AgentSession(
      tool: "copilot", id: fields["id"] ?? id, title: fields["name"].flatMap { $0.isEmpty ? nil : $0 }, cwd: cwd,
      updated: fields["updated_at"].flatMap { formatter.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) })
  }

  struct OpenCodeRow: Decodable {
    var id: String
    var directory: String
    var title: String?
    var updated: Double?

    enum CodingKeys: String, CodingKey {
      case id, directory, title
      case updated = "time_updated"
    }
  }

  /// The OpenCode tables of sessions, newest schema first: `session_v2` since OpenCode 2, `session` before.
  static let openCodeTables = ["session_v2", "session"]

  func openCode(in directories: [String]) -> [AgentSession] {
    var rows: [OpenCodeRow] = []
    for table in Self.openCodeTables {
      let query = "select id, directory, title, time_updated from \(table) where parent_id is null"
      if let data = openCodeRows(query), let decoded = try? JSONDecoder().decode([OpenCodeRow].self, from: data) {
        rows = decoded
        break
      }
    }
    return rows.filter { Self.isInside($0.directory, directories) }.map { row in
      AgentSession(
        tool: "opencode", id: row.id, title: row.title, cwd: row.directory,
        updated: row.updated.map { Date(timeIntervalSince1970: $0 / 1000) })
    }
  }
}
