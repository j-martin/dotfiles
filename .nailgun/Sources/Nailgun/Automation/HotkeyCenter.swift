import Carbon
import NailgunCore

/// Global hotkeys registered with Carbon's `RegisterEventHotKey`, which needs no Accessibility permission and never
/// sees the other key presses.
final class HotkeyCenter {
  static let shared = HotkeyCenter()

  private struct Registration {
    var reference: EventHotKeyRef
    var handler: () -> Void
  }

  private var registrations: [UInt32: Registration] = [:]
  private var nextID: UInt32 = 1
  private let signature: OSType = 0x6E67_6E21  // "ngn!"

  private init() {
    var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    let callback: EventHandlerUPP = { _, event, _ in
      var hotkeyID = EventHotKeyID()
      let status = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
        MemoryLayout<EventHotKeyID>.size, nil, &hotkeyID)
      if status == noErr {
        HotkeyCenter.shared.registrations[hotkeyID.id]?.handler()
      }
      return noErr
    }
    InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventType, nil, nil)
  }

  /// Registers `chord` to call `handler`, and returns its identifier, nil when the key is unknown or the chord is
  /// taken.
  func register(_ chord: KeyChord, handler: @escaping () -> Void) -> UInt32? {
    guard let code = KeyCodes.code(for: chord.key) else {
      return nil
    }
    var modifiers: UInt32 = 0
    for modifier in chord.modifiers {
      switch modifier {
      case .cmd: modifiers |= UInt32(cmdKey)
      case .alt: modifiers |= UInt32(optionKey)
      case .ctrl: modifiers |= UInt32(controlKey)
      case .shift: modifiers |= UInt32(shiftKey)
      }
    }
    let id = nextID
    nextID += 1
    var reference: EventHotKeyRef?
    let status = RegisterEventHotKey(
      code, modifiers, EventHotKeyID(signature: signature, id: id), GetApplicationEventTarget(), 0, &reference)
    guard status == noErr, let reference else {
      return nil
    }
    registrations[id] = Registration(reference: reference, handler: handler)
    return id
  }

  /// Unregisters the hotkeys of `ids`.
  func unregister(_ ids: [UInt32]) {
    for id in ids {
      if let registration = registrations.removeValue(forKey: id) {
        UnregisterEventHotKey(registration.reference)
      }
    }
  }
}
