import Testing

@testable import NailgunFoundation

@Suite struct MeshPairInviteTests {
  @Test func listeningRoundTrips() {
    let answer = MeshPairInvite.Answer.listening(code: "K7QM-2XHD-9PWA", addresses: ["box.local", "10.0.0.2"])
    #expect(MeshPairInvite.Answer(answer.arguments) == answer)
  }

  @Test func refusalRoundTrips() {
    let answer = MeshPairInvite.Answer.refused("its user refused")
    #expect(MeshPairInvite.Answer(answer.arguments) == answer)
  }

  @Test func listeningWithoutCodeIsNoAnswer() {
    #expect(MeshPairInvite.Answer(["listening"]) == nil)
    #expect(MeshPairInvite.Answer([]) == nil)
  }
}
