import Foundation

/// Reads and writes the dictation history and the training manifest under `DictationPaths`. Not thread safe: use it
/// from one serial queue.
public struct DictationStore: Sendable {
  public let paths: DictationPaths

  public init(paths: DictationPaths) {
    self.paths = paths
  }

  /// Returns every dictation, oldest first, none when there is no history yet.
  public func records() throws -> [DictationRecord] {
    guard let content = try? String(contentsOfFile: paths.historyPath, encoding: .utf8) else {
      return []
    }
    return try DictationHistory.parse(content)
  }

  /// Returns the latest dictation, nil when there is none.
  public func last() throws -> DictationRecord? {
    return try records().last
  }

  /// Appends `record` to the history.
  public func append(_ record: DictationRecord) throws {
    try FileManager.default.createDirectory(atPath: paths.dataDir, withIntermediateDirectories: true)
    let line = Data(try DictationHistory.encode(record).utf8)
    guard let handle = FileHandle(forWritingAtPath: paths.historyPath) else {
      try line.write(to: URL(fileURLWithPath: paths.historyPath))
      return
    }
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: line)
  }

  /// Saves `text` as what was said in the dictation of `id`, in the history and in the training manifest; returns
  /// the number of clips in the manifest, nil when there is no such dictation or the text is empty.
  @discardableResult
  public func correct(id: String, text: String) throws -> Int? {
    guard let updated = DictationHistory.correcting(try records(), id: id, text: text),
      let entry = updated.first(where: { $0.id == id })?.manifestEntry
    else {
      return nil
    }
    try DictationHistory.encode(updated).write(toFile: paths.historyPath, atomically: true, encoding: .utf8)
    let existing = (try? String(contentsOfFile: paths.rawManifestPath, encoding: .utf8)) ?? ""
    let entries = DictationManifest.upsert(try DictationManifest.parse(existing), entry)
    try DictationManifest.encode(entries).write(toFile: paths.rawManifestPath, atomically: true, encoding: .utf8)
    return entries.count
  }
}
