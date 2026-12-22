import Foundation
import NailgunCore
import NailgunFoundation
import Testing
import Yams

struct DictationMeshImportTests {
  private func host(_ yaml: String) throws -> MeshSettings.Host {
    return try YAMLDecoder().decode(MeshSettings.Host.self, from: yaml)
  }

  @Test func copiesWithTheKeyOfTheHostAskingNothing() throws {
    let mini = try host("{name: mini, destination: jm@mini.local, options: [-p, '2200']}")
    let arguments = DictationMeshImport.sshArguments(mini)
    #expect(
      arguments.prefix(6) == [
        "-i", Paths.expand("~/.ssh/host-jm_mini.local"), "-o", "IdentitiesOnly=yes", "-p", "2200",
      ])
    #expect(arguments.contains("BatchMode=yes"))
    #expect(arguments.suffix(2) == ["jm@mini.local", DictationMeshImport.remoteCommand])
  }

  @Test func theCopyIsConsistentAndTellsAMissingDatabase() {
    #expect(DictationMeshImport.remoteCommand.contains("VACUUM INTO"))
    #expect(DictationMeshImport.remoteCommand.contains("exit 3"))
  }

  @Test func copiesFromTheHostsThenTheMachinesLinkingHere() throws {
    let hosts = [try host("{name: mini, destination: jm@mini.local}")]
    let reach = ["mini": "jm@localhost:2223", "mac": "jm@localhost:2222", "box": "nonsense"]
    let sources = DictationMeshImport.sources(hosts: hosts, reach: reach)
    #expect(sources.map(\.name) == ["mini", "mac"])
    #expect(sources[1].sshArguments.suffix(4) == ["-p", "2222", "jm@localhost", DictationMeshImport.remoteCommand])
    #expect(
      DictationMeshImport.question(sources) == "Copy the dictation databases of mini, mac over ssh and merge them here")
  }
}
