import CoreAudio
import Foundation
import NailgunCore
import NailgunKit

/// A CoreAudio device.
struct AudioDevice: Equatable {
  let id: AudioObjectID

  private static let mainVolume: AudioObjectPropertySelector = 0x766D_7663  // 'vmvc'
  private static let mainBalance: AudioObjectPropertySelector = 0x766D_6263  // 'vmbc'

  private func address(
    _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
    element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
  ) -> AudioObjectPropertyAddress {
    return AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
  }

  private func string(_ selector: AudioObjectPropertySelector) -> String? {
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    var property = address(selector)
    guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr else {
      return nil
    }
    return value?.takeRetainedValue() as String?
  }

  private func float(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope, element: UInt32)
    -> Float32?
  {
    var property = address(selector, scope: scope, element: element)
    guard AudioObjectHasProperty(id, &property) else {
      return nil
    }
    var value: Float32 = 0
    var size = UInt32(MemoryLayout<Float32>.size)
    return AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr ? value : nil
  }

  @discardableResult
  private func setFloat(
    _ selector: AudioObjectPropertySelector, _ value: Float32, scope: AudioObjectPropertyScope, element: UInt32
  ) -> Bool {
    var property = address(selector, scope: scope, element: element)
    var settable: DarwinBoolean = false
    guard AudioObjectHasProperty(id, &property),
      AudioObjectIsPropertySettable(id, &property, &settable) == noErr, settable.boolValue
    else {
      return false
    }
    var newValue = value
    return AudioObjectSetPropertyData(id, &property, 0, nil, UInt32(MemoryLayout<Float32>.size), &newValue) == noErr
  }

  var name: String { string(kAudioObjectPropertyName) ?? "" }
  var uid: String { string(kAudioDevicePropertyDeviceUID) ?? "" }

  /// A readable transport type.
  var transportType: String {
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    var property = address(kAudioDevicePropertyTransportType)
    guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr else {
      return ""
    }
    switch value {
    case kAudioDeviceTransportTypeBuiltIn: return "Built-in"
    case kAudioDeviceTransportTypeUSB: return "USB"
    case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "Bluetooth"
    case kAudioDeviceTransportTypeHDMI: return "HDMI"
    case kAudioDeviceTransportTypeDisplayPort: return "DisplayPort"
    case kAudioDeviceTransportTypeAirPlay: return "AirPlay"
    case kAudioDeviceTransportTypeVirtual: return "Virtual"
    case kAudioDeviceTransportTypeAggregate: return "Aggregate"
    case kAudioDeviceTransportTypeThunderbolt: return "Thunderbolt"
    case kAudioDeviceTransportTypeFireWire: return "FireWire"
    case kAudioDeviceTransportTypePCI: return "PCI"
    default: return "Unknown"
    }
  }

  /// Whether the device has streams in `scope`.
  func hasStreams(_ scope: AudioObjectPropertyScope) -> Bool {
    var property = address(kAudioDevicePropertyStreams, scope: scope)
    var size: UInt32 = 0
    return AudioObjectGetPropertyDataSize(id, &property, 0, nil, &size) == noErr && size > 0
  }

  /// The output volume from 0 to 100, nil when the device has none.
  var volume: Double? {
    if let value = float(Self.mainVolume, scope: kAudioObjectPropertyScopeOutput, element: 0) {
      return Double(value) * 100
    }
    let channels = [1, 2].compactMap {
      float(kAudioDevicePropertyVolumeScalar, scope: kAudioObjectPropertyScopeOutput, element: UInt32($0))
    }
    return channels.isEmpty ? nil : Double(channels.reduce(0, +)) / Double(channels.count) * 100
  }

  /// Sets the output volume from 0 to 100.
  @discardableResult
  func setVolume(_ value: Double) -> Bool {
    let scalar = Float32(min(max(value, 0), 100) / 100)
    if setFloat(Self.mainVolume, scalar, scope: kAudioObjectPropertyScopeOutput, element: 0) {
      return true
    }
    let results = [1, 2].map {
      setFloat(kAudioDevicePropertyVolumeScalar, scalar, scope: kAudioObjectPropertyScopeOutput, element: UInt32($0))
    }
    return results.contains(true)
  }

  /// Sets the balance, 0.5 being centered.
  @discardableResult
  func setBalance(_ value: Double) -> Bool {
    return setFloat(Self.mainBalance, Float32(value), scope: kAudioObjectPropertyScopeOutput, element: 0)
  }

  /// Whether the output is muted.
  var isMuted: Bool {
    for element: UInt32 in [0, 1, 2] {
      if let value = uint(kAudioDevicePropertyMute, element: element) {
        return value != 0
      }
    }
    return false
  }

  private func uint(_ selector: AudioObjectPropertySelector, element: UInt32) -> UInt32? {
    var property = address(selector, scope: kAudioObjectPropertyScopeOutput, element: element)
    guard AudioObjectHasProperty(id, &property) else {
      return nil
    }
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    return AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr ? value : nil
  }

  /// Mutes or unmutes the output.
  @discardableResult
  func setMuted(_ muted: Bool) -> Bool {
    var done = false
    for element: UInt32 in [0, 1, 2] {
      var property = address(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput, element: element)
      var settable: DarwinBoolean = false
      guard AudioObjectHasProperty(id, &property),
        AudioObjectIsPropertySettable(id, &property, &settable) == noErr, settable.boolValue
      else {
        continue
      }
      var value: UInt32 = muted ? 1 : 0
      if AudioObjectSetPropertyData(id, &property, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr {
        done = true
      }
    }
    return done
  }
}

/// The CoreAudio devices and the default ones.
package enum AudioDevices {
  /// All the devices.
  static var all: [AudioDevice] {
    var property = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &property, 0, nil, &size) == noErr
    else {
      return []
    }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &property, 0, nil, &size, &ids) == noErr
    else {
      return []
    }
    return ids.map(AudioDevice.init)
  }

  /// The devices with outputs.
  static var outputs: [AudioDevice] { all.filter { $0.hasStreams(kAudioObjectPropertyScopeOutput) } }

  /// The devices with inputs.
  static var inputs: [AudioDevice] { all.filter { $0.hasStreams(kAudioObjectPropertyScopeInput) } }

  /// Returns the device with `uid`.
  static func device(uid: String) -> AudioDevice? {
    return all.first { $0.uid == uid }
  }

  private static func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioDevice? {
    var property = AudioObjectPropertyAddress(
      mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var id = AudioObjectID(kAudioObjectUnknown)
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &property, 0, nil, &size, &id) == noErr,
      id != kAudioObjectUnknown
    else {
      return nil
    }
    return AudioDevice(id: id)
  }

  private static func setDefault(_ selector: AudioObjectPropertySelector, _ device: AudioDevice) -> Bool {
    var property = AudioObjectPropertyAddress(
      mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var id = device.id
    return AudioObjectSetPropertyData(
      AudioObjectID(kAudioObjectSystemObject), &property, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &id)
      == noErr
  }

  static var defaultOutput: AudioDevice? { defaultDevice(kAudioHardwarePropertyDefaultOutputDevice) }
  static var defaultInput: AudioDevice? { defaultDevice(kAudioHardwarePropertyDefaultInputDevice) }

  /// The input dictation records from: the default one.
  package static var dictationInput: DictationInput? {
    return defaultInput.map { DictationInput(name: $0.name, uid: $0.uid, transport: $0.transportType) }
  }

  /// Makes `device` the default output, and the one of the system sounds when `effects`.
  static func setDefaultOutput(_ device: AudioDevice, effects: Bool) -> Bool {
    let done = setDefault(kAudioHardwarePropertyDefaultOutputDevice, device)
    if done && effects {
      _ = setDefault(kAudioHardwarePropertyDefaultSystemOutputDevice, device)
    }
    return done
  }

  /// Makes `device` the default input.
  static func setDefaultInput(_ device: AudioDevice) -> Bool {
    return setDefault(kAudioHardwarePropertyDefaultInputDevice, device)
  }

  /// Calls `handler` on the main queue when the default output device changes.
  /// Calls `handler` on the main queue whenever the default input device changes, e.g. macOS picking headphones.
  static func onDefaultInputChange(_ handler: @escaping () -> Void) {
    listen(kAudioHardwarePropertyDefaultInputDevice, handler)
  }

  /// Calls `handler` on the main queue whenever a device is plugged in or out.
  static func onDevicesChange(_ handler: @escaping () -> Void) {
    listen(kAudioHardwarePropertyDevices, handler)
  }

  private static func listen(_ selector: AudioObjectPropertySelector, _ handler: @escaping () -> Void) {
    var property = AudioObjectPropertyAddress(
      mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &property, .main) { _, _ in
      handler()
    }
  }

  static func onDefaultOutputChange(_ handler: @escaping () -> Void) {
    var property = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &property, .main) { _, _ in
      handler()
    }
  }
}

/// The processes using audio, as CoreAudio sees them.
enum AudioProcesses {
  /// Returns the bundle ids of the processes taking audio from an input now, e.g. the microphone.
  static func recording() -> Set<String> {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr
    else {
      return []
    }
    var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard
      AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &processes)
        == noErr
    else {
      return []
    }
    var found = Set<String>()
    for process in processes where isRunningInput(process) {
      if let bundleID = bundleID(of: process) {
        found.insert(bundleID)
      }
    }
    return found
  }

  private static func isRunningInput(_ process: AudioObjectID) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioProcessPropertyIsRunningInput, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    return AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr && value != 0
  }

  private static func bundleID(of process: AudioObjectID) -> String? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioProcessPropertyBundleID, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr else {
      return nil
    }
    return value?.takeRetainedValue() as String?
  }
}
