import MeshCore
import Testing

struct MeshPairingInvitationTests {
  @Test func readsBackTheInvitationItsURLHolds() throws {
    let code = MeshPairing.newCode()
    let invitation = MeshPairing.Invitation(
      name: "mac", user: "jm", addresses: ["mac.local", "mac.tail.ts.net", "10.0.0.5"], code: code)
    #expect(invitation.url.hasPrefix("nailgun-mesh://pair?name=mac&user=jm&code="))
    let read = try #require(MeshPairing.Invitation.parse(invitation.url))
    #expect(read.addresses == invitation.addresses)
    #expect(read.code == MeshPairing.normalized(code))
  }

  @Test func refusesAnotherURLOrOneWithoutAnAddress() {
    #expect(MeshPairing.Invitation.parse("https://example.com/pair?name=mac") == nil)
    #expect(MeshPairing.Invitation.parse("nailgun-mesh://pair?name=mac&user=jm&code=K7QM-2XHD-9PWA") == nil)
  }
}
