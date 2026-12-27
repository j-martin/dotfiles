import Foundation
import Testing

@testable import NailgunFoundation

@Suite(.serialized) struct OutputFormatTests {
  @Test func turnsJSONIntoYAMLKeepingTheTypesOfItsValues() throws {
    let json = #"{"b":true,"a":"true","c":"123","d":1.5,"g":42,"e":[{"x":"hi: there","y":null}],"f":"two\nlines"}"#
    let yaml = try OutputFormat.yaml(fromJSON: json)
    #expect(
      yaml == """
        a: "true"
        b: true
        c: "123"
        d: 1.5
        e:
        - x: 'hi: there'
          y: null
        f: |-
          two
          lines
        g: 42
        """)
  }

  @Test func turnsEachJSONLineIntoADocument() throws {
    #expect(try OutputFormat.yaml(fromJSON: "{\"a\":1}\n{\"a\":2}\n") == "a: 1\n---\na: 2")
  }

  @Test func readsTheFormatAsJSONForTheCommand() throws {
    #expect(try OutputFormat.extract(["list", "--format", "yaml"]) == ["list", "--json"])
    #expect(OutputFormat.current == .yaml)
    #expect(try OutputFormat.extract(["list", "--format=json", "--json"]) == ["list", "--json"])
    #expect(OutputFormat.current == .json)
    #expect(try OutputFormat.extract(["send", "--format", "json", "--", "text"]) == ["send", "--json", "--", "text"])
    #expect(throws: OutputFormat.Failure.self) { try OutputFormat.extract(["list", "--format", "xml"]) }
    #expect(try OutputFormat.extract(["list"]) == ["list"])
  }
}
