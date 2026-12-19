import Foundation

/// Cuts a text from its start so its end fits, e.g. a live transcript in a small overlay.
public enum TextTail {
  /// Returns the longest end of `text` that `fits`, starting at a word and after "…" when cut, or "…" alone when no
  /// word fits.
  public static func fitting(_ text: String, fits: (String) -> Bool) -> String {
    if fits(text) {
      return text
    }
    let starts = wordStarts(text)
    var low = 0
    var high = starts.count
    while low < high {
      let middle = (low + high) / 2
      if fits("…" + text[starts[middle]...]) {
        high = middle
      } else {
        low = middle + 1
      }
    }
    return low < starts.count ? "…" + text[starts[low]...] : "…"
  }

  /// The indices after the first where a word starts, the end longest first.
  private static func wordStarts(_ text: String) -> [String.Index] {
    var starts: [String.Index] = []
    var previous: Character?
    for index in text.indices {
      let character = text[index]
      if index != text.startIndex, let previous, previous.isWhitespace, !character.isWhitespace {
        starts.append(index)
      }
      previous = character
    }
    return starts
  }
}
