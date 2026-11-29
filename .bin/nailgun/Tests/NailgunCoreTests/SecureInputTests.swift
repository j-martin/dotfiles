import Testing

@testable import NailgunCore

@Suite struct SecureInputTests {
  @Test func readsTheProcessHoldingSecureInput() {
    #expect(SecureInput.pid(session: [SecureInput.pidKey: 412, "kCGSSessionUserNameKey": "jm"]) == 412)
  }

  @Test func isOffWithoutAProcess() {
    #expect(SecureInput.pid(session: ["kCGSSessionUserNameKey": "jm"]) == nil)
    #expect(SecureInput.pid(session: [SecureInput.pidKey: 0]) == nil)
  }
}
