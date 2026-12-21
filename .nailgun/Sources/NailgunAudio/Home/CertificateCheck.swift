import Foundation
import NailgunCore
import NailgunKit
import Security

/// Reads when the TLS certificate a host presents expires. It blocks: call it on a background queue.
enum CertificateCheck {
  struct Failure: Error, CustomStringConvertible {
    var description: String
  }

  /// Returns the expiry of the leaf certificate of `endpoint`, read from its TLS handshake, before any trust
  /// decision, so an expired or untrusted certificate is still read.
  static func expiry(of endpoint: CertificateExpiry.Endpoint, timeout: TimeInterval = 10) throws -> Date {
    let reader = TrustReader()
    let session = URLSession(configuration: .ephemeral, delegate: reader, delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    var request = URLRequest(url: endpoint.url, timeoutInterval: timeout)
    request.httpMethod = "HEAD"
    let done = DispatchSemaphore(value: 0)
    var failure: Error?
    session.dataTask(with: request) { _, _, error in
      failure = error
      done.signal()
    }.resume()
    done.wait()
    guard let trust = reader.trust else {
      throw Failure(description: "\(endpoint.name) presented no certificate: \(failure.map { "\($0)" } ?? "no error")")
    }
    guard let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else {
      throw Failure(description: "\(endpoint.name) presented an empty certificate chain")
    }
    return try notAfter(of: leaf, name: endpoint.name)
  }

  private static func notAfter(of certificate: SecCertificate, name: String) throws -> Date {
    let field = kSecOIDX509V1ValidityNotAfter
    let values = SecCertificateCopyValues(certificate, [field] as CFArray, nil) as? [CFString: [CFString: Any]]
    guard let seconds = (values?[field]?[kSecPropertyKeyValue] as? NSNumber)?.doubleValue else {
      throw Failure(description: "Could not read the expiry of the certificate of \(name)")
    }
    return Date(timeIntervalSinceReferenceDate: seconds)
  }

  /// Keeps the server trust of the handshake, then cancels it: no request is sent.
  private final class TrustReader: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private(set) var trust: SecTrust?

    func urlSession(
      _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
      completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
      guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
        let trust = challenge.protectionSpace.serverTrust
      else {
        completionHandler(.performDefaultHandling, nil)
        return
      }
      self.trust = trust
      completionHandler(.cancelAuthenticationChallenge, nil)
    }
  }
}
