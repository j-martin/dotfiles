import NailgunCore
import Testing

@Suite struct DictationOptionsTests {
  private let base = DictationOptions(settings: DictationSettings(speechThreshold: 0.5))

  @Test func readsTheOptionsOfTheSettings() {
    let options = DictationOptions(settings: DictationSettings(deleteWords: true, speechThreshold: 0))
    #expect(options.deleteWords)
    #expect(!options.speechCheck)
    #expect(options.casing == .automatic)
    #expect(options.quotes)
    #expect(options.spelling == .automatic)
  }

  @Test func turnsEachOptionToItsNextValue() {
    #expect(base.changing(.casing).casing == .commandLine)
    #expect(base.changing(.numbers).numbers == .digits)
    #expect(base.changing(.spelling).spelling == .lowercase)
    #expect(base.changing(.quotes).quotes == false)
    #expect(base.changing(.speechCheck).value(.speechCheck) == "off")
  }

  @Test func keepsOnlyTheOverridesAndAppliesThemBack() {
    let changed = base.changing(.numbers).changing(.deleteWords)
    let overrides = DictationOptions.overrides(changed, from: base)
    #expect(overrides == ["numbers": "digits", "deleteWords": "on"])
    #expect(DictationOptions.applying(overrides, to: base) == changed)
    #expect(DictationOptions.applying(["nope": "on", "quotes": "maybe"], to: base) == base)
  }
}
