import Foundation
import Testing

@testable import NailgunCore

@Suite struct EditorsEmacsTests {
  @Test func encodesTheCaptureURL() {
    let url = EmacsCapture.protocolURL(title: "A & B", url: "https://e.com/?a=1", body: "", template: "w")
    #expect(url == "org-protocol://capture?title=A%20%26%20B&url=https%3A%2F%2Fe.com%2F%3Fa%3D1&body=&template=w")
  }

  @Test func parsesTheBuffer() throws {
    let json =
      #"{"buffer":"a.el","file":"/h/a.el","directory":"/h/","mode":"emacs-lisp-mode","line":12.0,"start":3,"end":4,"heading":null,"region":"x"}"#
    let output = "\"" + Data(json.utf8).base64EncodedString() + "\"\n"
    let buffer = try #require(EmacsBuffer.parse(output: output))
    #expect(buffer.url == "/h/a.el:12")
    #expect(buffer.details == ["emacs-lisp-mode"])
    #expect(buffer.region == "x")
  }

  @Test func usesTheDirectoryWithoutAFileAndShowsTheHeading() throws {
    let json =
      #"{"buffer":"*scratch*","file":null,"directory":"/h/","mode":"org-mode","line":1,"start":1,"end":1,"heading":"Todo","region":null}"#
    let buffer = try #require(EmacsBuffer.parse(output: "\"" + Data(json.utf8).base64EncodedString() + "\""))
    #expect(buffer.url == "/h/")
    #expect(buffer.details == ["* Todo", "org-mode"])
  }

  @Test func rejectsOutputWithoutABuffer() {
    #expect(EmacsBuffer.parse(output: "") == nil)
    #expect(EmacsBuffer.parse(output: "nil") == nil)
  }
}
