import NailgunCore
import Testing

struct NailgunMenuTests {
  @Test func hasASubmenuPerCLIGroupInItsOrder() {
    let titles = NailgunMenu.layout.compactMap { entry -> String? in
      if case .submenu(let title, _) = entry {
        return title
      }
      return nil
    }
    #expect(titles == ["Apps", "Snippets", "Reminders", "Todo", "Sync", "Clipboard", "Dictation", "Utils"])
    #expect(titles.count == NailgunMenu.layout.count)
  }

  @Test func showsTheMeshInTheDaemonMenuOnlyWithHosts() {
    #expect(NailgunMenu.daemonEntries(meshHosts: true) == [.separator, NailgunMenu.mesh])
    #expect(NailgunMenu.daemonEntries(meshHosts: false).isEmpty)
    #expect(!NailgunMenu.layout.contains(NailgunMenu.mesh))
  }

  @Test func listsEachActionAndItemOnce() {
    let names = NailgunMenu.actionNames()
    #expect(Set(names).count == names.count)
    let ids = NailgunMenu.itemIds()
    #expect(Set(ids).count == ids.count)
    #expect(ids.contains("dictation.import"))
  }
}
