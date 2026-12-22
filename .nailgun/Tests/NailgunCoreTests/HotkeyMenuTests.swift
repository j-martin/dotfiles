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

  @Test func namesTheShortcutOfAGlobalBindingElseOfAModeBindingAfterItsTrigger() throws {
    let config = try HotkeyConfig.parse(
      """
      global:
        - key: y
          action: dictation.confirmLast
      modes:
        - name: Hyper
          trigger:
            key: space
          bindings:
            - key: d
              action: herdr.toggleAgentFocusPause
            - key: space
              shift: true
              action: media.pauseAll
      """)
    #expect(config.shortcut(forAction: "dictation.confirmLast") == "Hyper-Y")
    #expect(config.shortcut(forAction: "herdr.toggleAgentFocusPause") == "Hyper-Space, then D")
    #expect(config.shortcut(forAction: "media.pauseAll") == "Hyper-Space, then Shift-Space")
    #expect(config.shortcut(forAction: "missing") == nil)
  }

  @Test func namesHyperAndTheModifiersAddedToIt() {
    let hyper: Set<Modifier> = [.cmd, .alt, .ctrl]
    #expect(KeyChord(modifiers: hyper, key: "j").label(hyper: hyper) == "Hyper-J")
    #expect(KeyChord(modifiers: hyper.union([.shift]), key: "y").label(hyper: hyper) == "Hyper-Shift-Y")
    #expect(KeyChord(modifiers: hyper, key: "space").label(hyper: hyper) == "Hyper-Space")
  }

  @Test func showsTheSymbolsOfAChordWithoutHyper() {
    let hyper: Set<Modifier> = [.cmd, .alt, .ctrl]
    #expect(KeyChord(modifiers: [.cmd, .ctrl], key: "space").label(hyper: hyper) == "⌘⌃Space")
    #expect(KeyChord(modifiers: [.cmd], key: "j").label(hyper: []) == "⌘J")
  }

  @Test func usesTheHyperOfTheConfig() throws {
    let config = try HotkeyConfig.parse(
      """
      hyper: [ctrl, alt]
      global:
        - key: k
          action: snippets.pick
      """)
    #expect(config.label(KeyChord(modifiers: [.ctrl, .alt], key: "k")) == "Hyper-K")
  }
}
