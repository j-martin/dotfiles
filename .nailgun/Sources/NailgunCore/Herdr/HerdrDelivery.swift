import Foundation

/// How a prompt reaches an agent, a row of the second picker of `herdr.sendFileReference` (hyper+shift+i).
public enum HerdrDelivery: Int, Sendable {
  case paste, send, buffer, pasteBuffer, sendBuffer, emacs, emacsQuoted

  /// Returns `rows` in the order the picker shows them: once a prompt is `typed`, sending it with Enter comes before
  /// pasting it, so ⏎ sends what was typed; else they keep their order.
  public static func ordered(_ rows: [HerdrDelivery], typed: Bool) -> [HerdrDelivery] {
    guard typed, let paste = rows.firstIndex(of: .paste), let send = rows.firstIndex(of: .send), paste < send else {
      return rows
    }
    var ordered = rows
    ordered.remove(at: send)
    ordered.insert(.send, at: paste)
    return ordered
  }
}
