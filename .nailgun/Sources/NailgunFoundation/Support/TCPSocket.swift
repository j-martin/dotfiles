import Foundation

#if canImport(Glibc)
  import Glibc
#elseif canImport(Darwin)
  import Darwin
#endif

/// TCP sockets for the pairing: a listener on every address, IPv4 and IPv6, and a connection to a host, both
/// exchanging lines with timeouts.
public enum TCPSocket {
  struct Failure: Error, CustomStringConvertible {
    var description: String
  }

  #if canImport(Glibc)
    private static let stream = Int32(SOCK_STREAM.rawValue)
  #else
    private static let stream = SOCK_STREAM
  #endif

  /// Returns a socket listening on `port` on every address of this machine, IPv4 and IPv6.
  public static func listening(port: Int) throws -> Int32 {
    let socket = systemSocket(AF_INET6, stream, 0)
    guard socket >= 0 else {
      throw Failure(description: "Could not create a socket: \(String(cString: strerror(errno)))")
    }
    UnixSocket.closeOnExec(socket)
    var zero: Int32 = 0
    var one: Int32 = 1
    setsockopt(socket, Int32(IPPROTO_IPV6), IPV6_V6ONLY, &zero, socklen_t(MemoryLayout<Int32>.size))
    setsockopt(socket, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
    var address = sockaddr_in6()
    #if canImport(Darwin)
      address.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
    #endif
    address.sin6_family = sa_family_t(AF_INET6)
    address.sin6_port = in_port_t(UInt16(port).bigEndian)
    address.sin6_addr = in6addr_any
    let bound = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        systemBind(socket, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
      }
    }
    guard bound == 0, listen(socket, 4) == 0 else {
      let message = String(cString: strerror(errno))
      close(socket)
      throw Failure(description: "Could not listen on port \(port): \(message)")
    }
    return socket
  }

  /// Returns the next connection to the listening `socket` before `deadline`, nil once it passed.
  public static func accept(_ socket: Int32, until deadline: Date) -> Int32? {
    while true {
      let left = deadline.timeIntervalSinceNow
      guard left > 0 else {
        return nil
      }
      var poller = pollfd(fd: socket, events: Int16(POLLIN), revents: 0)
      let ready = poll(&poller, 1, Int32(min(left, 1) * 1000))
      if ready <= 0 {
        continue
      }
      if let connection = UnixSocket.accept(socket) {
        setTimeout(connection, seconds: 10)
        return connection
      }
    }
  }

  /// Returns a socket connected to `host` on `port`, its reads and writes waiting `timeout` seconds at most.
  public static func connected(host: String, port: Int, timeout: Int = 10) throws -> Int32 {
    var hints = addrinfo()
    hints.ai_socktype = stream
    var list: UnsafeMutablePointer<addrinfo>?
    let found = getaddrinfo(host, String(port), &hints, &list)
    guard found == 0, let first = list else {
      throw Failure(description: "Cannot find \(host): \(String(cString: gai_strerror(found)))")
    }
    defer { freeaddrinfo(list) }
    var failure = "no address"
    var entry: UnsafeMutablePointer<addrinfo>? = first
    while let info = entry {
      entry = info.pointee.ai_next
      let socket = systemSocket(info.pointee.ai_family, info.pointee.ai_socktype, info.pointee.ai_protocol)
      guard socket >= 0 else {
        continue
      }
      UnixSocket.closeOnExec(socket)
      setTimeout(socket, seconds: timeout)
      if systemConnect(socket, info.pointee.ai_addr, info.pointee.ai_addrlen) == 0 {
        #if canImport(Darwin)
          var one: Int32 = 1
          setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        #endif
        return socket
      }
      failure = String(cString: strerror(errno))
      close(socket)
    }
    throw Failure(description: "Cannot connect to \(host) on port \(port): \(failure)")
  }

  /// Returns the first line `socket` sends, without its newline, nil when it closes or waits too long first, or sends
  /// more than `limit` bytes without one.
  public static func readLine(_ socket: Int32, limit: Int = 65_536) -> Data? {
    var buffer = Data()
    var chunk = [UInt8](repeating: 0, count: 4096)
    while buffer.count <= limit {
      if let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
        return buffer[buffer.startIndex..<newline]
      }
      let count = read(socket, &chunk, chunk.count)
      guard count > 0 else {
        return nil
      }
      buffer.append(contentsOf: chunk[0..<count])
    }
    return nil
  }

  private static func setTimeout(_ socket: Int32, seconds: Int) {
    var wait = timeval(tv_sec: seconds, tv_usec: 0)
    setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(socket, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
  }

  private static func systemSocket(_ domain: Int32, _ type: Int32, _ proto: Int32) -> Int32 {
    #if canImport(Glibc)
      return Glibc.socket(domain, type, proto)
    #else
      return Darwin.socket(domain, type, proto)
    #endif
  }

  private static func systemBind(_ socket: Int32, _ address: UnsafePointer<sockaddr>, _ length: socklen_t) -> Int32 {
    #if canImport(Glibc)
      return Glibc.bind(socket, address, length)
    #else
      return Darwin.bind(socket, address, length)
    #endif
  }

  private static func systemConnect(_ socket: Int32, _ address: UnsafePointer<sockaddr>?, _ length: socklen_t) -> Int32
  {
    #if canImport(Glibc)
      return Glibc.connect(socket, address, length)
    #else
      return Darwin.connect(socket, address, length)
    #endif
  }
}
