import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Reads passwords stored like `go-keyring` does (e.g. by `gh` and `jira`): the login keychain with
/// `/usr/bin/security` on macOS, so the items are read without a keychain prompt whatever the signature of nailgun,
/// and the Secret Service with `secret-tool` elsewhere.
public enum Keyring {
  /// Returns the password of the `account` entry of `service`, e.g. `keyring get jira password`.
  public static func get(service: String, account: String) throws -> String {
    #if os(macOS)
      let output = try Shell.run(
        "/usr/bin/security", ["find-generic-password", "-s", service, "-a", account, "-w"])
    #else
      let output = try Shell.run("secret-tool", ["lookup", "service", service, "username", account])
    #endif
    return String(decoding: output, as: UTF8.self).trimmingCharacters(in: .newlines)
  }
}

/// Synchronous HTTP requests, for the one-shot commands.
public enum HTTP {
  public struct Failure: Error, CustomStringConvertible {
    public var url: String
    public var status: Int
    public var body: String

    public var description: String { "\(url) answered \(status): \(body.prefix(500))" }
  }

  /// Sends `method` to `url` with `headers` and the JSON `body`, and returns the response body, throwing on a status
  /// that is not 2xx.
  @discardableResult
  public static func request(
    _ method: String, _ url: URL, headers: [String: String] = [:], json body: Any? = nil, timeout: TimeInterval = 30
  ) throws -> Data {
    let data = try body.map { try JSONSerialization.data(withJSONObject: $0) }
    return try send(method, url, headers: headers, body: data, timeout: timeout).data
  }

  /// Sends `method` to `url` with `headers` and the JSON `body`, and returns the response body and the response,
  /// throwing on a status that is not 2xx.
  public static func send(
    _ method: String, _ url: URL, headers: [String: String] = [:], body: Data? = nil, timeout: TimeInterval = 30
  ) throws -> (data: Data, response: HTTPURLResponse) {
    var request = URLRequest(url: url, timeoutInterval: timeout)
    request.httpMethod = method
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    for (name, value) in headers {
      request.setValue(value, forHTTPHeaderField: name)
    }
    if let body {
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = body
    }
    let semaphore = DispatchSemaphore(value: 0)
    let box = ResultBox()
    URLSession.shared.dataTask(with: request) { data, response, error in
      if let error {
        box.result = .failure(error)
      } else if let response = response as? HTTPURLResponse {
        box.result = .success((data ?? Data(), response))
      }
      semaphore.signal()
    }.resume()
    semaphore.wait()
    let (data, response) = try box.result.get()
    guard (200..<300).contains(response.statusCode) else {
      throw Failure(url: url.absoluteString, status: response.statusCode, body: String(decoding: data, as: UTF8.self))
    }
    return (data, response)
  }

  /// Returns the `Authorization` header value of a basic authentication.
  public static func basic(user: String, password: String) -> String {
    return "Basic " + Data("\(user):\(password)".utf8).base64EncodedString()
  }
}

/// A response written by URLSession's queue and read after a semaphore wait.
private final class ResultBox: @unchecked Sendable {
  var result: Result<(Data, HTTPURLResponse), Error> = .failure(URLError(.unknown))
}
