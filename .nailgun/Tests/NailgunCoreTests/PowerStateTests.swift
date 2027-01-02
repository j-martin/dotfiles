import Testing

@testable import NailgunCore

@Suite struct PowerStateTests {
  @Test func alertsOnlyWhenTheSourceChanges() {
    let battery = PowerState(plugged: false, percent: 80)
    let plugged = PowerState(plugged: true, percent: 81)
    #expect(plugged.alert(from: battery) == "🔌 Power - Plugged in, 81%")
    #expect(battery.alert(from: plugged) == "🔋 Power - On battery, 80%")
    #expect(PowerState(plugged: true, percent: 90).alert(from: plugged) == nil)
    #expect(plugged.alert(from: nil) == nil)
  }
}
