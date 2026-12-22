import Foundation

/// What `space cd`'s Files tab shows under the list: a file's content, a directory's entries.
extension SpaceCd {
  /// How much of a file the details show.
  static let previewBytes = 64 * 1024
  /// How many lines of a file the details show.
  static let previewLines = 200

  /// Returns the details of the rows `files` of the Files tab, each read once shown, on a background queue.
  public static func fileDetails(_ files: [Go]) -> PickerDetails {
    let box = FileDetailsBox()
    let details = PickerDetails(files.map { _ in PickerDetails.Entry(updating: true) }) { index in
      DispatchQueue.global(qos: .userInitiated).async {
        box.details?.set(index, text: preview(of: files[index]))
      }
    }
    box.details = details
    return details
  }

  /// Holds the details their own requests fill, set once they exist.
  private final class FileDetailsBox: @unchecked Sendable {
    weak var details: PickerDetails?
  }

  /// Returns the preview of `go`: the entries of a directory, the content of a file; nothing for the other rows.
  public static func preview(of go: Go) -> String {
    switch go {
    case .cd(let path), .show(let path):
      return directoryPreview(path)
    case .open(let path):
      return filePreview(path)
    case .focus, .resume:
      return ""
    }
  }

  /// Returns the entries of the directory at `path`, hidden ones included, a directory ending with `/`, in name order.
  public static func directoryPreview(_ path: String) -> String {
    let manager = FileManager.default
    guard let names = try? manager.contentsOfDirectory(atPath: path) else {
      return "Could not list \(Paths.abbreviate(path))"
    }
    guard !names.isEmpty else {
      return "(empty directory)"
    }
    return names.sorted().map { name in
      var isDirectory: ObjCBool = false
      manager.fileExists(atPath: path + "/" + name, isDirectory: &isDirectory)
      return isDirectory.boolValue ? name + "/" : name
    }.joined(separator: "\n")
  }

  /// Returns the first `previewLines` lines of the file at `path`, read up to `previewBytes`; its size alone when it
  /// is binary (it holds a NUL byte, or is not UTF-8).
  public static func filePreview(_ path: String) -> String {
    guard let handle = FileHandle(forReadingAtPath: path) else {
      return "Could not read \(Paths.abbreviate(path))"
    }
    defer { try? handle.close() }
    let data = (try? handle.read(upToCount: previewBytes)) ?? Data()
    let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? data.count
    guard !data.isEmpty else {
      return "(empty file)"
    }
    guard !data.contains(0), let text = String(data: data, encoding: .utf8) ?? truncatedUTF8(data) else {
      return "Binary file, \(size) bytes"
    }
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    let shown = lines.prefix(previewLines).joined(separator: "\n")
    let cut = lines.count > previewLines || data.count < size
    return cut ? shown + "\n…" : shown
  }

  /// Returns `data` as UTF-8 when only its last character was cut by the read, else nil.
  private static func truncatedUTF8(_ data: Data) -> String? {
    for drop in 1...3 where data.count > drop {
      if let text = String(data: data.dropLast(drop), encoding: .utf8) {
        return text
      }
    }
    return nil
  }
}
