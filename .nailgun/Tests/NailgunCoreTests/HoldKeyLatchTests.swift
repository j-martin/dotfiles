import Foundation
import Testing

@testable import NailgunCore

@Suite struct HoldKeyLatchTests {
  let start = Date(timeIntervalSince1970: 1000)

  private func at(_ seconds: TimeInterval) -> Date {
    return start.addingTimeInterval(seconds)
  }

  @Test func startsLatchedUntilTheKeyIsPressed() {
    var latch = HoldKeyLatch()
    latch.latch()
    #expect(latch.latched)
    let now = Date()
    #expect(latch.down(at: now) == .resume)
    #expect(latch.up(at: now.addingTimeInterval(0.1)) == .none)
    #expect(!latch.latched)
  }

  @Test func pausesWhileHeld() {
    var latch = HoldKeyLatch()
    #expect(latch.down(at: at(0)) == .pause)
    #expect(latch.up(at: at(2)) == .resume)
  }

  @Test func resumesAShortTapOnceNoSecondOneCame() {
    var latch = HoldKeyLatch()
    #expect(latch.down(at: at(0)) == .pause)
    #expect(latch.up(at: at(0.1)) == .none)
    #expect(latch.tapExpired(at: at(0.6)) == .resume)
  }

  @Test func staysPausedAfterADoubleTapUntilPressedAgain() {
    var latch = HoldKeyLatch()
    #expect(latch.down(at: at(0)) == .pause)
    #expect(latch.up(at: at(0.1)) == .none)
    #expect(latch.down(at: at(0.3)) == .none)
    #expect(latch.tapExpired(at: at(0.5)) == .none)
    #expect(latch.up(at: at(0.4)) == .none)
    #expect(latch.latched)
    #expect(latch.down(at: at(30)) == .resume)
    #expect(latch.up(at: at(30.1)) == .none)
    #expect(latch.tapExpired(at: at(30.5)) == .none)
    #expect(latch.down(at: at(40)) == .pause)
  }

  @Test func escapeEndsADoubleTap() {
    var latch = HoldKeyLatch()
    _ = latch.down(at: at(0))
    _ = latch.up(at: at(0.1))
    _ = latch.down(at: at(0.3))
    _ = latch.up(at: at(0.4))
    #expect(latch.escape() == .resume)
    #expect(!latch.latched)
    #expect(latch.escape() == .none)
  }

  @Test func aSlowSecondTapIsANewHold() {
    var latch = HoldKeyLatch()
    _ = latch.down(at: at(0))
    _ = latch.up(at: at(0.1))
    #expect(latch.tapExpired(at: at(0.6)) == .resume)
    #expect(latch.down(at: at(2)) == .pause)
    #expect(!latch.latched)
  }
}
