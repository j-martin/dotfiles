import Foundation

/// The parts of a shared private file each machine keeps to itself (`mesh private`), marked by comments: the line after
/// `mesh-private: skip-next`, the lines between `mesh-private: skip-begin` and `mesh-private: skip-end`.
public enum PrivateFileMerge {
  public static let skipNext = "mesh-private: skip-next"
  public static let skipBegin = "mesh-private: skip-begin"
  public static let skipEnd = "mesh-private: skip-end"

  /// Whether `text` marks parts to keep to each machine.
  public static func hasMarkers(_ text: String) -> Bool {
    return text.contains(skipNext) || text.contains(skipBegin)
  }

  /// The ranges of the lines each machine keeps, in order, the marker lines left out; a block without its end runs to
  /// the end of the file.
  public static func regions(_ lines: [String]) -> [Range<Int>] {
    var regions: [Range<Int>] = []
    var index = 0
    while index < lines.count {
      let line = lines[index]
      if line.contains(skipNext) {
        let end = min(index + 2, lines.count)
        regions.append((index + 1)..<end)
        index = end
      } else if line.contains(skipBegin) {
        let end = lines[(index + 1)...].firstIndex { $0.contains(skipEnd) } ?? lines.count
        regions.append((index + 1)..<end)
        index = end
      } else {
        index += 1
      }
    }
    return regions
  }

  /// Returns `source` to write over `destination`: its parts kept to each machine replaced by those of `destination`,
  /// in order; a part `destination` lacks keeps what `source` has, the first copy seeding it.
  public static func merge(source: String, destination: String) -> String {
    let sourceLines = source.components(separatedBy: "\n")
    let destinationLines = destination.components(separatedBy: "\n")
    let kept = regions(destinationLines).map { Array(destinationLines[$0]) }
    var merged: [String] = []
    var next = 0
    for (index, region) in regions(sourceLines).enumerated() {
      merged += sourceLines[next..<region.lowerBound]
      merged += index < kept.count ? kept[index] : Array(sourceLines[region])
      next = region.upperBound
    }
    merged += sourceLines[next...]
    return merged.joined(separator: "\n")
  }
}
