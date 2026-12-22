import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct SpaceCdFilesTests {
  private func directory() throws -> String {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
    try FileManager.default.createDirectory(atPath: path + "/src", withIntermediateDirectories: true)
    try "hello\nworld".write(toFile: path + "/README.md", atomically: true, encoding: .utf8)
    try "secret".write(toFile: path + "/.env", atomically: true, encoding: .utf8)
    return path
  }

  @Test func aDirectoryListsItsEntriesHiddenOnesIncluded() throws {
    let path = try directory()
    #expect(SpaceCd.preview(of: .cd(path)) == ".env\nREADME.md\nsrc/")
    #expect(SpaceCd.preview(of: .show(path + "/src")) == "(empty directory)")
  }

  @Test func aFileShowsItsContent() throws {
    let path = try directory()
    #expect(SpaceCd.preview(of: .open(path + "/README.md")) == "hello\nworld")
  }

  @Test func aLongFileIsCut() throws {
    let path = try directory() + "/long.txt"
    try (1...300).map(String.init).joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    let lines = SpaceCd.filePreview(path).split(separator: "\n")
    #expect(lines.count == SpaceCd.previewLines + 1)
    #expect(lines.last == "…")
  }

  @Test func aBinaryFileShowsItsSize() throws {
    let path = try directory() + "/blob"
    try Data([0x89, 0x50, 0x00, 0x01]).write(to: URL(fileURLWithPath: path))
    #expect(SpaceCd.filePreview(path) == "Binary file, 4 bytes")
  }

  @Test(.enabled(if: Shell.which("bat") != nil)) func aColoredFileIsHighlightedAfterItsSyntaxKeepingItsText() throws {
    let path = try directory() + "/main.swift"
    try "let answer = 42\nprint(answer)".write(toFile: path, atomically: true, encoding: .utf8)
    let preview = SpaceCd.filePreview(path, colored: true)
    #expect(preview.contains("\u{1B}["))
    #expect(ANSI.strip(preview) == "let answer = 42\nprint(answer)")
  }
}
