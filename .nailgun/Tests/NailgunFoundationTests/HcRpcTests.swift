import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct HcRpcTests {
  private let listed = """
    {"id":1,"jsonrpc":"2.0","result":{"hidden_finished":0,"machines":[],"terminals":[
    {"address":"t1","argv":["/bin/zsh","-l"],"created_ms":10,"cwd":"/a","foreground":{"argv":["/bin/zsh","-l"],
    "cwd":"/a/b","name":"zsh","pid":4},"labels":{"where":"infra / t1"},"parent":null,"pid":4,"state":"live",
    "status":null},
    {"address":"t2","argv":["claude"],"created_ms":20,"cwd":"/c","foreground":{"argv":["claude"],"cwd":"/c",
    "name":"2.1.337","pid":5},"labels":{"jm.space":"/s"},"parent":"t1","pid":5,"state":"live",
    "status":{"app":"claude-code","msg":"Reading","state":"working"}}]}}
    """

  @Test func requestIsOneJsonRpcLine() throws {
    let line = try HcRpc.request("terminal.get", params: ["terminal": "t1"])
    let object = try JSONSerialization.jsonObject(with: line.dropLast()) as? [String: Any]
    #expect(line.last == UInt8(ascii: "\n"))
    #expect(object?["method"] as? String == "terminal.get")
    #expect((object?["params"] as? [String: String])?["terminal"] == "t1")
  }

  @Test func listGivesTheHcLsRows() throws {
    let list = try HcRpc.result(HcCoreList.self, of: Data(listed.utf8))
    #expect(
      list.terminals.map(\.terminal) == [
        HcTerminal(address: "t1", agent: "zsh", cwd: "/a", location: "infra / t1"),
        HcTerminal(address: "t2", agent: "claude-code", cwd: "/c", parent: "t1", status: "working"),
      ])
  }

  @Test func listGivesTheHcGetDetails() throws {
    let list = try HcRpc.result(HcCoreList.self, of: Data(listed.utf8))
    #expect(list.terminals[0].details.liveCwd == "/a/b")
    #expect(list.terminals[1].details.createdMs == 20)
    #expect(list.terminals[1].details.labels?["jm.space"] == "/s")
  }

  @Test func programWithoutStatusIsTheOneItStarted() throws {
    let line = """
      {"result":{"address":"t3","foreground":{"argv":["/usr/local/bin/claude"],"cwd":"/","name":"2.1.337","pid":1},
      "state":"live"}}
      """
    #expect(try HcRpc.result(HcCoreTerminal.self, of: Data(line.utf8)).terminal.agent == "claude")
  }

  @Test func errorThrows() {
    let line = #"{"error":{"code":-32000,"data":{"kind":"not_found"},"message":"not_found"},"id":1}"#
    #expect(throws: HcRpc.Failure(message: "not_found")) {
      try HcRpc.result(HcCoreTerminal.self, of: Data(line.utf8))
    }
  }

  @Test func socketPathFollowsTheSessionAndStateHome() {
    #expect(
      HcRpc.socketPath(session: nil, stateHome: nil, home: "/h") == "/h/.local/state/herdr-core/default/default.sock")
    #expect(HcRpc.socketPath(session: "work", stateHome: "/st", home: "/h") == "/st/herdr-core/work/work.sock")
  }
}
