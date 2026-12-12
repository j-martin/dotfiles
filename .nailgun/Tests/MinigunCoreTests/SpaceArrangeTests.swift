import Foundation
import Testing

@testable import MinigunCore

@Suite struct SpaceArrangeDecideTests {
  let one = Space(path: "/s/20261201-one")
  let two = Space(path: "/s/20261202-two")
  let three = Space(path: "/s/20261203-three")
  let catchall = Space(path: "/s/catchall")

  private func decide(_ missing: [Space], answers: [Int]) throws -> [Decision] {
    var answers = answers
    return try SpaceArrange.decide(missing) { _, _ in
      guard !answers.isEmpty else {
        throw PromptCancelled("no answer left")
      }
      return answers.removeFirst()
    }.map { Decision(folder: $0.space.folder, action: $0.action) }
  }

  @Test func followsEachAnswer() throws {
    #expect(
      try decide([one, two, three], answers: [0, 1, 2]) == [
        .init(folder: one.folder, action: .open), .init(folder: two.folder, action: .remove),
        .init(folder: three.folder, action: .skip),
      ])
  }

  @Test func opensEveryRemainingOneWithoutAsking() throws {
    var asked: [String] = []
    let decided = try SpaceArrange.decide([one, two, three]) { space, _ in
      asked.append(space.folder)
      return asked.count == 1 ? 1 : 3
    }
    #expect(decided.map(\.action) == [.remove, .open, .open])
    #expect(asked == [one.folder, two.folder])
  }

  @Test func skipsEveryRemainingOne() throws {
    #expect(try decide([one, two, three], answers: [4]).map(\.action) == [.skip, .skip, .skip])
  }

  @Test func skipsTheRestOnceCancelled() throws {
    #expect(try decide([one, two, three], answers: [0]).map(\.action) == [.open, .skip, .skip])
  }

  @Test func offersToResumeTheLastSessionsSecondWhenThereAreSome() {
    let choices = SpaceArrange.choices(resumable: 2)
    #expect(choices.map(\.label)[1] == "Open it and resume its 2 last sessions")
    #expect(choices.map(\.index) == [0, SpaceArrange.resumeChoice, 1, 2, 3, 4])
    #expect(SpaceArrange.choices(resumable: 0).map(\.label) == SpaceArrange.missingChoices)
  }

  @Test func opensAndResumesWhenAsked() throws {
    #expect(
      try decide([one, two], answers: [SpaceArrange.resumeChoice, 0]).map(\.action) == [.openResuming, .open])
  }

  @Test func opensAnUndatedSpaceWithoutAsking() throws {
    var lefts: [Int] = []
    let decided = try SpaceArrange.decide([catchall, one, two]) { _, left in
      lefts.append(left)
      return 2
    }
    #expect(decided.map(\.action) == [.open, .skip, .skip])
    #expect(lefts == [2, 1])
  }
}

private struct Decision: Equatable {
  var folder: String
  var action: SpaceArrange.MissingAction
}
