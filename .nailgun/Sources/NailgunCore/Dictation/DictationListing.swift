import Foundation

/// `nailgun dictation list`: every dictation, the corrected ones being the training data, and the space they take.
public enum DictationListing {
  public static let usage = """
    Usage: nailgun dictation list (ls) [--training] [--output|-o json|yaml]

    List the dictations, oldest first: when, how long, the size of the clip (– when not kept: only
    the training data and the latest dictation keep theirs), whether it is training data (✓, what
    was said saved with its clip, from the ⇥ editor or Correct Last Dictation…) and what was said,
    else heard.
    Then the totals and the size of the database on disk. Dictations… in the menu bar picks one to
    correct.

    Options:
      --training                 Only the training data, the corrected dictations
      --json                     Print the dictations and the totals as JSON
      --help                     Show this help
    """

  /// Options of `nailgun dictation list`.
  public struct Options: Equatable, Sendable {
    public var training = false
    public var json = false
    public var showHelp = false

    public init(training: Bool = false, json: Bool = false, showHelp: Bool = false) {
      self.training = training
      self.json = json
      self.showHelp = showHelp
    }
  }

  /// Parses the arguments after `list`.
  public static func parse(_ arguments: [String]) throws -> Options {
    var options = Options()
    for argument in arguments {
      switch argument {
      case "--training":
        options.training = true
      case "--json":
        options.json = true
      case "--help", "-h", "help":
        options.showHelp = true
      default:
        throw DictationCLI.Failure.unknownOption(argument)
      }
    }
    return options
  }

  /// Totals of the listed dictations.
  public struct Totals: Equatable, Sendable, Encodable {
    public var dictations: Int
    public var seconds: Double
    public var audioBytes: Int
    public var training: Int
    public var trainingSeconds: Double
    public var trainingAudioBytes: Int
    public var databaseBytes: Int64

    /// Returns the totals of `rows`, in a database of `databaseBytes`.
    public init(_ rows: [DictationDatabase.Listed], databaseBytes: Int64) {
      let corrected = rows.filter(\.isTraining)
      dictations = rows.count
      seconds = rows.reduce(0) { $0 + $1.record.duration }
      audioBytes = rows.reduce(0) { $0 + $1.audioBytes }
      training = corrected.count
      trainingSeconds = corrected.reduce(0) { $0 + $1.record.duration }
      trainingAudioBytes = corrected.reduce(0) { $0 + $1.audioBytes }
      self.databaseBytes = databaseBytes
    }
  }

  /// Returns the table of `rows`, then the totals, their times in `timeZone`.
  public static func render(
    _ rows: [DictationDatabase.Listed], totals: Totals, databasePath: String, timeZone: TimeZone = .current
  ) -> String {
    var lines: [String] = []
    if !rows.isEmpty {
      lines.append(
        pad("When", 16) + "  " + pad("Length", 8, left: true) + "  " + pad("Audio", 8, left: true) + "  ✓  Text")
    }
    for row in rows {
      let record = row.record
      let said = record.correctedText ?? record.rawText
      lines.append(
        pad(time(record.createdAt, timeZone: timeZone), 16) + "  " + pad(duration(record.duration), 8, left: true)
          + "  " + pad(row.hasAudio ? bytes(Int64(row.audioBytes)) : "–", 8, left: true) + "  "
          + (row.isTraining ? "✓" : " ") + "  " + said)
      if let corrected = record.correctedText, corrected != record.rawText {
        lines.append(String(repeating: " ", count: 41) + "heard: " + record.rawText)
      }
    }
    if !rows.isEmpty {
      lines.append("")
    }
    lines.append(
      "\(totals.dictations) dictations, \(duration(totals.seconds)) of audio in \(bytes(Int64(totals.audioBytes)))")
    lines.append(
      "\(totals.training) for training: \(duration(totals.trainingSeconds)) in "
        + bytes(Int64(totals.trainingAudioBytes)))
    lines.append("Database: \(bytes(totals.databaseBytes)) at \(databasePath)")
    return lines.joined(separator: "\n")
  }

  /// Returns `rows` and their totals as pretty JSON.
  public static func json(_ rows: [DictationDatabase.Listed], totals: Totals) throws -> String {
    struct Row: Encodable {
      var id, createdAt, rawText, pastedText, audioFormat: String
      var correctedText, app: String?
      var duration: Double
      var audioBytes: Int
      var training: Bool
    }
    struct Document: Encodable {
      var dictations: [Row]
      var totals: Totals
    }
    let document = Document(
      dictations: rows.map { row in
        let record = row.record
        return Row(
          id: record.id, createdAt: record.createdAt, rawText: record.rawText, pastedText: record.pastedText,
          audioFormat: record.audioFormat, correctedText: record.correctedText, app: record.app,
          duration: record.duration, audioBytes: row.audioBytes, training: row.isTraining)
      }, totals: totals)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return String(decoding: try encoder.encode(document), as: UTF8.self)
  }

  /// Returns `seconds` as `9.7 s`, `5 min 15 s` or `1 h 5 min`.
  public static func duration(_ seconds: Double) -> String {
    if seconds < 60 {
      return String(format: "%.1f s", seconds)
    }
    let whole = Int(seconds.rounded())
    if whole < 3600 {
      return "\(whole / 60) min \(whole % 60) s"
    }
    return "\(whole / 3600) h \(whole % 3600 / 60) min"
  }

  /// Returns `count` bytes as `108 KB` or `3.2 MB`.
  public static func bytes(_ count: Int64) -> String {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    return formatter.string(fromByteCount: count)
  }

  /// Returns the ISO 8601 `timestamp` as `2026-12-19 15:22` in `timeZone`, as is when it is not one.
  public static func time(_ timestamp: String, timeZone: TimeZone) -> String {
    guard let date = ISO8601DateFormatter().date(from: timestamp) else {
      return timestamp
    }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = timeZone
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    return formatter.string(from: date)
  }

  private static func pad(_ text: String, _ width: Int, left: Bool = false) -> String {
    let padding = String(repeating: " ", count: max(0, width - text.count))
    return left ? padding + text : text + padding
  }
}
