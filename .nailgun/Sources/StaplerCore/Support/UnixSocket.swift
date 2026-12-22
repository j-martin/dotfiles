import Foundation

#if canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

/// A request and its answer over a Unix domain socket, e.g. Herdr's or the Emacs server's. Blocks: only call it off
/// the main thread.
public enum UnixSocket {
  public struct Failure: Error, CustomStringConvertible {
    public var description: String

    public init(description: String) {
      self.description = description
    }
  }

  /// Connects to the socket at `path`, writes `payload`, and returns what it answers until `isComplete` says the
  /// answer is whole or the socket is closed, waiting `timeout` seconds at most for each read or write.
  public static func exchange(
    path: String, payload: Data, timeout: Int = 5, partial: Bool = false,
    isComplete: (Data) -> Bool = { _ in false }
  ) throws -> Data {
    let socket = try open(path: path, timeout: timeout)
    defer { close(socket) }
    try write(payload, to: socket, path: path)
    var response = Data()
    var chunk = [UInt8](repeating: 0, count: 65_536)
    while !isComplete(response) {
      let count = read(socket, &chunk, chunk.count)
      guard count > 0 else {
        if count < 0, !(partial && (errno == EAGAIN || errno == EWOULDBLOCK)) {
          throw Failure(description: "Could not read from \(path): \(String(cString: strerror(errno)))")
        }
        break
      }
      response.append(contentsOf: chunk[0..<count])
    }
    return response
  }

  /// Connects to the socket at `path`, writes `payload`, then calls `line` with each line it answers, without its
  /// newline, until the socket is closed, e.g. a subscription to events. Waits as long as it takes between lines.
  public static func stream(path: String, payload: Data, line: (Data) -> Void) throws {
    let socket = try open(path: path, timeout: 0)
    defer { close(socket) }
    try write(payload, to: socket, path: path)
    var buffer = Data()
    var chunk = [UInt8](repeating: 0, count: 65_536)
    while true {
      let count = read(socket, &chunk, chunk.count)
      guard count > 0 else {
        if count < 0 {
          throw Failure(description: "Could not read from \(path): \(String(cString: strerror(errno)))")
        }
        return
      }
      buffer.append(contentsOf: chunk[0..<count])
      while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
        line(buffer[buffer.startIndex..<newline])
        buffer.removeSubrange(buffer.startIndex...newline)
      }
    }
  }

  /// Returns a socket connected to `path`, each read or write waiting `timeout` seconds at most, forever for 0.
  private static func open(path: String, timeout: Int) throws -> Int32 {
    #if canImport(Glibc)
      let socket = Glibc.socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
    #else
      let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    #endif
    guard socket >= 0 else {
      throw Failure(description: "Could not create a socket: \(String(cString: strerror(errno)))")
    }
    closeOnExec(socket)
    #if canImport(Darwin)
      var one: Int32 = 1
      setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
    #endif
    var wait = timeval(tv_sec: timeout, tv_usec: 0)
    setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(socket, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
    do {
      try connect(socket, path: path)
    } catch {
      close(socket)
      throw error
    }
    return socket
  }

  private static func write(_ payload: Data, to socket: Int32, path: String) throws {
    #if canImport(Glibc)
      let flags = Int32(MSG_NOSIGNAL)
    #else
      let flags: Int32 = 0
    #endif
    try payload.withUnsafeBytes { buffer in
      var sent = 0
      while sent < buffer.count {
        #if canImport(Glibc)
          let written = Glibc.send(socket, buffer.baseAddress! + sent, buffer.count - sent, flags)
        #else
          let written = Darwin.send(socket, buffer.baseAddress! + sent, buffer.count - sent, flags)
        #endif
        guard written > 0 else {
          throw Failure(description: "Could not write to \(path): \(String(cString: strerror(errno)))")
        }
        sent += written
      }
    }
  }

  /// Returns a socket connected to `path`, its reads and writes waiting as long as it takes, e.g. to pipe a stream
  /// both ways; the caller closes it.
  public static func connected(path: String) throws -> Int32 {
    return try open(path: path, timeout: 0)
  }

  /// Returns a socket listening at `path`, private to the user, replacing what a server gone left there; fails when
  /// a server still answers there.
  public static func listening(path: String) throws -> Int32 {
    if let other = try? open(path: path, timeout: 1) {
      close(other)
      throw Failure(description: "Another server listens at \(path)")
    }
    unlink(path)
    #if canImport(Glibc)
      let socket = Glibc.socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
    #else
      let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    #endif
    guard socket >= 0 else {
      throw Failure(description: "Could not create a socket: \(String(cString: strerror(errno)))")
    }
    closeOnExec(socket)
    let result = try withAddress(path) { address, length in
      #if canImport(Glibc)
        Glibc.bind(socket, address, length)
      #else
        Darwin.bind(socket, address, length)
      #endif
    }
    guard result == 0, chmod(path, 0o600) == 0, listen(socket, 16) == 0 else {
      let message = String(cString: strerror(errno))
      close(socket)
      throw Failure(description: "Could not listen at \(path): \(message)")
    }
    return socket
  }

  /// Keeps `descriptor` from the programs started after it, e.g. a sync's `mise install` holding the mesh's socket
  /// after the daemon that listened there is gone, so the next one cannot listen.
  public static func closeOnExec(_ descriptor: Int32) {
    _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
  }

  /// Returns the next connection to the listening `socket`, nil once it is closed.
  public static func accept(_ socket: Int32) -> Int32? {
    while true {
      #if canImport(Glibc)
        let connection = Glibc.accept(socket, nil, nil)
      #else
        let connection = Darwin.accept(socket, nil, nil)
      #endif
      if connection >= 0 {
        closeOnExec(connection)
        #if canImport(Darwin)
          var one: Int32 = 1
          setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        #endif
        return connection
      }
      if errno != EINTR {
        return nil
      }
    }
  }

  /// Writes all of `data` to `socket`, a connected one, `name` saying which in the error.
  public static func send(_ data: Data, to socket: Int32, name: String) throws {
    try write(data, to: socket, path: name)
  }

  private static func connect(_ socket: Int32, path: String) throws {
    let result = try withAddress(path) { address, length in
      #if canImport(Glibc)
        Glibc.connect(socket, address, length)
      #else
        Darwin.connect(socket, address, length)
      #endif
    }
    guard result == 0 else {
      throw Failure(description: "Cannot connect to \(path): \(String(cString: strerror(errno)))")
    }
  }

  /// Returns what `body` returns from the address of `path` and its length.
  private static func withAddress(
    _ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32
  ) throws -> Int32 {
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
      throw Failure(description: "The socket path is too long: \(path)")
    }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
    #if canImport(Darwin)
      address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    #endif
    return withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
  }
}
