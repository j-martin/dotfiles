import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct MeshSSHDTests {
  private func temporaryPath(_ name: String) -> String {
    return FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID())-\(name)").path
  }

  @Test func theNodeRunsItsOwnServerOnlyForTheReversePortsAndNotOnTheSystemPort() {
    let reverse = MeshSettings.Host(name: "box", reversePort: 2222)
    #expect(MeshSettings(hosts: [reverse]).sshPort == MeshSSHD.defaultPort)
    #expect(MeshSettings(hosts: [reverse]).runsSSHD)
    #expect(!MeshSettings(hosts: [MeshSettings.Host(name: "box")]).runsSSHD)
    #expect(!MeshSettings(hosts: [reverse], sshPort: 22).runsSSHD)
  }

  @Test func theReversePortLeadsToTheServerPort() {
    let host = MeshSettings.Host(name: "box", reversePort: 2222)
    #expect(host.linkArguments(connectOptions: [], user: "jm", sshPort: 2022).contains("2222:127.0.0.1:2022"))
    #expect(
      host.forwardArguments("forward", connectOptions: [], controlPath: "/c", sshPort: 2022)?.contains(
        "2222:127.0.0.1:2022") == true)
  }

  @Test func itListensOnLoopbackWithKeysOnly() {
    let configuration = MeshSSHD(port: 2022, directory: "/d") { _, _ in }.configuration(user: "jm")
    for line in [
      "Port 2022", "ListenAddress 127.0.0.1", "HostKey /d/host_ed25519", "PasswordAuthentication no",
      "UsePAM no", "AllowUsers jm",
    ] {
      #expect(configuration.split(separator: "\n").contains(Substring(line)))
    }
  }

  @Test func theMachinesTellTheHostKeyOfTheServerTheirTunnelLeadsTo() throws {
    let tunnel = SSHTunnel(
      host: "mac.local", port: 2222, mesh: true, machine: "mac", user: "jm", hostKey: "ssh-ed25519 K")
    let other = SSHTunnel(host: "pi", port: 2223, mesh: true, machine: "pi", user: "jm", hostKey: "ssh-ed25519 O")
    let arguments = try [tunnel, other].map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
    let replies = [MeshMessage(kind: .reply, from: "box", arguments: arguments)]
    #expect(MeshStatus.hostKeys(from: replies, here: "mac") == ["jm@localhost:2222": "ssh-ed25519 K"])
  }

  @Test func trustsTheHostKeyOfATargetReplacingTheOldOne() throws {
    let path = temporaryPath("known_hosts")
    try
      "[localhost]:2222 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOld0000000000000000000000000000000000000000\nbox ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBox0000000000000000000000000000000000000000\n"
      .write(toFile: path, atomically: true, encoding: .utf8)
    let known = SSHKnownHosts(path: path)
    #expect(SSHKnownHosts.pattern("jm@localhost:2222") == "[localhost]:2222")
    #expect(SSHKnownHosts.pattern("jm@box") == "box")
    let key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINew0000000000000000000000000000000000000000"
    #expect(try known.trust(target: "jm@localhost:2222", key: key))
    #expect(try !known.trust(target: "jm@localhost:2222", key: key))
    let lines = try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n")
    #expect(lines.contains("[localhost]:2222 \(key)"))
    #expect(!lines.contains { $0.contains("IOld") })
    #expect(lines.contains { $0.hasPrefix("box ") })
  }
}
