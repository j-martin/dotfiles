import Foundation
import NailgunFoundation
import Testing

@Suite struct NailgunStoreTests {
  @Test func keepsDocumentsByName() throws {
    let temp = try TemporaryDirectory()
    let path = temp.path + "/nailgun.sqlite"
    try NailgunStore(path: path).write("counts", ["a": 1])
    try NailgunStore(path: path).write("counts", ["a": 2, "b": 3])
    #expect(try NailgunStore(path: path).read("counts", as: [String: Int].self) == ["a": 2, "b": 3])
    #expect(try NailgunStore(path: path).read("other", as: [String: Int].self) == nil)
  }

  @Test func onlyTheUsersStoreImportsTheLegacyFiles() throws {
    let temp = try TemporaryDirectory()
    let legacy = temp.path + "/counts.json"
    try Data(#"{"a":1}"#.utf8).write(to: URL(fileURLWithPath: legacy))
    let store = try NailgunStore(path: temp.path + "/nailgun.sqlite")
    #expect(!store.importsLegacy)
    #expect(store.read("counts", as: [String: Int].self, legacy: legacy) == nil)
    #expect(FileManager.default.fileExists(atPath: legacy))
  }

  @Test func runsStatementsWithValues() throws {
    let temp = try TemporaryDirectory()
    let connection = try SQLiteConnection(path: temp.path + "/t.sqlite")
    try connection.script("CREATE TABLE t (name TEXT, size REAL, bytes BLOB, missing TEXT)")
    try connection.transaction {
      try connection.execute(
        "INSERT INTO t VALUES (?, ?, ?, ?)", [.text("a"), .real(1.5), .blob(Data([1, 2])), .null])
    }
    let rows = try connection.query("SELECT name, size, bytes, missing FROM t")
    #expect(rows == [[.text("a"), .real(1.5), .blob(Data([1, 2])), .null]])
    #expect(throws: SQLiteConnection.Failure.self) { try connection.execute("SELECT nope FROM t") }
  }
}
