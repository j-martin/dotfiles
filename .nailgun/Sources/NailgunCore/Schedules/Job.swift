import Foundation

/// When a job runs: a cron expression or a time of some days, in the local time zone, or every interval.
public enum JobSchedule: Equatable, Sendable {
  case cron(CronExpression)
  case every(TimeInterval)

  /// Returns the first run after `date`, the last run for `every`.
  public func next(after date: Date, calendar: Calendar) -> Date? {
    switch self {
    case .cron(let expression):
      return expression.next(after: date, calendar: calendar)
    case .every(let interval):
      return date.addingTimeInterval(interval)
    }
  }

  /// Returns the seconds of an interval like `90s`, `30m`, `2h` or `1d`, nil when it is not one.
  public static func interval(_ text: String) -> TimeInterval? {
    let units: [Character: TimeInterval] = ["s": 1, "m": 60, "h": 3_600, "d": 86_400]
    guard let unit = text.last.flatMap({ units[$0] }), let count = Double(text.dropLast()), count > 0 else {
      return nil
    }
    return count * unit
  }
}

/// A job of the `jobs` setting of `nailgun.yaml`: a shell command, run in the background or in a new Herdr tab when
/// `interactive`, or a nailgun action, on a schedule.
public struct Job: Decodable, Equatable, Sendable {
  /// When to ask before running.
  public enum Confirm: String, Decodable, Equatable, Sendable {
    case always
    /// When the Mac is in use.
    case whenBusy = "when-busy"
    case never
  }

  /// What a job runs.
  public enum Work: Equatable, Sendable {
    case command(String, interactive: Bool)
    case action(String, arguments: [ActionArgument])
  }

  public struct ConfigError: Error, CustomStringConvertible {
    public var description: String
  }

  public var name: String
  public var schedule: JobSchedule
  public var work: Work
  public var confirm: Confirm

  public init(name: String, schedule: JobSchedule, work: Work, confirm: Confirm = .whenBusy) {
    self.name = name
    self.schedule = schedule
    self.work = work
    self.confirm = confirm
  }

  private enum CodingKeys: String, CodingKey {
    case name, schedule, at, days, every, command, interactive, action, args, confirm
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let name = try container.decode(String.self, forKey: .name)
    self.name = name
    confirm = try container.decodeIfPresent(Confirm.self, forKey: .confirm) ?? .whenBusy
    if let cron = try container.decodeIfPresent(String.self, forKey: .schedule) {
      schedule = .cron(try CronExpression(cron))
    } else if let at = try container.decodeIfPresent(String.self, forKey: .at) {
      let parts = at.split(separator: ":").compactMap { Int($0) }
      let names = try container.decodeIfPresent([String].self, forKey: .days) ?? []
      let weekdays = try names.map { dayName -> Int in
        guard let day = CronExpression.weekday(named: dayName) else {
          throw ConfigError(description: "job \(name): unknown day \(dayName)")
        }
        return day
      }
      guard parts.count == 2 else {
        throw ConfigError(description: "job \(name): `at` takes HH:MM, not \(at)")
      }
      schedule = .cron(try CronExpression(hour: parts[0], minute: parts[1], weekdays: Set(weekdays)))
    } else if let every = try container.decodeIfPresent(String.self, forKey: .every) {
      guard let interval = JobSchedule.interval(every) else {
        throw ConfigError(description: "job \(name): `every` takes e.g. 30m or 2h, not \(every)")
      }
      schedule = .every(interval)
    } else {
      throw ConfigError(description: "job \(name) needs a `schedule`, `at` or `every`")
    }
    if let command = try container.decodeIfPresent(String.self, forKey: .command) {
      work = .command(command, interactive: try container.decodeIfPresent(Bool.self, forKey: .interactive) ?? false)
    } else if let action = try container.decodeIfPresent(String.self, forKey: .action) {
      work = .action(action, arguments: try container.decodeIfPresent([ActionArgument].self, forKey: .args) ?? [])
    } else {
      throw ConfigError(description: "job \(name) needs a `command` or an `action`")
    }
  }
}

/// What to do about a job now.
public enum JobPlan: Equatable, Sendable {
  case wait
  case run(scheduled: Date)
  /// Ask first: the run was missed, e.g. while locked or asleep, or the job asks when the Mac is busy.
  case ask(scheduled: Date, missed: Bool)
}

/// The decisions of the jobs.
public enum JobPlanner {
  /// Seconds after its time a run counts as missed.
  public static let missedAfter: TimeInterval = 120

  /// Returns what to do about `job` at `now`, its last run (or start) being `lastRun`: wait until it is due and the Mac
  /// is unlocked, ask about a missed run or when the job asks, else run it. A job that never asks runs a missed run too.
  public static func plan(
    _ job: Job, lastRun: Date, now: Date, calendar: Calendar, locked: Bool, busy: Bool
  ) -> JobPlan {
    guard let scheduled = job.schedule.next(after: lastRun, calendar: calendar), scheduled <= now, !locked else {
      return .wait
    }
    if now.timeIntervalSince(scheduled) > missedAfter, job.confirm != .never {
      return .ask(scheduled: scheduled, missed: true)
    }
    switch job.confirm {
    case .always:
      return .ask(scheduled: scheduled, missed: false)
    case .whenBusy:
      return busy ? .ask(scheduled: scheduled, missed: false) : .run(scheduled: scheduled)
    case .never:
      return .run(scheduled: scheduled)
    }
  }
}
