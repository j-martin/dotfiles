import Foundation
import Testing

@testable import NailgunCore

@Suite struct CertificateExpiryTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)
  private let day: TimeInterval = 24 * 60 * 60
  private let nas = CertificateExpiry.Endpoint(host: "nas.example.com", port: 5001)

  @Test func readsAHostWithItsPortOrTheHTTPSOne() {
    #expect(CertificateExpiry.Endpoint("nas.example.com:5001") == nas)
    #expect(CertificateExpiry.Endpoint("example.com") == .init(host: "example.com", port: 443))
    #expect(CertificateExpiry.Endpoint("example.com:x") == nil)
    #expect(CertificateExpiry.Endpoint(":443") == nil)
    #expect(nas.url.absoluteString == "https://nas.example.com:5001/")
    #expect(CertificateExpiry.Endpoint(host: "example.com", port: 443).name == "example.com")
  }

  @Test func checksAtMostOnceADay() {
    #expect(CertificateExpiry.isDue(last: nil, now: now))
    #expect(!CertificateExpiry.isDue(last: now.addingTimeInterval(-day / 2), now: now))
    #expect(CertificateExpiry.isDue(last: now.addingTimeInterval(-day), now: now))
  }

  @Test func warnsOnlyOfACertificateExpiringSoonOrExpired() {
    let later = CertificateExpiry.warning(
      endpoint: nas, expires: now.addingTimeInterval(60 * day), now: now, warnDays: 21)
    #expect(later == nil)
    let soon = CertificateExpiry.warning(
      endpoint: nas, expires: now.addingTimeInterval(5.5 * day), now: now, warnDays: 21)
    #expect(soon?.hasPrefix("The certificate of nas.example.com:5001 expires in 5 days, on ") == true)
    let tomorrow = CertificateExpiry.warning(
      endpoint: nas, expires: now.addingTimeInterval(day + 60), now: now, warnDays: 21)
    #expect(tomorrow?.contains("expires tomorrow") == true)
    let expired = CertificateExpiry.warning(
      endpoint: nas, expires: now.addingTimeInterval(-day), now: now, warnDays: 21)
    #expect(expired?.hasPrefix("The certificate of nas.example.com:5001 expired on ") == true)
  }
}
