import Foundation
import Testing

@testable import NailgunFoundation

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
    }.map { Decision(directory: $0.space.directory, action: $0.action) }
  }

  @Test func followsEachAnswer() throws {
    #expect(
      try decide([one, two, three], answers: [0, 1, 2]) == [
        .init(directory: one.directory, action: .open), .init(directory: two.directory, action: .remove),
        .init(directory: three.directory, action: .skip),
      ])
  }

  @Test func opensEveryRemainingOneWithoutAsking() throws {
    var asked: [String] = []
    let decided = try SpaceArrange.decide([one, two, three]) { space, _ in
      asked.append(space.directory)
      return asked.count == 1 ? 1 : 3
    }
    #expect(decided.map(\.action) == [.remove, .open, .open])
    #expect(asked == [one.directory, two.directory])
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

  @Test func tellsAboutTheSpacesLeftWithoutAHerdrSpaceAndTheFlagsOpeningThem() {
    #expect(SpaceArrange.skippedHint([]) == nil)
    #expect(
      SpaceArrange.skippedHint([one]) == "Left 1 space without a Herdr space (\(one.displayName)): "
        + "space arrange --ask-missing asks about each, --open-missing opens them all")
    let many = (1...4).map { Space(path: "/s/2026120\($0)-x\($0)") }
    #expect(SpaceArrange.skippedHint(many)?.hasPrefix("Left 4 spaces without a Herdr space (x1, x2, x3, …)") == true)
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

@Suite struct SpaceArrangeStrayTests {
  private func target(_ path: String) -> SpacePlan.Target {
    return SpacePlan.Target(path: path, name: (path as NSString).lastPathComponent, herdrSpace: nil)
  }

  private func stray(_ terminal: String, holder: String? = "/s/20261202-two") -> SpacePlan.Stray {
    return SpacePlan.Stray(
      terminal: terminal, program: "zsh", from: SpacePlan.Source(space: "s1", tab: "a", tabName: "1"),
      cwd: holder ?? "/elsewhere", label: target("/s/20261201-one"), holder: holder.map(target))
  }

  private func decide(_ strays: [SpacePlan.Stray], answers: [Int]) throws -> [SpaceArrange.StrayAction] {
    var answers = answers
    return try SpaceArrange.decideStrays(strays) { _, _ in
      guard !answers.isEmpty else {
        throw PromptCancelled("No terminal to ask: stray")
      }
      return answers.removeFirst()
    }.map(\.action)
  }

  @Test func offersToMoveItToTheSpaceHoldingItsDirectoryFirst() {
    #expect(
      SpaceArrange.strayChoices(stray("t1")).map(\.action) == [
        .keepHere, .move, .other(""), .catchall, .archive("/s/20261201-one"), .archive("/s/20261202-two"), .close,
        .keep,
        nil,
      ])
    #expect(
      SpaceArrange.strayChoices(stray("t1", holder: nil)).map(\.action) == [
        .keepHere, .other(""), .catchall, .archive("/s/20261201-one"), .close, .keep, nil,
      ])
  }

  @Test func offersToSendAnIdleShellBackToItsStartDirectoryInItsLabeledSpace() {
    var wandered = stray("t1")
    wandered.startDirectory = "/s/20261201-one/api"
    #expect(SpaceArrange.strayChoices(wandered).first?.action == .sendBack)
    #expect(SpaceArrange.strayChoices(wandered).first?.label == "Send it back: cd to /s/20261201-one/api")
    wandered.program = "claude"
    #expect(SpaceArrange.strayChoices(wandered).first?.action == .keepHere)
    wandered.program = "-zsh"
    wandered.startDirectory = "/elsewhere"
    #expect(SpaceArrange.strayChoices(wandered).first?.action == .keepHere)
  }

  @Test func offersToRestoreAnArchivedLabeledSpaceRatherThanArchivingIt() {
    var orphan = stray("t1")
    orphan.labelArchived = true
    #expect(
      SpaceArrange.strayChoices(orphan).map(\.action) == [
        .restore("/s/20261201-one"), .move, .other(""), .catchall, .archive("/s/20261202-two"), .close, .keep, nil,
      ])
  }

  @Test func followsEachAnswer() throws {
    #expect(
      try decide([stray("t1"), stray("t2"), stray("t3", holder: nil)], answers: [1, 7, 2]) == [
        .move, .keep, .catchall,
      ])
  }

  @Test func movesItToAnotherSpacePickedOrSkipsItWhenNoneIs() throws {
    var picks: [String?] = ["/s/20261203-three", nil]
    let decided = try SpaceArrange.decideStrays(
      [stray("t1"), stray("t2")], pickSpace: { _ in picks.removeFirst() }, ask: { _, _ in 2 })
    #expect(decided.map(\.action) == [.other("/s/20261203-three"), .keep])
  }

  @Test func archivesItsLabeledSpace() throws {
    #expect(try decide([stray("t1")], answers: [4]) == [.archive("/s/20261201-one")])
  }

  @Test func keepsEveryRemainingOneWithoutAsking() throws {
    var asked: [String] = []
    let decided = try SpaceArrange.decideStrays([stray("t1"), stray("t2"), stray("t3")]) { stray, _ in
      asked.append(stray.terminal)
      return asked.count == 1 ? 3 : 8
    }
    #expect(decided.map(\.action) == [.catchall, .keep, .keep])
    #expect(asked == ["t1", "t2"])
  }

  @Test func keepsTheRestWithNoTerminalToAsk() throws {
    #expect(try decide([stray("t1"), stray("t2")], answers: [1]) == [.move, .keep])
    #expect(try decide([stray("t1"), stray("t2")], answers: []) == [.keep, .keep])
  }

  @Test func countsTheOnesLeftToAskAbout() throws {
    var lefts: [Int] = []
    _ = try SpaceArrange.decideStrays([stray("t1"), stray("t2")]) { _, left in
      lefts.append(left)
      return 1
    }
    #expect(lefts == [2, 1])
  }

  @Test func namesTheTerminalItsDirectoriesAndItsLabel() {
    #expect(
      SpaceArrange.strayTitle(stray("t1", holder: nil), left: 2)
        == "zsh t1 (tab 1) of 20261201-one: now in /elsewhere (in no space) (2 to go)")
    var archived = stray("t1")
    archived.startDirectory = "/s/20261201-one/api"
    archived.labelArchived = true
    #expect(
      SpaceArrange.strayTitle(archived, left: 1)
        == "zsh t1 (tab 1) of 20261201-one (archived): started in /s/20261201-one/api, now in /s/20261202-two "
        + "(20261202-two)")
  }

  @Test func showsTheLastLinesOfTheScreenWithoutTrailingBlankOnes() {
    #expect(SpaceArrange.tail("a\nb\nc\n\n  \n", lines: 2) == "b\nc")
  }

  @Test func dropsTheStraysFromThePlannedMoves() {
    let source = SpacePlan.Source(space: "s1", tab: "a", tabName: "a")
    let moves = [
      SpacePlan.Move(from: source, terminals: ["t1", "t2"], whole: true, to: target("/s/one")),
      SpacePlan.Move(from: source, terminals: ["t3"], whole: false, to: target("/s/two")),
    ]
    let kept = SpaceArrange.moves(moves, without: ["t1", "t3"])
    #expect(kept.map(\.terminals) == [["t2"]])
    #expect(kept.first?.whole == false)
  }
}

private struct Decision: Equatable {
  var directory: String
  var action: SpaceArrange.MissingAction
}
