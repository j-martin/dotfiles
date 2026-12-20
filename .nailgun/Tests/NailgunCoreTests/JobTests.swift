import Foundation
import Testing
import Yams

@testable import NailgunCore

@Suite struct JobTests {
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Edmonton")!
    return calendar
  }

  private func date(_ text: String) -> Date {
    let formatter = DateFormatter()
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    return formatter.date(from: text)!
  }

  private func jobs(_ yaml: String) throws -> [Job] {
    return try YAMLDecoder().decode([Job].self, from: yaml)
  }

  @Test func readsEveryScheduleAndWork() throws {
    let all = try jobs(
      """
      - name: sync
        schedule: "0 7 * * 1-5"
        command: mise run sync
      - name: review
        at: "08:30"
        days: [mon, fri]
        command: claude review
        interactive: true
        confirm: always
      - name: scan
        every: 2h
        action: clipboard.scan
        args: [5]
        confirm: never
      """)
    #expect(all.map(\.name) == ["sync", "review", "scan"])
    #expect(all[0].work == .command("mise run sync", interactive: false))
    #expect(all[0].confirm == .whenBusy)
    #expect(all[1].work == .command("claude review", interactive: true))
    #expect(all[1].schedule.next(after: date("2026-11-28 09:00"), calendar: calendar) == date("2026-11-30 08:30"))
    #expect(all[2].schedule == .every(7_200))
    #expect(all[2].work == .action("clipboard.scan", arguments: [.number(5)]))
  }

  @Test func rejectsAJobWithoutScheduleOrWork() {
    #expect(throws: (any Error).self) { try jobs("- {name: a, command: x}") }
    #expect(throws: (any Error).self) { try jobs("- {name: a, every: 2h}") }
    #expect(throws: (any Error).self) { try jobs("- {name: a, every: often, command: x}") }
  }

  private let job = Job(
    name: "sync", schedule: .cron(try! CronExpression("0 7 * * *")), work: .command("x", interactive: false))

  private func plan(_ job: Job, now: String, locked: Bool = false, busy: Bool = false) -> JobPlan {
    return JobPlanner.plan(
      job, lastRun: date("2026-11-28 06:00"), now: date(now), calendar: calendar, locked: locked, busy: busy)
  }

  @Test func waitsUntilDueAndUnlocked() {
    #expect(plan(job, now: "2026-11-28 06:59") == .wait)
    #expect(plan(job, now: "2026-11-28 07:00", locked: true) == .wait)
  }

  @Test func runsOnTimeAndAsksWhenBusyOrMissed() {
    #expect(plan(job, now: "2026-11-28 07:01") == .run(scheduled: date("2026-11-28 07:00")))
    #expect(plan(job, now: "2026-11-28 07:01", busy: true) == .ask(scheduled: date("2026-11-28 07:00"), missed: false))
    #expect(plan(job, now: "2026-11-28 08:00") == .ask(scheduled: date("2026-11-28 07:00"), missed: true))
  }

  @Test func followsTheConfirmSetting() {
    var always = job
    always.confirm = .always
    #expect(plan(always, now: "2026-11-28 07:00") == .ask(scheduled: date("2026-11-28 07:00"), missed: false))
    var never = job
    never.confirm = .never
    #expect(plan(never, now: "2026-11-28 07:00", busy: true) == .run(scheduled: date("2026-11-28 07:00")))
    #expect(plan(never, now: "2026-11-28 08:00") == .run(scheduled: date("2026-11-28 07:00")))
  }

  @Test func readsIntervals() {
    #expect(JobSchedule.interval("90s") == 90)
    #expect(JobSchedule.interval("1.5h") == 5_400)
    #expect(JobSchedule.interval("2w") == nil)
  }
}
