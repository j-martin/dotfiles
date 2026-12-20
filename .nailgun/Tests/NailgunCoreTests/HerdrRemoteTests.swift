import Testing

@testable import NailgunCore

@Suite struct HerdrRemoteTests {
  @Test func aRemoteAddressNamesItsMachine() {
    #expect(HerdrRemote.machine(of: "vps/t7") == "vps")
    #expect(HerdrRemote.machine(of: "t7") == nil)
  }

  @Test func aRemoteAgentsSpaceIsItsLabelsDirectoryOnItsMachine() {
    #expect(HerdrRemote.spaceName(address: "vps/t7", label: "/home/me/src/spaces/20261213-api") == "vps: 20261213-api")
  }

  @Test func aLocalAgentOrOneWithoutTheLabelHasNoRemoteSpace() {
    #expect(HerdrRemote.spaceName(address: "t7", label: "/src/spaces/x") == nil)
    #expect(HerdrRemote.spaceName(address: "vps/t7", label: nil) == nil)
    #expect(HerdrRemote.spaceName(address: "vps/t7", label: "") == nil)
  }
}
