import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct MachineEnvTests {
  @Test func picksTheFirstGlobMatchingTheShortHostName() {
    let machine = MachineEnv(
      default: "personal",
      hosts: [.init(match: "nesto*", env: "work"), .init(match: "nesto-lab*", env: "lab")])
    #expect(machine.env(hostName: "nesto-ltjarcher") == "work")
    #expect(machine.env(hostName: "nesto-lab1.local") == "work")
    #expect(machine.env(hostName: "mini.local") == "personal")
  }

  @Test func theFallbackIsMyOwnComputer() throws {
    let temp = try TemporaryDirectory()
    let path = try temp.file("nailgun.yaml", "editor: emacs\n")
    #expect(try MachineEnv.load(paths: [path]) == MachineEnv(default: "personal", hosts: []))
  }

  @Test func thePrivateSettingWins() throws {
    let temp = try TemporaryDirectory()
    let shared = try temp.file(
      "public.yaml", "machineEnv: {default: personal, hosts: [{match: 'nesto*', env: work}]}\n")
    let own = try temp.file("private.yaml", "machineEnv: {hosts: [{match: 'mini*', env: work}]}\n")
    let machine = try MachineEnv.load(paths: [shared, own])
    #expect(machine.env(hostName: "mini") == "work")
    #expect(machine.env(hostName: "nesto-ltjarcher") == "personal")
  }

  @Test func rejectsAnInvalidSetting() throws {
    let temp = try TemporaryDirectory()
    let path = try temp.file("nailgun.yaml", "machineEnv: {hosts: [{match: 'nesto*'}]}\n")
    #expect(throws: MachineEnv.Failure.self) { try MachineEnv.load(paths: [path]) }
  }

  @Test func writesTheCacheInANewDirectory() throws {
    let temp = try TemporaryDirectory()
    let path = temp.path + "/machine/env"
    try MachineEnv.write("work", to: path)
    #expect(try String(contentsOfFile: path, encoding: .utf8) == "work")
  }
}
