import NailgunCore
import Testing

struct DictationInputTests {
  @Test func summaryNamesTheDeviceAndItsTransport() {
    let input = DictationInput(name: "MacBook Pro Microphone", uid: "BuiltInMicrophoneDevice", transport: "Built-in")
    #expect(DictationInput.summary(input) == "MacBook Pro Microphone (Built-in)")
    #expect(DictationInput.summary(DictationInput(name: "Mic", uid: "m", transport: "")) == "Mic")
    #expect(DictationInput.summary(nil) == "No input device")
  }
}
