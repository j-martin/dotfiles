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

  @Test func tellsOncePerHolder() {
    var watch = SecureInput.Watch()
    #expect(watch.update(holder: nil) == nil)
    #expect(watch.update(holder: "1Password") == SecureInput.message(app: "1Password"))
    #expect(watch.update(holder: "1Password") == nil)
    #expect(watch.update(holder: "Terminal") == SecureInput.message(app: "Terminal"))
    #expect(watch.update(holder: nil) == nil)
    #expect(watch.update(holder: "Terminal") == SecureInput.message(app: "Terminal"))
  }

  @Test func showsALockWhileHeld() {
    var status = DaemonStatus(snippetCount: 3)
    status.secureInputHolder = "1Password"
    #expect(status.symbolName == "lock")
    #expect(status.summary() == "3 snippets · Secure Input held by 1Password")
    status.errors = ["bad"]
    #expect(status.symbolName == "exclamationmark.triangle")
  }
}
