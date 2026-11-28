import Foundation

/// The current session of iTerm2.
public struct ITermSession: Equatable, Sendable {
  public var name: String
  public var autoName: String
  public var path: String
  public var hostname: String
  public var username: String
  public var jobName: String
  public var commandLine: String

  /// Longest command line shown, in characters.
  public static let maxCommandLength = 200

  public init(
    name: String = "", autoName: String = "", path: String = "", hostname: String = "", username: String = "",
    jobName: String = "", commandLine: String = ""
  ) {
    self.name = name
    self.autoName = autoName
    self.path = path
    self.hostname = hostname
    self.username = username
    self.jobName = jobName
    self.commandLine = commandLine
  }

  /// The title of the session.
  public var title: String {
    return autoName.isEmpty ? name : autoName
  }

  /// The user and host, then the running command line, or its job.
  public var details: [String] {
    var lines = ["\(username)@\(hostname)"]
    if commandLine.count > Self.maxCommandLength {
      lines.append("$ " + commandLine.prefix(Self.maxCommandLength) + "…")
    } else if !commandLine.isEmpty {
      lines.append("$ " + commandLine)
    } else if !jobName.isEmpty {
      lines.append("$ " + jobName)
    }
    return lines
  }

  /// The working directory, nil when unknown.
  public var workingDirectory: String? {
    return path.isEmpty ? nil : path
  }
}
