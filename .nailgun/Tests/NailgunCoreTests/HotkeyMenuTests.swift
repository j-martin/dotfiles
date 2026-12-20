import NailgunCore
import Testing

@Suite struct HotkeyMenuTests {
  @Test func findsTheChordOfTheGlobalBindingRunningAnActionWithoutArguments() throws {
    let config = try HotkeyConfig.parse(
      """
      global:
        - key: y
          shift: true
          action: dictation.confirmLast
        - key: b
          action: display.brightness
          args: [0.8]
      """)
    #expect(
      config.chord(forAction: "dictation.confirmLast") == KeyChord(modifiers: [.cmd, .alt, .ctrl, .shift], key: "y"))
    #expect(config.chord(forAction: "display.brightness") == nil)
    #expect(config.chord(forAction: "missing") == nil)
  }

  @Test func showsLettersArrowsAndFunctionKeysInAMenu() {
    #expect(KeyChord(modifiers: [], key: "J").menuKey == "j")
    #expect(KeyChord(modifiers: [], key: "up").menuKey == "\u{F700}")
    #expect(KeyChord(modifiers: [], key: "f3").menuKey == "\u{F706}")
    #expect(KeyChord(modifiers: [], key: "space").menuKey == " ")
    #expect(KeyChord(modifiers: [], key: "mute").menuKey == nil)
  }
}
