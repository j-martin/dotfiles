import Foundation

#if canImport(Darwin)
  import Darwin
#else
  import Glibc
#endif

/// A program started in this process's process group, unlike `Process` which starts it in its own: so it stays in
/// the terminal's foreground and may read it (a pager, an editor) instead of being stopped.
public struct AttachedProcess {
  public let pid: pid_t

  /// Starts the program at `path` with `arguments` in `directory` with `environment`, its stdin read from `input` and
  /// its stdout and stderr written to `output` when given, else this process's. Throws when it cannot start.
  public init(
    path: String, arguments: [String], in directory: String, environment: [String: String], input: Int32? = nil,
    output: Int32? = nil
  ) throws {
    #if canImport(Darwin)
      var actions: posix_spawn_file_actions_t?
    #else
      var actions = posix_spawn_file_actions_t()
    #endif
    posix_spawn_file_actions_init(&actions)
    defer { posix_spawn_file_actions_destroy(&actions) }
    #if canImport(Darwin)
      posix_spawn_file_actions_addchdir_np(&actions, directory)
    #else
      Self.addChdir(&actions, directory)
    #endif
    if let input {
      posix_spawn_file_actions_adddup2(&actions, input, STDIN_FILENO)
    }
    if let output {
      posix_spawn_file_actions_adddup2(&actions, output, STDOUT_FILENO)
      posix_spawn_file_actions_adddup2(&actions, output, STDERR_FILENO)
    }
    let argv = ([path] + arguments).map { strdup($0) } + [nil]
    let envp = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
    defer {
      for pointer in argv + envp {
        free(pointer)
      }
    }
    var pid: pid_t = 0
    let status = posix_spawn(&pid, path, &actions, nil, argv, envp)
    guard status == 0 else {
      throw Shell.Failure(
        command: ([path] + arguments).joined(separator: " "), status: status, output: String(cString: strerror(status)))
    }
    self.pid = pid
  }

  /// Waits for it to exit and returns its exit status, 128 plus the signal when a signal ended it.
  @discardableResult
  public func wait() -> Int32 {
    var status: Int32 = 0
    while waitpid(pid, &status, 0) == -1 && errno == EINTR {}
    let signal = status & 0x7f
    return signal == 0 ? (status >> 8) & 0xff : 128 + signal
  }

  /// Returns whether it still runs.
  public var isRunning: Bool {
    var status: Int32 = 0
    return waitpid(pid, &status, WNOHANG) == 0
  }

  /// Returns the read and write ends of a new pipe, both closed on exec (a dup to stdin or stdout stays open); nil when
  /// it cannot be made.
  public static func makePipe() -> (read: Int32, write: Int32)? {
    var ends: [Int32] = [0, 0]
    guard pipe(&ends) == 0 else {
      return nil
    }
    for end in ends {
      _ = fcntl(end, F_SETFD, FD_CLOEXEC)
    }
    return (ends[0], ends[1])
  }

  /// Closes the file descriptor `descriptor`.
  public static func close(_ descriptor: Int32) {
    #if canImport(Darwin)
      _ = Darwin.close(descriptor)
    #else
      _ = Glibc.close(descriptor)
    #endif
  }

  #if !canImport(Darwin)
    private typealias AddChdir =
      @convention(c) (
        UnsafeMutablePointer<posix_spawn_file_actions_t>, UnsafePointer<CChar>
      ) -> Int32

    /// `posix_spawn_file_actions_addchdir_np`, looked up at run time: glibc has it since 2.29, but older headers (e.g.
    /// Ubuntu 22.04's, which the Linux builds use) declare it only with `_GNU_SOURCE`, which Swift does not set.
    private static func addChdir(_ actions: inout posix_spawn_file_actions_t, _ directory: String) {
      guard let symbol = dlsym(dlopen(nil, RTLD_NOW), "posix_spawn_file_actions_addchdir_np") else {
        return
      }
      _ = unsafeBitCast(symbol, to: AddChdir.self)(&actions, directory)
    }
  #endif
}
