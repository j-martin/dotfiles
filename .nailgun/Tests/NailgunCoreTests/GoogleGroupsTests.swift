import Testing

@testable import NailgunCore

@Suite struct GoogleGroupsTests {
  @Test func readsAWorkspaceGroup() {
    #expect(
      GoogleGroups.email(fromURL: "https://groups.google.com/a/example.com/g/team-x/c/abc123") == "team-x@example.com")
    #expect(GoogleGroups.email(fromURL: "https://groups.google.com/a/example.com/g/team-x") == "team-x@example.com")
  }

  @Test func readsAPublicGroup() {
    #expect(
      GoogleGroups.email(fromURL: "https://groups.google.com/g/golang-nuts?pli=1") == "golang-nuts@googlegroups.com")
  }

  @Test func ignoresOtherPages() {
    #expect(GoogleGroups.email(fromURL: "https://groups.google.com/my-groups") == nil)
    #expect(GoogleGroups.email(fromURL: "https://github.com/a/b") == nil)
  }

  @Test func recordsAGroupAsAnEmailClip() {
    #expect(ClipboardEntry(text: "team-x@example.com", date: .distantPast).kind == .email)
  }
}
