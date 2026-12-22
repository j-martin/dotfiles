import Foundation
import Testing

@testable import NailgunFoundation

@Suite struct PathsTests {
  @Test func currentDirectoryKeepsTheSymlinksOfPWD() throws {
    let temp = try TemporaryDirectory()
    let repository = try temp.directory("src/repository")
    try temp.directory("spaces/a")
    try temp.link("spaces/a/repository", to: repository)
    let logical = temp.path + "/spaces/a/repository"
    #expect(Paths.currentDirectory(environment: ["PWD": logical], current: repository) == logical)
  }

  @Test func currentDirectoryIgnoresAPWDOfAnotherDirectory() throws {
    let temp = try TemporaryDirectory()
    let repository = try temp.directory("src/repository")
    let other = try temp.directory("src/other")
    #expect(Paths.currentDirectory(environment: ["PWD": other], current: repository) == repository)
    #expect(Paths.currentDirectory(environment: [:], current: repository) == repository)
  }
}
