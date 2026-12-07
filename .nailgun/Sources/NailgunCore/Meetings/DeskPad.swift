import CoreGraphics
import Foundation

/// Settings of DeskPad, the virtual display shown in a window to share a smaller desktop, under `deskpad` in
/// `nailgun.yaml`; each is on when missing.
public struct DeskPadSettings: Decodable, Equatable, Sendable {
  /// Whether nailgun handles DeskPad at all; off, `meetings.cycle` skips it too.
  public var enabled = true
  /// Whether DeskPad coming to the front focuses the window of its display under the pointer, else its frontmost one,
  /// so the keys go to that app rather than to DeskPad.
  public var focusApp = true
  /// Whether a click on the DeskPad window that brought DeskPad to the front is clicked again on its display, once
  /// its app is focused.
  public var replayClick = true
  /// Whether the pointer leaving the DeskPad display moves just outside the DeskPad window, rather than onto the
  /// screen next to the display in the display arrangement.
  public var confineCursor = true
  /// Whether the pointer brought back from the DeskPad display shows an alert, on the screen it lands on.
  public var alertOnExit = true
  /// Whether an app coming to the front with its window on the DeskPad display raises the DeskPad window above the
  /// others, the app keeping the focus, so what it shows is seen.
  public var raiseOnAppSwitch = true
  /// Order of `meetings.cycle`.
  public var cycle: [MeetingApp] = MeetingApp.allCases

  public init() {}

  enum CodingKeys: String, CodingKey {
    case enabled, focusApp, replayClick, confineCursor, alertOnExit, raiseOnAppSwitch, cycle
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    focusApp = try container.decodeIfPresent(Bool.self, forKey: .focusApp) ?? true
    replayClick = try container.decodeIfPresent(Bool.self, forKey: .replayClick) ?? true
    confineCursor = try container.decodeIfPresent(Bool.self, forKey: .confineCursor) ?? true
    alertOnExit = try container.decodeIfPresent(Bool.self, forKey: .alertOnExit) ?? true
    raiseOnAppSwitch = try container.decodeIfPresent(Bool.self, forKey: .raiseOnAppSwitch) ?? true
    cycle = try container.decodeIfPresent([MeetingApp].self, forKey: .cycle) ?? MeetingApp.allCases
  }
}

/// An app `meetings.cycle` goes through when it holds a meeting, or DeskPad when its window shows.
public enum MeetingApp: String, CaseIterable, Decodable, Sendable {
  case googleMeet, deskpad, zoom, slackHuddle, teams

  public static let deskPadBundleID = "com.stengo.DeskPad"
  public static let slackBundleID = "com.tinyspeck.slackmacgap"
  public static let teamsBundleIDs = ["com.microsoft.teams2", "com.microsoft.teams"]

  /// Returns the meeting app of a window of the app `bundleID` titled `title`, nil when it holds no meeting: a Zoom
  /// meeting or webinar, a Slack huddle, or a Teams meeting or call.
  public static func ofWindow(bundleID: String?, title: String) -> MeetingApp? {
    let title = title.lowercased()
    switch bundleID {
    case ZoomLinks.bundleID?:
      return title.hasPrefix("zoom meeting") || title.hasPrefix("zoom webinar") ? .zoom : nil
    case slackBundleID?:
      return title.contains("huddle") ? .slackHuddle : nil
    case let id? where teamsBundleIDs.contains(id):
      return ["meeting with", "meeting in", "call with", "| meeting", "meet now"].contains(where: title.contains)
        ? .teams : nil
    default:
      return nil
    }
  }

  /// Returns whether `url` is a Google Meet call, e.g. `https://meet.google.com/abc-defg-hij`, not its home page.
  public static func isMeetCall(_ url: String) -> Bool {
    guard GoogleMeetLinks.isMeetURL(url), let path = URLComponents(string: url)?.path else {
      return false
    }
    return path.range(of: #"^/[a-z]{3}-[a-z]{4}-[a-z]{3}"#, options: .regularExpression) != nil
  }
}

/// Picks the meeting app `meetings.cycle` focuses.
public enum MeetingCycle {
  /// Returns the app after `current` among the `open` ones in the order of `cycle`, wrapping around, the first open
  /// one when `current` is not among them, nil when none is open.
  public static func next(cycle: [MeetingApp], open: Set<MeetingApp>, current: MeetingApp?) -> MeetingApp? {
    let candidates = cycle.filter(open.contains)
    guard let current, let index = candidates.firstIndex(of: current) else {
      return candidates.first
    }
    return candidates[(index + 1) % candidates.count]
  }
}

/// Where DeskPad shows its display: its window, in global coordinates with the origin at the top left of the main
/// screen, like `CGWindowListCopyWindowInfo` and `CGDisplayBounds`, and the bounds of the display.
public struct DeskPadGeometry: Equatable, Sendable {
  public var window: CGRect
  public var display: CGRect

  public init(window: CGRect, display: CGRect) {
    self.window = window
    self.display = display
  }

  /// Name of the screen of the DeskPad display.
  public static let screenName = "DeskPad Display"

  /// The part of the window showing the display: the display scaled to fit the window, at its bottom, under the title
  /// bar.
  public var content: CGRect {
    guard display.width > 0, display.height > 0 else {
      return .null
    }
    let scale = min(window.width / display.width, window.height / display.height)
    let size = CGSize(width: display.width * scale, height: display.height * scale)
    return CGRect(x: window.midX - size.width / 2, y: window.maxY - size.height, width: size.width, height: size.height)
  }

  /// Returns the point of the display shown at `point` of the window, nil when the window does not show it there.
  public func toDisplay(_ point: CGPoint) -> CGPoint? {
    let content = self.content
    guard content.contains(point) else {
      return nil
    }
    return CGPoint(
      x: display.minX + (point.x - content.minX) * display.width / content.width,
      y: display.minY + (point.y - content.minY) * display.height / content.height)
  }

  /// Returns where the window shows `point` of the display.
  public func toWindow(_ point: CGPoint) -> CGPoint {
    let content = self.content
    return CGPoint(
      x: content.minX + (point.x - display.minX) * content.width / display.width,
      y: content.minY + (point.y - display.minY) * content.height / display.height)
  }

  /// Returns where to move the pointer that moved by `delta` from `previous`, on the display, to `point`, when it
  /// leaves the display, crossing to another screen or pushing against an edge: just outside the window by `margin`,
  /// on that side, in line with where the window shows it, kept on `screen`, the screen of the window. Nil when the
  /// pointer stays on the display, or was not on it.
  public func exit(from previous: CGPoint, to point: CGPoint, delta: CGVector, screen: CGRect, margin: CGFloat = 8)
    -> CGPoint?
  {
    guard display.contains(previous) else {
      return nil
    }
    let left = point.x < display.minX + 1 && delta.dx < 0
    let right = point.x >= display.maxX - 1 && delta.dx > 0
    let top = point.y < display.minY + 1 && delta.dy < 0
    let bottom = point.y >= display.maxY - 1 && delta.dy > 0
    guard left || right || top || bottom else {
      return nil
    }
    let clamped = CGPoint(
      x: min(max(point.x, display.minX), display.maxX - 1), y: min(max(point.y, display.minY), display.maxY - 1))
    let shown = toWindow(clamped)
    let content = self.content
    let x = left ? content.minX - margin : right ? content.maxX + margin : shown.x
    let y = top ? window.minY - margin : bottom ? content.maxY + margin : shown.y
    return CGPoint(x: min(max(x, screen.minX), screen.maxX - 1), y: min(max(y, screen.minY), screen.maxY - 1))
  }
}
