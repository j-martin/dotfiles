import Foundation
import Testing

@testable import StaplerCore

@Suite struct SSHTests {
  @Test func namesTheHostKeyAfterTheHost() {
    #expect(SSHHostKey(host: "mini").path.hasSuffix("/.ssh/host-mini"))
    #expect(SSHHostKey(host: "jm@mini.local").path.hasSuffix("/.ssh/host-jm_mini.local"))
  }

  @Test func authorizesOnlyTheKeysMissing() throws {
    let directory = try TemporaryDirectory()
    let path = directory.path + "/ssh/authorized_keys"
    #expect(try SSHReverse.authorize(["ssh-ed25519 A a", "ssh-ed25519 B b"], in: path) == 2)
    #expect(try SSHReverse.authorize(["ssh-ed25519 B b", "ssh-ed25519 C c"], in: path) == 1)
    #expect(try String(contentsOfFile: path, encoding: .utf8) == "ssh-ed25519 A a\nssh-ed25519 B b\nssh-ed25519 C c\n")
    let permissions = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
    #expect(permissions == 0o600)
  }
}
