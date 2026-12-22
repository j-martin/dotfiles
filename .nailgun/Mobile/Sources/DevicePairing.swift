import Foundation
import MeshCore
import Network

/// Pairs the device with a machine listening with `daemon mesh pair`: sends it the device's key, signed with the code
/// the machine shows, and gets back its user and host keys, signed with the same code. No password.
enum DevicePairing {
  /// How long a pairing may take, connecting included.
  static let timeoutSeconds: TimeInterval = 15

  /// Sends `request` to `address`, then returns the reply once it answers `request` and was signed with `code`;
  /// throws why not.
  static func exchange(_ request: MeshPairing.Request, address: String, code: String) async throws
    -> MeshPairing.Reply
  {
    let tcp = NWProtocolTCP.Options()
    tcp.connectionTimeout = Int(SSHMeshTransport.connectSeconds)
    let connection = NWConnection(
      host: NWEndpoint.Host(address), port: NWEndpoint.Port(integerLiteral: UInt16(MeshPairing.port)),
      using: NWParameters(tls: nil, tcp: tcp))
    let line = try await LineExchange(connection: connection, address: address)
      .run(sending: MeshPairing.line(request), timeout: timeoutSeconds)
    guard let reply = try? JSONDecoder().decode(MeshPairing.Reply.self, from: line) else {
      throw MeshFailure(description: "\(address) did not answer the pairing")
    }
    if let error = reply.error {
      throw MeshFailure(description: "\(address) refused the pairing: \(error)")
    }
    guard reply.answers(request, code: code) else {
      throw MeshFailure(description: "The answer of \(address) is not signed with the code: not trusting it")
    }
    return reply
  }
}

/// Sends one line over a connection and reads one back.
private final class LineExchange: @unchecked Sendable {
  private let connection: NWConnection
  private let address: String
  private let queue = DispatchQueue(label: "nailgun.pairing")
  private let lock = NSLock()
  private var continuation: CheckedContinuation<Data, Error>?
  private var received = Data()

  init(connection: NWConnection, address: String) {
    self.connection = connection
    self.address = address
  }

  func run(sending line: Data, timeout: TimeInterval) async throws -> Data {
    return try await withCheckedThrowingContinuation { continuation in
      lock.withLock { self.continuation = continuation }
      connection.stateUpdateHandler = { [self] state in
        switch state {
        case .ready:
          send(line)
        case .waiting(let error), .failed(let error):
          finish(
            .failure(
              MeshFailure(
                description: "Could not reach \(address):\(MeshPairing.port), is it pairing (`daemon mesh pair`)?"
                  + " \(error)")))
        default:
          break
        }
      }
      connection.start(queue: queue)
      queue.asyncAfter(deadline: .now() + timeout) { [self] in
        finish(.failure(MeshFailure(description: "\(address) did not answer within \(Int(timeout)) seconds")))
      }
    }
  }

  private func send(_ line: Data) {
    connection.send(
      content: line,
      completion: .contentProcessed { [self] error in
        if let error {
          finish(.failure(MeshFailure(description: "Could not send to \(address): \(error)")))
          return
        }
        receive()
      })
  }

  private func receive() {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [self] data, _, isComplete, error in
      if let data {
        received.append(data)
      }
      if let newline = received.firstIndex(of: UInt8(ascii: "\n")) {
        finish(.success(Data(received[..<newline])))
      } else if let error {
        finish(.failure(MeshFailure(description: "Could not read from \(address): \(error)")))
      } else if isComplete {
        finish(.failure(MeshFailure(description: "\(address) closed the connection without answering")))
      } else {
        receive()
      }
    }
  }

  private func finish(_ result: Result<Data, Error>) {
    let continuation = lock.withLock {
      let continuation = self.continuation
      self.continuation = nil
      return continuation
    }
    guard let continuation else {
      return
    }
    connection.cancel()
    continuation.resume(with: result)
  }
}
