import Foundation
import Testing

@testable import MeshCore

@Suite struct MeshPairingTests {
  @Test func digestsAsTheStandardSays() {
    #expect(
      MeshDigest.hex(MeshDigest.sha256(Array("abc".utf8)))
        == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    #expect(
      MeshDigest.hex(MeshDigest.sha256([]))
        == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    let long = Array("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)
    #expect(
      MeshDigest.hex(MeshDigest.sha256(long)) == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    // RFC 4231, test cases 1 and 6.
    #expect(
      MeshDigest.hex(
        MeshDigest.hmac(key: [UInt8](repeating: 0x0b, count: 20), message: Array("Hi There".utf8)))
        == "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7")
    #expect(
      MeshDigest.hex(
        MeshDigest.hmac(
          key: [UInt8](repeating: 0xaa, count: 131),
          message: Array("Test Using Larger Than Block-Size Key - Hash Key First".utf8)))
        == "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54")
  }

  @Test func makesCodesAndReadsThemAsTyped() {
    let code = MeshPairing.newCode()
    #expect(code.count == 14)
    #expect(MeshPairing.normalized(code) == code)
    #expect(MeshPairing.normalized("k7qm 2xhd 9pwo") == "K7QM-2XHD-9PW0")
    #expect(MeshPairing.normalized("K7QM-2XHD") == nil)
    #expect(MeshPairing.normalized("K7QM-2XHD-9PWU") == nil)
  }

  @Test func onlyTheCodeSignsARequestAndItsReply() {
    let request = MeshPairing.Request(name: "box", user: "jm", key: "ssh-ed25519 AAAA box", code: "K7QM-2XHD-9PWA")
    #expect(request.isSigned(with: "k7qm2xhd9pwa"))
    #expect(!request.isSigned(with: "K7QM-2XHD-9PWB"))
    var forged = request
    forged.key = "ssh-ed25519 BBBB other"
    #expect(!forged.isSigned(with: "K7QM-2XHD-9PWA"))
    let reply = MeshPairing.Reply(
      name: "mac", user: "jm", keys: ["ssh-ed25519 CCCC mac"], hostKeys: ["ssh-ed25519 DDDD"], answering: request,
      code: "K7QM-2XHD-9PWA")
    #expect(reply.answers(request, code: "K7QM-2XHD-9PWA"))
    #expect(
      !reply.answers(
        MeshPairing.Request(name: "box", user: "jm", key: "x", code: "K7QM-2XHD-9PWA"), code: "K7QM-2XHD-9PWA"))
    var swapped = reply
    swapped.hostKeys = ["ssh-ed25519 EEEE"]
    #expect(!swapped.answers(request, code: "K7QM-2XHD-9PWA"))
    #expect(!MeshPairing.Reply(refusing: "wrong code").answers(request, code: "K7QM-2XHD-9PWA"))
  }
}
