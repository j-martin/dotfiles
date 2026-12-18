import Foundation
import Testing

@testable import MinigunCore

@Suite struct PathsTests {
  @Test func currentDirectoryKeepsTheSymlinksOfPWD() throws {
    let temp = try TemporaryFolder()
    let repository = try temp.folder("src/repository")
    try temp.folder("spaces/a")
    try temp.link("spaces/a/repository", to: repository)
    let logical = temp.path + "/spaces/a/repository"
    #expect(Paths.currentDirectory(environment: ["PWD": logical], current: repository) == logical)
  }

  @Test func currentDirectoryIgnoresAPWDOfAnotherFolder() throws {
    let temp = try TemporaryFolder()
    let repository = try temp.folder("src/repository")
    let other = try temp.folder("src/other")
    #expect(Paths.currentDirectory(environment: ["PWD": other], current: repository) == repository)
    #expect(Paths.currentDirectory(environment: [:], current: repository) == repository)
  }
}
