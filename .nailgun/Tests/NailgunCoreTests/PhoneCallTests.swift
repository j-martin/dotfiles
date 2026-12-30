import Testing

@testable import NailgunCore

@Suite struct PhoneCallTests {
  @Test func startsOnceWhenACallAppTakesTheMicrophone() {
    var call = PhoneCall()
    var started = call.observe(recording: ["us.zoom.xos"])
    #expect(!started)
    started = call.observe(recording: ["com.apple.telephonyutilities.callservicesd"])
    #expect(started)
    started = call.observe(recording: ["com.apple.telephonyutilities.callservicesd"])
    #expect(!started)
    started = call.observe(recording: [])
    #expect(!started)
    started = call.observe(recording: ["com.apple.FaceTime"])
    #expect(started)
  }
}
