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

  @Test func readsThePortOfTheReverseTunnel() throws {
    let byFlag = try SSHReverse.parse(["box", "--port", "2223", "-J", "jump"])
    #expect(byFlag.host == "box" && byFlag.port == 2223 && byFlag.options == ["-J", "jump"])
    #expect(try SSHReverse.parse(["box", "-J", "jump", "--port=2224"]).port == 2224)
    #expect(try SSHReverse.parse(["box", "2225"]).port == 2225)
    let byDefault = try SSHReverse.parse(["box", "-p", "22"])
    #expect(byDefault.port == SSHReverse.defaultPort && byDefault.options == ["-p", "22"])
    #expect(throws: SSHReverse.Failure.self) { try SSHReverse.parse(["box", "--port", "x"]) }
    #expect(throws: SSHReverse.Failure.self) { try SSHReverse.parse(["box", "--port"]) }
    #expect(throws: SSHReverse.Failure.self) { try SSHReverse.parse([]) }
  }

  @Test func takesThePortOfTheMeshHost() throws {
    let hosts = [MeshSettings.Host(name: "box", destination: "box.example", reversePort: 2230)]
    #expect(try SSHReverse.parse(["box"], meshHosts: hosts).port == 2230)
    #expect(try SSHReverse.parse(["box.example"], meshHosts: hosts).port == 2230)
    #expect(try SSHReverse.parse(["box", "--port", "2231"], meshHosts: hosts).port == 2231)
    #expect(try SSHReverse.parse(["other"], meshHosts: hosts).port == SSHReverse.defaultPort)
    #expect(try SSHReverse.parse(["box"], meshHosts: [MeshSettings.Host(name: "box")]).port == SSHReverse.defaultPort)
  }

  @Test func readsTheTunnelOfTheMaster() {
    #expect(SSHReverse.masterPID("Master running (pid=4242)\r\n") == "4242")
    #expect(SSHReverse.masterPID("Control socket connect: No such file") == nil)
    let command = "ssh -f -N -M -S /h/.ssh/sshr-box.sock -o ExitOnForwardFailure=yes -R 2223:127.0.0.1:22 box"
    #expect(SSHReverse.remotePort(command) == 2223)
    #expect(SSHReverse.remotePort("ssh box") == nil)
  }

  @Test func describesTheTunnels() {
    #expect(SSHTunnel(host: "box", port: 2223).line == "sshr to box: open on port 2223 there")
    #expect(SSHTunnel(host: "box", port: nil).line == "sshr to box: open on an unknown port there")
    #expect(SSHTunnel(host: nil, port: 2222).line == "sshr back here: open on port 2222, `sshr` goes back")
  }

  @Test func aMeshLinkAlreadyCarriesTheTunnel() throws {
    let hosts = [MeshSettings.Host(name: "box", destination: "box.example", reversePort: 2223)]
    var status = MeshStatus(name: "mac", links: ["box"], machines: [:], down: [:])
    status.tunnels = [SSHTunnel(host: "box", port: 2223, mesh: true)]
    #expect(try SSHReverse.parse(["box.example"], meshHosts: hosts).carried(by: status, meshHosts: hosts) != nil)
    #expect(
      try SSHReverse.parse(["box", "--port", "2224"], meshHosts: hosts).carried(by: status, meshHosts: hosts) == nil)
    status.tunnels = [SSHTunnel(host: "box", port: 2223, mesh: true, failure: "taken")]
    #expect(try SSHReverse.parse(["box"], meshHosts: hosts).carried(by: status, meshHosts: hosts) == nil)
  }

  @Test func allowsPasswordLoginsForTheMinutesGivenThenGoesBackToKeysOnly() {
    #expect(SSHPasswordAuth.minutes([]) == 10)
    #expect(SSHPasswordAuth.minutes(["5"]) == 5)
    #expect(SSHPasswordAuth.minutes(["0"]) == nil)
    #expect(SSHPasswordAuth.minutes(["x"]) == nil)
    #expect(SSHPasswordAuth.minutes(["5", "6"]) == nil)
    #expect(SSHPasswordAuth.override.contains("PasswordAuthentication yes\n"))
    #expect(
      SSHPasswordAuth.keysOnlyCommands(home: "/Users/me") == [
        ["rm", "-f", "/var/run/sshd-allow-password-temporarily.conf"],
        ["install", "-m", "0644", "/Users/me/.config/ssh/sshd_config", "/etc/ssh/sshd_config.d/000-keys-only.conf"],
        ["sshd", "-t"],
      ])
  }
}
