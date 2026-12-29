import Foundation
import NailgunFoundation

/// An event of the keyboard and mouse sharing between two Macs of the mesh, sent as the mesh event `input`, its kind
/// the first argument. The Mac lending its keyboard and mouse sends what they do as macOS has them (key codes, flags,
/// click counts), since both ends are Macs; the Mac they are lent to answers.
public enum MeshInputEvent: Equatable, Sendable {
  /// The pointer crossed at `position` (0 to 1) along the edge, `flags` the modifiers held.
  case enter(position: Double, flags: UInt64)
  /// The pointer moved by this much, in points.
  case move(dx: Double, dy: Double)
  /// A mouse button (0 left, 1 right, 2 and up the others) went down or up, the `clicks` it makes (2 for a double click).
  case button(number: Int, down: Bool, clicks: Int)
  /// A scroll, in pixels when `continuous` (a trackpad), else in lines, with the trackpad's phases.
  case scroll(dy: Int, dx: Int, continuous: Bool, phase: Int, momentum: Int)
  /// A key went down or up, or repeats.
  case key(code: Int, down: Bool, autorepeat: Bool, flags: UInt64)
  /// A modifier key went down or up, `flags` the modifiers held after.
  case flags(code: Int, flags: UInt64)
  /// A media key (a system-defined event of subtype 8), its `data1`.
  case media(data1: Int)
  /// The keys still down and the modifiers held, every `heartbeatSeconds` while lent, so the other Mac releases any
  /// key whose release got lost.
  case held(keys: [Int], flags: UInt64)
  /// The Mac lending them took them back.
  case leave
  /// The pointer went back through the edge, at `position` along it.
  case back(position: Double)
  /// The keyboard or mouse of the Mac they were lent to was used: it takes itself back.
  case takeover
  /// The Mac does not take this machine's keyboard and mouse: off, or not its neighbor.
  case refused
  /// Its user asked from the Mac sending it to share the keyboard and mouse with it, that Mac on `side` of this one.
  case enable(side: MeshInputSettings.Side)
  /// Sharing was turned off on the Mac sending it: it stops on every Mac.
  case disable
  /// The Mac they are lent to is still there, every `heartbeatSeconds`.
  case alive
  /// The Mac sending it was placed beside the one getting it (`mesh input place`), beyond its `side` edge, or taken
  /// away with nil.
  case place(side: MeshInputSettings.Side?)

  /// The mesh event carrying them.
  public static let event = "input"
  /// How often each side tells the other it is still there while the keyboard and mouse are lent.
  public static let heartbeatSeconds: TimeInterval = 0.5
  /// How long without a word from the other side before giving up: the keys are released and the pointer comes back.
  public static let silenceSeconds: TimeInterval = 2

  /// Its arguments in the mesh event, its kind first.
  public var arguments: [String] {
    switch self {
    case .enter(let position, let flags): return ["enter", String(position), String(flags)]
    case .move(let dx, let dy): return ["move", String(dx), String(dy)]
    case .button(let number, let down, let clicks): return ["button", String(number), flag(down), String(clicks)]
    case .scroll(let dy, let dx, let continuous, let phase, let momentum):
      return ["scroll", String(dy), String(dx), flag(continuous), String(phase), String(momentum)]
    case .key(let code, let down, let autorepeat, let flags):
      return ["key", String(code), flag(down), flag(autorepeat), String(flags)]
    case .flags(let code, let flags): return ["flags", String(code), String(flags)]
    case .media(let data1): return ["media", String(data1)]
    case .held(let keys, let flags): return ["held", String(flags)] + keys.map(String.init)
    case .leave: return ["leave"]
    case .back(let position): return ["back", String(position)]
    case .takeover: return ["takeover"]
    case .refused: return ["refused"]
    case .enable(let side): return ["enable", side.rawValue]
    case .disable: return ["disable"]
    case .alive: return ["alive"]
    case .place(let side): return ["place", side?.rawValue ?? "none"]
    }
  }

  /// Reads the event of the mesh event's `arguments`, nil when they are not one.
  public init?(arguments: [String]) {
    guard let kind = arguments.first else {
      return nil
    }
    let values = Array(arguments.dropFirst())
    func int(_ index: Int) -> Int? { values.indices.contains(index) ? Int(values[index]) : nil }
    func double(_ index: Int) -> Double? { values.indices.contains(index) ? Double(values[index]) : nil }
    func bits(_ index: Int) -> UInt64? { values.indices.contains(index) ? UInt64(values[index]) : nil }
    func bool(_ index: Int) -> Bool? { values.indices.contains(index) ? values[index] == "1" : nil }
    switch kind {
    case "enter":
      guard let position = double(0), let flags = bits(1) else { return nil }
      self = .enter(position: position, flags: flags)
    case "move":
      guard let dx = double(0), let dy = double(1) else { return nil }
      self = .move(dx: dx, dy: dy)
    case "button":
      guard let number = int(0), let down = bool(1), let clicks = int(2) else { return nil }
      self = .button(number: number, down: down, clicks: clicks)
    case "scroll":
      guard let dy = int(0), let dx = int(1), let continuous = bool(2), let phase = int(3), let momentum = int(4) else {
        return nil
      }
      self = .scroll(dy: dy, dx: dx, continuous: continuous, phase: phase, momentum: momentum)
    case "key":
      guard let code = int(0), let down = bool(1), let autorepeat = bool(2), let flags = bits(3) else { return nil }
      self = .key(code: code, down: down, autorepeat: autorepeat, flags: flags)
    case "flags":
      guard let code = int(0), let flags = bits(1) else { return nil }
      self = .flags(code: code, flags: flags)
    case "media":
      guard let data1 = int(0) else { return nil }
      self = .media(data1: data1)
    case "held":
      guard let flags = bits(0) else { return nil }
      let keys = values.dropFirst().compactMap { Int($0) }
      guard keys.count == values.count - 1 else { return nil }
      self = .held(keys: keys, flags: flags)
    case "leave": self = .leave
    case "back":
      guard let position = double(0) else { return nil }
      self = .back(position: position)
    case "takeover": self = .takeover
    case "refused": self = .refused
    case "enable":
      guard let name = values.first, let side = MeshInputSettings.Side(rawValue: name) else { return nil }
      self = .enable(side: side)
    case "disable": self = .disable
    case "alive": self = .alive
    case "place":
      guard let name = values.first else { return nil }
      if name == "none" {
        self = .place(side: nil)
      } else {
        guard let side = MeshInputSettings.Side(rawValue: name) else { return nil }
        self = .place(side: side)
      }
    default: return nil
    }
  }
}

private func flag(_ value: Bool) -> String {
  return value ? "1" : "0"
}
