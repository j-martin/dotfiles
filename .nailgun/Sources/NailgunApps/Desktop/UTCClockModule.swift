import AppKit
import NailgunCore
import NailgunKit

/// Shows the UTC time in the menu bar, updated on the minute, unless the `menuBarUTCClock` setting is false.
package final class UTCClockModule: Module {
  package static let name = "utc-clock"
  private let context: ModuleContext
  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  private var timer: Timer?

  package init(context: ModuleContext) {
    self.context = context
    item.autosaveName = "nailgun-utc-clock"
    item.button?.font = NSFont.monospacedDigitSystemFont(ofSize: 0, weight: .regular)
    item.button?.toolTip = "UTC time"
  }

  package func start() {
    tick()
  }

  private func tick() {
    let now = Date()
    item.isVisible = context.settings.value("menuBarUTCClock", as: Bool.self) ?? true
    item.button?.title = UTCClock.title(for: now)
    timer?.invalidate()
    let timer = Timer(timeInterval: UTCClock.secondsToNextMinute(from: now), repeats: false) { [weak self] _ in
      self?.tick()
    }
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }
}
