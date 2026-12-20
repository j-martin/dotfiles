/// The input device dictation records from: the system's default input, as `AVAudioEngine` takes it.
public struct DictationInput: Encodable, Equatable, Sendable {
  public var name: String
  public var uid: String
  /// How it is connected, e.g. `Built-in`, `USB` or `Bluetooth`.
  public var transport: String

  public init(name: String, uid: String, transport: String) {
    self.name = name
    self.uid = uid
    self.transport = transport
  }

  /// One line naming it, e.g. `MacBook Pro Microphone (Built-in)`, or saying there is none when `input` is nil.
  public static func summary(_ input: DictationInput?) -> String {
    guard let input else {
      return "No input device"
    }
    return input.transport.isEmpty ? input.name : "\(input.name) (\(input.transport))"
  }
}
