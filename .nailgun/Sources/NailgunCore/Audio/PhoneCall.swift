/// Tells a call starting from the apps taking the microphone: the Phone app, FaceTime and the call service, which
/// carries the calls of the iPhone (Continuity) and of FaceTime.
public struct PhoneCall: Equatable, Sendable {
  /// The bundle ids of the apps whose use of the microphone is a call.
  public static let bundleIDs: Set<String> = [
    "com.apple.mobilephone", "com.apple.FaceTime", "com.apple.TelephonyUtilities",
    "com.apple.telephonyutilities.callservicesd",
  ]

  /// Whether a call was going on at the last `observe`.
  public private(set) var active = false

  public init() {}

  /// Takes the bundle ids of the processes taking the microphone now, and returns whether a call just started.
  public mutating func observe(recording: Set<String>) -> Bool {
    let now = !recording.isDisjoint(with: Self.bundleIDs)
    defer { active = now }
    return now && !active
  }
}
