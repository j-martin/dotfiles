import Foundation
import Testing

@testable import MeshCore

@Suite struct APNsDevicesTests {
  let token = String(repeating: "ab", count: 32)

  @Test func keepsOneTokenPerMachine() {
    var devices = APNsDevices()
    let first = devices.register(arguments: [token, "development"], from: "iphone")
    #expect(first)
    let other = String(repeating: "cd", count: 32)
    let second = devices.register(arguments: [other, "production"], from: "iphone")
    #expect(second)
    #expect(devices.devices.map(\.token) == [other])
    #expect(devices.devices.first?.host == "api.push.apple.com")
  }

  @Test func refusesWhatIsNotAToken() {
    var devices = APNsDevices()
    let word = devices.register(arguments: ["nope"], from: "iphone")
    let none = devices.register(arguments: [], from: "iphone")
    #expect(!word && !none)
    #expect(devices.devices.isEmpty)
  }

  @Test func forgetsARefusedToken() {
    var devices = APNsDevices()
    _ = devices.register(arguments: [token], from: "iphone")
    #expect(devices.devices.first?.host == "api.sandbox.push.apple.com")
    devices.forget(token)
    #expect(devices.devices.isEmpty)
  }

  @Test func writesTheAlert() {
    let payload = String(decoding: APNsDevices.payload(title: "t needs you", body: "On mac"), as: UTF8.self)
    #expect(payload == #"{"aps":{"alert":{"body":"On mac","title":"t needs you"},"sound":"default"}}"#)
    #expect(APNsDevices.hex(Data([0x0a, 0xff])) == "0aff")
  }

  @Test func namesTheAgentToOpen() throws {
    let payload = APNsDevices.payload(title: "t", body: "b", machine: "mac", terminal: "t7")
    let userInfo = try #require(try JSONSerialization.jsonObject(with: payload) as? [AnyHashable: Any])
    let agent = APNsDevices.agent(in: userInfo)
    #expect(agent?.machine == "mac" && agent?.terminal == "t7")
    #expect(APNsDevices.agent(in: ["agent": ["machine": "mac", "terminal": "t7; rm"]]) == nil)
  }
}
