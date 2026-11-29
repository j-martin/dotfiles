import Foundation

/// A request and its answer over a Unix domain socket, e.g. Herdr's or the Emacs server's. Blocks: only call it off
/// the main thread.
enum UnixSocket {
  struct Failure: Error, CustomStringConvertible {
    var description: String
  }

  /// Connects to the socket at `path`, writes `payload`, and returns what it answers until `isComplete` says the
  /// answer is whole or the socket is closed, waiting `timeout` seconds at most for each read or write.
  static func exchange(
    path: String, payload: Data, timeout: Int = 5, isComplete: (Data) -> Bool = { _ in false }
  ) throws -> Data {
    let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    guard socket >= 0 else {
      throw Failure(description: "Could not create a socket: \(String(cString: strerror(errno)))")
    }
    defer { close(socket) }
    var one: Int32 = 1
    setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
    var wait = timeval(tv_sec: timeout, tv_usec: 0)
    setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(socket, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
    try connect(socket, path: path)
    try payload.withUnsafeBytes { buffer in
      var sent = 0
      while sent < buffer.count {
        let written = write(socket, buffer.baseAddress! + sent, buffer.count - sent)
        guard written > 0 else {
          throw Failure(description: "Could not write to \(path): \(String(cString: strerror(errno)))")
        }
        sent += written
      }
    }
    var response = Data()
    var chunk = [UInt8](repeating: 0, count: 65_536)
    while !isComplete(response) {
      let count = read(socket, &chunk, chunk.count)
      guard count > 0 else {
        if count < 0 {
          throw Failure(description: "Could not read from \(path): \(String(cString: strerror(errno)))")
        }
        break
      }
      response.append(contentsOf: chunk[0..<count])
    }
    return response
  }

  private static func connect(_ socket: Int32, path: String) throws {
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
      throw Failure(description: "The socket path is too long: \(path)")
    }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    let result = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.connect(socket, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    guard result == 0 else {
      throw Failure(description: "Cannot connect to \(path): \(String(cString: strerror(errno)))")
    }
  }
}
