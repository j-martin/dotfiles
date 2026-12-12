import Testing

@testable import NailgunCore

@Suite struct HerdrDeliveryTests {
  @Test func sendsFirstOnceAPromptIsTyped() {
    #expect(HerdrDelivery.ordered([.paste, .send, .emacs, .buffer], typed: true) == [.send, .paste, .emacs, .buffer])
  }

  @Test func pastesFirstWhenNothingIsTyped() {
    #expect(HerdrDelivery.ordered([.paste, .send, .emacs], typed: false) == [.paste, .send, .emacs])
  }

  @Test func keepsTheBufferRowsFirst() {
    #expect(
      HerdrDelivery.ordered([.buffer, .pasteBuffer, .sendBuffer, .paste, .send, .emacs], typed: true) == [
        .buffer, .pasteBuffer, .sendBuffer, .send, .paste, .emacs,
      ])
  }
}
