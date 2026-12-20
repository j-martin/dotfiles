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
    #expect(titles == ["Apps", "Snippets", "Reminders", "Todo", "Sync", "Clipboard", "Dictation", "Utils", "Mesh"])
    #expect(titles.count == NailgunMenu.layout.count)
  }

  @Test func showsTheMeshOnlyWithHosts() {
    #expect(NailgunMenu.layout(meshHosts: true).contains(NailgunMenu.mesh))
    #expect(!NailgunMenu.layout(meshHosts: false).contains(NailgunMenu.mesh))
    #expect(NailgunMenu.layout(meshHosts: false).count == NailgunMenu.layout.count - 1)
  }

  @Test func listsEachActionAndItemOnce() {
    let names = NailgunMenu.actionNames()
    #expect(Set(names).count == names.count)
    let ids = NailgunMenu.itemIds()
    #expect(Set(ids).count == ids.count)
    #expect(ids.contains("dictation.import"))
  }
}
