import Testing

@testable import NailgunCore

@Suite struct ShortcutVersionTests {
  @Test func tellsTheOtherVersionsOfAShortcut() {
    let name = "Nailgun Reminders"
    #expect(ShortcutVersion.isOtherVersion("Nailgun Reminders", of: name, version: "3f2a9c"))
    #expect(ShortcutVersion.isOtherVersion("Nailgun Reminders 2", of: name, version: "3f2a9c"))
    #expect(ShortcutVersion.isOtherVersion("Nailgun Reminders 0a1b2c", of: name, version: "3f2a9c"))
    #expect(!ShortcutVersion.isOtherVersion("Nailgun Reminders 3f2a9c", of: name, version: "3f2a9c"))
    #expect(!ShortcutVersion.isOtherVersion("Nailgun Reminders Old", of: name, version: "3f2a9c"))
    #expect(!ShortcutVersion.isOtherVersion("Nailgun Tags", of: name, version: "3f2a9c"))
  }
}
