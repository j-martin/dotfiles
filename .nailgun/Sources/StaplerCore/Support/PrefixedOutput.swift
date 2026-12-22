import Foundation

#if canImport(Darwin)
  import Darwin
#else
  import Glibc
#endif

/// Puts `prefix` at the start of every line of a stream read in chunks, e.g. `[mini] `: after a newline, and after a
/// carriage return redrawing a line (a progress bar), but not between the two of `\r\n`.
public struct LinePrefixer {
  private let prefix: Data
  private var atLineStart = true

  public init(_ prefix: String) {
    self.prefix = Data(prefix.utf8)
  }

  /// Returns `chunk` with the prefix at the start of each of its lines, the last one of the previous chunk ended.
  public mutating func prefixed(_ chunk: Data) -> Data {
    var result = Data()
    for byte in chunk {
      let isBreak = byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r")
      if atLineStart && !isBreak {
        result.append(prefix)
      }
      result.append(byte)
      if isBreak {
        atLineStart = true
      } else {
        atLineStart = false
      }
    }
    return result
  }
}

/// A descriptor whose lines are written to stdout behind a prefix, e.g. for the output of a sync among others'. When
/// stdout is a terminal, on macOS, the descriptor is a pseudo-terminal of its size, so the programs writing to it keep
/// their colors and progress; else a pipe.
public final class PrefixedOutput: @unchecked Sendable {
  /// The descriptor to write to.
  public let descriptor: Int32
  private let reader: Int32
  private let done = DispatchSemaphore(value: 0)

  /// Opens the descriptor, its lines written behind `prefix`.
  public init(prefix: String) throws {
    var main: Int32 = -1
    var secondary: Int32 = -1
    #if canImport(Darwin)
      let terminal = isatty(STDOUT_FILENO) == 1
    #else
      // Glibc does not export `openpty`.
      let terminal = false
    #endif
    if terminal {
      #if canImport(Darwin)
        var size = winsize()
        _ = ioctl(STDOUT_FILENO, UInt(TIOCGWINSZ), &size)
        guard openpty(&main, &secondary, nil, nil, &size) == 0 else {
          throw Shell.Failure(command: "openpty", status: errno, output: String(cString: strerror(errno)))
        }
      #endif
    } else {
      var descriptors: [Int32] = [0, 0]
      guard pipe(&descriptors) == 0 else {
        throw Shell.Failure(command: "pipe", status: errno, output: String(cString: strerror(errno)))
      }
      (main, secondary) = (descriptors[0], descriptors[1])
    }
    // Kept from the programs it starts, which get it as their stdout only.
    _ = fcntl(main, F_SETFD, FD_CLOEXEC)
    _ = fcntl(secondary, F_SETFD, FD_CLOEXEC)
    descriptor = secondary
    reader = main
    let done = done
    let source = main
    Thread.detachNewThread {
      var prefixer = LinePrefixer(prefix)
      var chunk = [UInt8](repeating: 0, count: 65_536)
      while true {
        let count = read(source, &chunk, chunk.count)
        guard count > 0 else {
          break
        }
        FileHandle.standardOutput.write(prefixer.prefixed(Data(chunk[0..<count])))
      }
      done.signal()
    }
  }

  /// Closes the descriptor, then waits for what was written to it to be shown, a second at most, e.g. when a program
  /// left running in the background still holds it.
  public func finish() {
    close(descriptor)
    _ = done.wait(timeout: .now() + 1)
    close(reader)
  }
}
