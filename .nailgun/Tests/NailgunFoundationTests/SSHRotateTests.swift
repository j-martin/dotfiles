import Testing

@testable import NailgunFoundation

@Suite struct SSHRotateTests {
  @Test func findsTheHostsUsingAKey() {
    let config = """
      Host github.com
        IdentityFile ~/.ssh/github
      Host work box
        IdentityFile ~/.ssh/id_ed25519
      Host *
        IdentityFile ~/.ssh/other
      """
    #expect(SSHRotate.targets(of: "github", configs: [config]) == [.github])
    #expect(SSHRotate.targets(of: "id_ed25519", configs: [config]) == [.host("work"), .host("box")])
    #expect(SSHRotate.targets(of: "host-pi", configs: [config]) == [.host("pi.mesh")])
    #expect(SSHRotate.targets(of: "other", configs: [config]).isEmpty)
  }

  @Test func addsTheKeychainOnce() {
    let once = SSHRotate.withKeychain("Host a\n")
    #expect(once.contains("UseKeychain yes"))
    #expect(SSHRotate.withKeychain(once) == once)
  }

  @Test func findsTheMachinesOfTheMesh() {
    let config = "Host a.mesh\n  HostName 127.0.0.1\nHost box.mesh *.mesh\nHost github.com\n"
    #expect(SSHRotate.meshHosts(configs: [config, "Host a.mesh\n"]) == ["a.mesh", "box.mesh"])
  }

  @Test func replacesTheOldKeyInAuthorizedKeys() {
    let keys = "ssh-ed25519 OTHER x\nssh-ed25519 OLD me@mac\n"
    #expect(
      SSHRotate.replacing("ssh-ed25519 OLD me@old\n", with: "ssh-ed25519 NEW me@mac\n", in: keys)
        == "ssh-ed25519 OTHER x\nssh-ed25519 NEW me@mac\n")
    #expect(SSHRotate.replacing("ssh-ed25519 GONE", with: "ssh-ed25519 NEW", in: keys) == nil)
  }

  @Test func comparesKeysWithoutComment() {
    #expect(SSHRotate.identity("ssh-ed25519 AAAA me@mac\n") == "ssh-ed25519 AAAA")
  }
}
