import Testing

@testable import NailgunCore

@Suite struct EmacsServerTests {
  @Test func quotesAndUnquotesArguments() {
    let sexp = "(message \"a & b\")\n-x"
    #expect(EmacsServer.quote(sexp) == "(message&_\"a&_&&&_b\")&n-x")
    #expect(EmacsServer.quote("-file") == "&-file")
    #expect(EmacsServer.unquote(Substring(EmacsServer.quote(sexp))) == sexp)
  }

  @Test func buildsTheRequests() {
    #expect(EmacsServer.evalRequest("(+ 1 2)", wait: true) == "-current-frame -eval (+&_1&_2) \n")
    #expect(EmacsServer.evalRequest("(a)", wait: false) == "-current-frame -nowait -eval (a) \n")
    #expect(
      EmacsServer.visitRequest("org-protocol://capture?a b")
        == "-current-frame -nowait -file org-protocol://capture?a&_b \n")
  }

  @Test func readsTheValueOrTheError() {
    #expect(EmacsServer.answer("-emacs-pid 42\n-print 3&n\n") == .value("3"))
    #expect(EmacsServer.answer("-emacs-pid 42\n-print \"a&_b\n-print-nonl c\"&n\n") == .value("\"a bc\""))
    #expect(EmacsServer.answer("-emacs-pid 42\n-error void&_function\n") == .error("void function"))
    #expect(EmacsServer.answer("-emacs-pid 42\n") == .value(""))
  }

  @Test func findsTheServerSocket() {
    #expect(EmacsServer.socketPath(temporaryDirectory: "/var/T/", uid: 501) == "/var/T/emacs501/server")
  }
}
