import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct PromptBufferFileTests {
  private func terminals(_ states: [String: String]) throws -> [HcCoreTerminal] {
    let entries = states.keys.sorted().map { address in
      #"{"address":"\#(address)","state":"live","status":{"app":"claude-code","state":"\#(states[address] ?? "")"},"#
        + #""name":"\#(address)-name","foreground":{"pid":\#(address.dropFirst()),"argv":["claude"]}}"#
    }
    return try JSONDecoder().decode(
      [HcCoreTerminal].self, from: Data(("[" + entries.joined(separator: ",") + "]").utf8))
  }

  @Test func oneLetterAliasesReachSubmit() {
    #expect(SpaceCLI.commandTree.expand(["a", "p", "s"]) == ["agents", "prompts", "submit"])
    #expect(SpaceCLI.commandTree.expand(["ag", "pm", "sb"]) == ["agents", "prompts", "submit"])
  }

  @Test func keepsTheSubmitWhenIdleMarkOnlyWhileSet() throws {
    var buffer = PromptBuffer()
    let agent = PromptAgent(address: "t1", pid: 1, name: "t1-name")
    buffer.add("go", source: [:], for: agent, at: Date())
    #expect(!(try buffer.yaml()).contains("submitWhenIdle"))
    buffer.groups[0].submitWhenIdle = true
    #expect(try PromptBuffer.parse(buffer.yaml()).groups[0].submitWhenIdle)
    buffer.markSent(group: 0, at: Date())
    #expect(!buffer.groups[0].submitWhenIdle)
  }

  @Test func sendsTheMarkedBuffersOfIdleAgentsOnlyAsOneMessage() throws {
    let space = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
    try FileManager.default.createDirectory(atPath: space, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: space) }
    let file = PromptBufferFile(space: space)
    let idle = PromptAgent(address: "t1", pid: 1, name: "t1-name")
    let busy = PromptAgent(address: "t2", pid: 2, name: "t2-name")
    let unmarked = PromptAgent(address: "t3", pid: 3, name: "t3-name")
    for agent in [idle, busy, unmarked] {
      try file.add("first", for: agent)
      try file.add("second", for: agent)
    }
    try file.submitWhenIdle(true, for: idle)
    try file.submitWhenIdle(true, for: busy)
    var sent: [String] = []
    let result = try PromptBufferFile.submitIdle(
      spaces: [space, space + "/none"], terminals: { try terminals(["t1": "idle", "t2": "working", "t3": "done"]) },
      send: { sent.append("\($0): \($1)") })
    #expect(sent == ["t1: first\n\nsecond"])
    #expect(result.map(\.count) == [2])
    let buffer = try #require(try file.load())
    #expect(buffer.groups.map(\.unsent.count) == [0, 2, 2])
    #expect(buffer.groups.map(\.submitWhenIdle) == [false, true, false])
  }

  @Test func labelsTheAgentsWithUnsentPrompts() throws {
    let space = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
    try FileManager.default.createDirectory(atPath: space, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: space) }
    let file = PromptBufferFile(space: space)
    try file.add("first", for: PromptAgent(address: "t1", pid: 1, name: "t1-name"))
    try file.add("second", for: PromptAgent(address: "t1", pid: 1, name: "t1-name"))
    let json = """
      [{"address":"t1","state":"live","name":"t1-name","foreground":{"pid":1,"argv":["claude"]}},
       {"address":"t2","state":"live","name":"t2-name","labels":{"jm.prompts":"3"}},
       {"address":"t3","state":"live","name":"t3-name"}]
      """
    let terminals = try JSONDecoder().decode([HcCoreTerminal].self, from: Data(json.utf8))
    #expect(PromptBufferFile.countLabels(spaces: [space], terminals: terminals) == ["t1": "2", "t2": ""])
  }
}
