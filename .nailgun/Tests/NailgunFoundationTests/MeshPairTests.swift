import Foundation
import Testing

@testable import MeshCore
@testable import NailgunFoundation

@Suite struct MeshPairTests {
  private func directory(_ name: String) throws -> String {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID())-\(name)").path
    try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    return path
  }

  private func side(_ name: String, userKey: String?, hostKey: String?) throws -> MeshPair {
    let ssh = try directory("ssh")
    let system = try directory("etc")
    if let userKey {
      try (userKey + "\n").write(toFile: ssh + "/id_ed25519.pub", atomically: true, encoding: .utf8)
    }
    if let hostKey {
      try (hostKey + " root@host\n").write(
        toFile: system + "/ssh_host_ed25519_key.pub", atomically: true, encoding: .utf8)
    }
    return MeshPair(
      name: name, sshDirectory: ssh, systemDirectory: system,
      knownHosts: SSHKnownHosts(path: ssh + "/known_hosts"))
  }

  @Test func joinCommandNamesThisMachineAndTheCode() {
    #expect(
      MeshPair.joinCommand(program: "nailgun mesh", code: "K7QM-2XHD-9PWA", host: "mac.local")
        == "nailgun mesh pair mac.local K7QM-2XHD-9PWA")
  }

  @Test func findsTheOtherHostsOfThePairedMachine() {
    let hosts = [
      MeshSettings.Host(name: "box.local", destination: "box.local"),
      MeshSettings.Host(name: "box", destination: "box.home.example"),
      MeshSettings.Host(name: "studio", destination: "box-tunnel"),
      MeshSettings.Host(name: "pi", destination: "pi"),
    ]
    #expect(
      MeshPair.sameMachine("box", in: hosts, destination: "box.home.example").map(\.destination) == [
        "box.local", "box.home.example",
      ])
    #expect(MeshPair.sameMachine("pi", in: hosts, destination: "pi.lan").map(\.destination) == ["pi"])
    #expect(MeshPair.sameMachine("remote", in: hosts, destination: "remote").isEmpty)
    let tailnet = [MeshSettings.Host(name: "studio", destination: "studio.local", alternatives: ["studio.tail"])]
    #expect(MeshPair.sameMachine("mini", in: tailnet, destination: "studio.tail").map(\.name) == ["studio"])
  }

  @Test func copiesThePairedKeyOverTheOtherOne() throws {
    let ssh = try directory("ssh")
    try "new private\n".write(toFile: ssh + "/host-a", atomically: true, encoding: .utf8)
    try "new public\n".write(toFile: ssh + "/host-a.pub", atomically: true, encoding: .utf8)
    try "old private\n".write(toFile: ssh + "/host-b", atomically: true, encoding: .utf8)
    try MeshPair.copyKey(from: ssh + "/host-a", to: ssh + "/host-b")
    #expect(try String(contentsOfFile: ssh + "/host-b", encoding: .utf8) == "new private\n")
    #expect(try String(contentsOfFile: ssh + "/host-b.pub", encoding: .utf8) == "new public\n")
    let mode = try FileManager.default.attributesOfItem(atPath: ssh + "/host-b")[.posixPermissions] as? Int
    #expect(mode == 0o600)
  }

  @Test func pairsTwoMachinesWithTheCodeOnly() throws {
    let hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHost000000000000000000000000000000000000000"
    let boxKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBox0000000000000000000000000000000000000000 jm@box"
    let macKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMac0000000000000000000000000000000000000000 jm@mac"
    let listening = try side("box", userKey: boxKey, hostKey: hostKey)
    let joining = try side("mac", userKey: nil, hostKey: nil)
    let code = MeshPairing.newCode()
    let port = Int.random(in: 30_000...40_000)
    let paired = PairedBox()
    let done = DispatchSemaphore(value: 0)
    Thread {
      paired.request = try? listening.listen(code: code, port: port, seconds: 10) { _ in }
      done.signal()
    }.start()
    Thread.sleep(forTimeInterval: 0.3)
    let endpoint = MeshPair.Endpoint(hostName: "127.0.0.1", port: 22)
    #expect(throws: (any Error).self) {
      _ = try joining.exchange(
        endpoint: endpoint, code: MeshPairing.newCode(), publicKey: macKey, destination: "box", port: port)
    }
    let reply = try joining.exchange(endpoint: endpoint, code: code, publicKey: macKey, destination: "box", port: port)
    done.wait()
    #expect(paired.request?.name == "mac")
    #expect(reply.name == "box")
    #expect(try String(contentsOfFile: listening.authorizedKeys, encoding: .utf8) == macKey + "\n")
    #expect(try String(contentsOfFile: joining.authorizedKeys, encoding: .utf8) == boxKey + "\n")
    let known = try String(contentsOfFile: joining.knownHosts.path, encoding: .utf8)
    #expect(known == "127.0.0.1 \(hostKey)\n")
  }

  @Test func readsWhereSshReachesADestination() {
    let endpoint = MeshPair.Endpoint.parse("user jm\nhostname box.local\nport 2200\nhostkeyalias none\n")
    #expect(endpoint == MeshPair.Endpoint(hostName: "box.local", port: 2200, hostKeyAlias: nil))
    #expect(endpoint?.pattern == "[box.local]:2200")
    #expect(MeshPair.Endpoint.parse("hostname box\nport 22\nhostkeyalias boxkey\n")?.pattern == "boxkey")
  }

  @Test func authorizesAKeyOnce() throws {
    let pairing = try side("box", userKey: nil, hostKey: nil)
    let key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKey0000000000000000000000000000000000000000 a@b"
    #expect(try pairing.authorize(key))
    #expect(try !pairing.authorize(key.replacingOccurrences(of: "a@b", with: "c@d")))
    #expect(throws: (any Error).self) { try pairing.authorize("rm -rf ~") }
  }

  final class PairedBox: @unchecked Sendable {
    var request: MeshPairing.Request?
  }

  @Test func acceptsADeviceKeyFromTheTunnelsOnlyOnce() throws {
    let pair = try side("mac", userKey: nil, hostKey: nil)
    let key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDev nailgun@iphone"
    let line = try #require(MeshAuthorize.line(key, device: "jm's iPhone"))
    #expect(line == "from=\"127.0.0.1,::1\" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDev nailgun-mesh-device jmsiPhone")
    #expect(try pair.authorizeLine(line))
    #expect(try !pair.authorizeLine(line))
    #expect(try !pair.authorize(key))
    #expect(MeshAuthorize.line("not a key", device: "x") == nil)
  }
}
