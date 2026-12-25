import Foundation

#if canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

/// `mesh sync`: the dotfiles synced here (`HomeSync`), then on each other machine in turn, its output shown here and its
/// questions (the leak checks, the push) asked here, again until a round where only the first machine pushed, so every
/// machine ends with every other's commits.
public enum MeshHomeSync {
  /// The event each other machine answers by syncing.
  public static let event = "home.sync"

  /// How a machine that syncs its dotfiles describes the event to the others, for `mesh sync` to know which to sync: a
  /// `mesh` command's own event, which the apps do not offer.
  public static let info = MeshEventInfo(
    event: event, summary: "Syncs the dotfiles (daemon sync), its output and questions on the machine asking",
    arguments: [.init(name: "options", summary: "The options of git sync", optional: true)],
    reply: "ok or failed, pushed or not, then why it failed", offered: false)

  /// The event starting the rebuild a machine's sync left pending, sent once the whole `mesh sync` is done, as the
  /// rebuild restarts the node the sync talks through.
  public static let rebuildEvent = "home.rebuild"

  /// How a machine that syncs its dotfiles describes `rebuildEvent`, which the apps do not offer.
  public static let rebuildInfo = MeshEventInfo(
    event: rebuildEvent, summary: "Rebuilds nailgun when a mesh sync pulled changes to it",
    reply: "none when no rebuild was pending, else why it failed; no reply once the daemon restarts", offered: false)

  /// Answers `rebuildEvent`: starts the rebuild a sync left pending, its log shown on the machine that asked until the
  /// daemon restarts, ending the session without a reply; replies `none` when no rebuild was pending, else why it
  /// failed.
  public static func handleRebuild(_ session: MeshSession) {
    DispatchQueue.global(qos: .utility).async {
      do {
        guard let rebuild = try HomeSync.startPendingRebuild() else {
          session.reply(["none"])
          return
        }
        session.print(
          "Rebuilding nailgun (\(rebuild.log)), then restarting it: this machine leaves the mesh meanwhile\n")
        let status = rebuild.follow { session.print($0) }
        session.reply([status == 0 ? "none" : "the rebuild failed with \(status): see \(rebuild.log)"])
      } catch {
        session.reply(["\(error)"])
      }
    }
  }

  /// Returns the events each machine handles, as its reply to `MeshRouter.eventsEvent` among `replies` tells.
  static func events(_ replies: [MeshMessage]) -> [String: Set<String>] {
    var events: [String: Set<String>] = [:]
    for reply in replies where reply.kind == .reply {
      events[reply.from, default: []].formUnion((reply.arguments ?? []).compactMap { MeshEventInfo.parse($0)?.event })
    }
    return events
  }
  /// The most rounds before giving up on the machines converging.
  public static let maxRounds = 3

  /// Syncs the dotfiles here with `options`, in the terminal, each line of its output behind `[name] `, its questions
  /// asked there, and returns its exit status and whether it pushed.
  public static func syncHere(_ options: GitSync.Options, name: String) -> (status: Int32, pushed: Bool) {
    if let reason = noDotfiles() {
      GitCLI.banner("⚠️ \(name): \(reason)")
      return (0, false)
    }
    var options = options
    options.defersRebuild = true
    guard let output = try? PrefixedOutput(prefix: "[\(name)] ") else {
      return GitCLI.syncReporting(HomeSync.sync(options: options, console: .terminal))
    }
    defer { output.finish() }
    let console = GitConsole(input: nil, output: output.descriptor, prompter: GitConsole.terminal.prompter)
    return GitCLI.syncReporting(HomeSync.sync(options: options, console: console))
  }

  /// Returns whether the machines must sync again after a round where `pushes` tells, in their order, which pushed: a
  /// push after the first machine synced brings commits the ones before it lack.
  static func needsAnotherRound(_ pushes: [Bool]) -> Bool {
    return pushes.dropFirst().contains(true)
  }

  /// Answers the event: syncs on a background queue, its output and questions sent to the machine that asked, then
  /// replies `ok` or `failed`, `pushed` or not, and why it failed.
  public static func handle(_ session: MeshSession) {
    DispatchQueue.global(qos: .utility).async {
      session.reply(run(session))
    }
  }

  /// Why this machine has nothing to sync, e.g. a machine put in the mesh by `mesh bootstrap`; nil when it has the
  /// dotfiles' repository.
  static func noDotfiles(home: String = NSHomeDirectory()) -> String? {
    let repository = (home as NSString).appendingPathComponent(".files.git")
    guard !FileManager.default.fileExists(atPath: repository) else {
      return nil
    }
    return "no ~/.files.git, no dotfiles to sync: skipped"
  }

  static func run(_ session: MeshSession) -> [String] {
    if let reason = noDotfiles() {
      return ["skipped", "", reason]
    }
    var options: GitSync.Options
    do {
      options = try GitCLI.syncOptions(session.arguments)
      options.defersRebuild = true
    } catch {
      return ["failed", "", "\(error)"]
    }
    var descriptors: [Int32] = [0, 0]
    let input = open("/dev/null", O_RDONLY)
    guard pipe(&descriptors) == 0, input >= 0 else {
      return ["failed", "", "Could not open a pipe: \(String(cString: strerror(errno)))"]
    }
    for descriptor in descriptors + [input] {
      UnixSocket.closeOnExec(descriptor)
    }
    let output = MeshOutput(reading: descriptors[0], writing: descriptors[1], session: session)
    let answer = AnswerBox()
    let prompter = JSONPrompter(
      write: { line in
        output.flush()
        answer.line = session.ask(line)
      },
      readAnswer: { answer.line })
    let console = GitConsole(input: input, output: descriptors[1], prompter: prompter)
    var reply: [String]
    do {
      let pushed = try HomeSync.sync(options: options, console: console).run()
      reply = ["ok", pushed ? "pushed" : "", ""]
    } catch {
      reply = ["failed", "", GitCLI.reason(error)]
    }
    output.finish()
    close(input)
    return reply
  }

  /// The answer of the last prompt.
  private final class AnswerBox: @unchecked Sendable {
    var line: String?
  }
}

/// What a sync for another machine prints, read from a pipe and sent there as it comes. `flush` waits until everything
/// written so far was sent, e.g. the diff before the question about pushing it.
final class MeshOutput: @unchecked Sendable {
  private static let marker = "\u{1}flush"
  private let writing: Int32
  private let flushed = DispatchSemaphore(value: 0)
  private let done = DispatchSemaphore(value: 0)

  init(reading: Int32, writing: Int32, session: MeshSession) {
    self.writing = writing
    Thread { [flushed, done] in
      var buffer = Data()
      var chunk = [UInt8](repeating: 0, count: 65_536)
      while true {
        let count = read(reading, &chunk, chunk.count)
        if count > 0 {
          buffer.append(contentsOf: chunk[0..<count])
        }
        var text = ""
        while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
          let line = String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self)
          buffer.removeSubrange(buffer.startIndex...newline)
          if line.hasSuffix(Self.marker) {
            text += String(line.dropLast(Self.marker.count))
            if !text.isEmpty {
              session.print(text)
              text = ""
            }
            flushed.signal()
          } else {
            text += line + "\n"
          }
        }
        if count <= 0 {
          text += String(decoding: buffer, as: UTF8.self)
        }
        if !text.isEmpty {
          session.print(text)
        }
        if count <= 0 {
          break
        }
      }
      close(reading)
      done.signal()
    }.start()
  }

  /// Returns once everything written so far was sent.
  func flush() {
    let line = Array((Self.marker + "\n").utf8)
    _ = line.withUnsafeBytes { write(writing, $0.baseAddress, $0.count) }
    flushed.wait()
  }

  /// Closes the pipe, and returns once the rest was sent.
  func finish() {
    close(writing)
    done.wait()
  }
}
