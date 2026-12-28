import Testing

@testable import MeshCore

@Suite struct MeshPairInviteTests {
  @Test func pairedRoundTrips() {
    let answer = MeshPairInvite.Answer.paired(
      .init(
        name: "box", user: "jm", keys: ["ssh-ed25519 AAAA jm@box"], hostKeys: ["ssh-ed25519 BBBB"],
        addresses: ["box.local", "10.0.0.2"]))
    #expect(MeshPairInvite.Answer(answer.arguments) == answer)
  }

  @Test func pairedWithEmptyListsRoundTrips() {
    let answer = MeshPairInvite.Answer.paired(.init(name: "box", user: "jm", keys: [], hostKeys: [], addresses: []))
    #expect(MeshPairInvite.Answer(answer.arguments) == answer)
  }

  @Test func refusalRoundTrips() {
    let answer = MeshPairInvite.Answer.refused("its user refused")
    #expect(MeshPairInvite.Answer(answer.arguments) == answer)
  }

  @Test func malformedIsNoAnswer() {
    #expect(MeshPairInvite.Answer(["paired", "box"]) == nil)
    #expect(MeshPairInvite.Answer(["paired", "box", "jm", "stray"]) == nil)
    #expect(MeshPairInvite.Answer([]) == nil)
  }
}
