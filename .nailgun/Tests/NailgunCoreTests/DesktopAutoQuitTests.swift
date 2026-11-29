import Testing

@testable import NailgunCore

@Suite struct DesktopAutoQuitTests {
  private let hour: Double = 60 * 60
  private var warned: AutoQuitApp { AutoQuitApp(bundleId: "warned", ttlSeconds: 2 * hour, warnSeconds: hour) }

  @Test func quitsAfterTheTTLWithoutAWarning() {
    let config = AutoQuitApp(bundleId: "plain", ttlSeconds: 30)
    #expect(AutoQuit.action(config, unusedSeconds: 29) == .none)
    #expect(AutoQuit.action(config, unusedSeconds: 30) == .quit)
  }

  @Test func usesTheDefaultTTLWithoutOne() {
    let config = AutoQuitApp(bundleId: "plain")
    #expect(AutoQuit.action(config, unusedSeconds: AutoQuit.defaultTtlSeconds - 1) == .none)
    #expect(AutoQuit.action(config, unusedSeconds: AutoQuit.defaultTtlSeconds) == .quit)
  }

  @Test func warnsWarnSecondsBeforeTheTTL() {
    #expect(AutoQuit.action(warned, unusedSeconds: hour - 1) == .none)
    #expect(AutoQuit.action(warned, unusedSeconds: hour) == .warn)
  }

  @Test func warnsInsteadOfQuittingWhenTheTTLPassedUnwarned() {
    #expect(AutoQuit.action(warned, unusedSeconds: 5 * hour) == .warn)
  }

  @Test func quitsOnceTheWarningHasBeenOutForWarnSeconds() {
    #expect(AutoQuit.action(warned, unusedSeconds: 2 * hour, sinceWarnedSeconds: hour - 1) == .none)
    #expect(AutoQuit.action(warned, unusedSeconds: 2 * hour, sinceWarnedSeconds: hour) == .quit)
  }

  @Test func waitsUntilAskedToWarnAgainEvenPastTheTTL() {
    #expect(AutoQuit.action(warned, unusedSeconds: 3 * hour, untilAskAgainSeconds: 1) == .none)
    #expect(AutoQuit.action(warned, unusedSeconds: 3 * hour, untilAskAgainSeconds: 0) == .warn)
  }
}
