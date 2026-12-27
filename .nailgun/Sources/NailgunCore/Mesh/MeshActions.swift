import Foundation

/// An action the other machines of the mesh may run here, as the mesh event of the same name: the iOS app offers it.
public struct MeshAction: Equatable, Sendable {
  /// An argument of the action, sent as a string.
  public struct Argument: Equatable, Sendable {
    public var name: String
    public var summary: String
    /// Whether it is passed to the action as a number.
    public var number: Bool
    public var optional: Bool
    /// The event listing the values it takes, see `MeshEventInfo.Argument.listedBy`.
    public var listedBy: String?

    public init(
      name: String, summary: String, number: Bool = false, optional: Bool = false, listedBy: String? = nil
    ) {
      self.name = name
      self.summary = summary
      self.number = number
      self.optional = optional
      self.listedBy = listedBy
    }
  }

  /// The action, also the event's name.
  public var action: String
  public var summary: String
  public var arguments: [Argument]

  public init(_ action: String, _ summary: String, arguments: [Argument] = []) {
    self.action = action
    self.summary = summary
    self.arguments = arguments
  }

  /// The actions the mesh may run: media, audio, home, display, Google Meet and jobs, none needing the screen.
  public static let all: [MeshAction] = [
    MeshAction("media.playpause", "Plays or pauses what plays here."),
    MeshAction("media.next", "Plays the next song of Music."),
    MeshAction("media.previous", "Plays the previous song of Music."),
    MeshAction("media.current", "Shows the current song of Music."),
    MeshAction("media.favorite", "Favorites the current song of Music."),
    MeshAction("media.playMusic", "Pauses every machine's media, then plays Music here."),
    MeshAction(
      "audio.setVolume", "Sets the output volume, the device's default without a level.",
      arguments: [Argument(name: "level", summary: "The volume, 0 to 100", number: true, optional: true)]),
    MeshAction(
      "audio.changeVolume", "Changes the output volume.",
      arguments: [Argument(name: "increment", summary: "The change, e.g. -5", number: true)]),
    MeshAction(
      "home.automation", "Runs a Home Assistant scene or script.",
      arguments: [Argument(name: "id", summary: "Its id, e.g. scene_office_on", listedBy: "home.list")]),
    MeshAction(
      "display.brightness", "Sets the display's brightness.",
      arguments: [Argument(name: "level", summary: "The brightness, 0 to 1", number: true)]),
    MeshAction("googleMeet.toggleMute", "Mutes or unmutes the microphone in Google Meet."),
    MeshAction("screen.lock", "Locks the screen."),
    MeshAction(
      "jobs.run", "Runs a job of the jobs setting.",
      arguments: [Argument(name: "name", summary: "The job's name", listedBy: "jobs.list")]),
  ]

  /// The arguments to run the action with, from those of the event: a number where it takes one, the empty
  /// optional ones dropped; nil when one it needs is missing or a number is not one.
  public func actionArguments(_ strings: [String]) -> [ActionArgument]? {
    var result: [ActionArgument] = []
    for (index, argument) in arguments.enumerated() {
      let text = index < strings.count ? strings[index].trimmingCharacters(in: .whitespaces) : ""
      if text.isEmpty {
        if argument.optional {
          continue
        }
        return nil
      }
      if argument.number {
        guard let number = Double(text) else {
          return nil
        }
        result.append(.number(number))
      } else {
        result.append(.string(text))
      }
    }
    return result
  }
}
