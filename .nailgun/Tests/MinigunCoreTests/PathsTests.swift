import Foundation
import Testing

@testable import MinigunCore

@Suite struct PathsTests {
  @Test func currentDirectoryKeepsTheSymlinksOfPWD() throws {
    let temp = try TemporaryFolder()
    let repo = try temp.folder("src/repo")
    try temp.folder("spaces/a")
    try temp.link("spaces/a/repo", to: repo)
    let logical = temp.path + "/spaces/a/repo"
    #expect(Paths.currentDirectory(environment: ["PWD": logical], current: repo) == logical)
  }

  @Test func currentDirectoryIgnoresAPWDOfAnotherFolder() throws {
    let temp = try TemporaryFolder()
    let repo = try temp.folder("src/repo")
    let other = try temp.folder("src/other")
    #expect(Paths.currentDirectory(environment: ["PWD": other], current: repo) == repo)
    #expect(Paths.currentDirectory(environment: [:], current: repo) == repo)
  }
}
