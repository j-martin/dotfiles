import Foundation
import Testing

@testable import NailgunCore

@Suite struct DevicesTests {
  private func matcher() -> UsbRuleMatcher<String> {
    UsbRuleMatcher(rules: [
      .init(id: "on", kind: .added, vendorID: 1356, productID: 3556),
      .init(id: "off", kind: .removed, vendorID: 1356, productID: 3556),
    ])
  }

  private func event(_ kind: UsbEvent.Kind, product: Int = 3556) -> UsbEvent {
    UsbEvent(kind: kind, vendorID: 1356, productID: product, productName: "ZV-1")
  }

  @Test func matchesTheKindVendorAndProduct() {
    var matcher = matcher()
    #expect(matcher.matches(event(.added), now: 100) == ["on"])
    #expect(matcher.matches(event(.removed), now: 100) == ["off"])
    #expect(matcher.matches(event(.added, product: 1), now: 100) == [])
  }

  @Test func debouncesTheSameRule() {
    var matcher = matcher()
    #expect(matcher.matches(event(.added), now: 100) == ["on"])
    #expect(matcher.matches(event(.added), now: 101.5) == [])
    #expect(matcher.matches(event(.added), now: 102.5) == ["on"])
  }

  @Test func callsTurnPausingMusicOnAndRestoreTheVolumeOff() {
    #expect(OfficeAutomation.before(scene: "office_call", command: "on") == [.pauseMusic])
    #expect(OfficeAutomation.before(scene: "office_call", command: "off") == [.setDefaultVolume])
    #expect(OfficeAutomation.before(scene: "desk", command: "on") == [])
  }

  @Test func retriesASceneWhileTheNetworkIsNotUpYet() {
    #expect(OfficeAutomation.isTransient(urlErrorCode: -1009))
    #expect(OfficeAutomation.isTransient(urlErrorCode: -1001))
    #expect(!OfficeAutomation.isTransient(urlErrorCode: -1011))
    #expect(OfficeAutomation.retryDelays.reduce(0, +) <= 60)
  }

  @Test func namesTheSceneForItsAlert() {
    #expect(OfficeAutomation.title(scene: "office_call", command: "on") == "Office call on")
  }

  @Test func turningTheDeskOffSleepsTheMac() {
    #expect(OfficeAutomation.after(scene: "desk", command: "off") == [.pauseMusic, .sleepMac])
    #expect(OfficeAutomation.after(scene: "desk", command: "on") == [])
  }
}
