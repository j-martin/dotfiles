import Foundation

/// The org-protocol capture URL and the buffer context of Emacs.
public enum EmacsCapture {
  private static let unreserved = CharacterSet(
    charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

  /// Returns `value` percent-encoded for a query.
  public static func encodeForQuery(_ value: String) -> String {
    return value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
  }

  /// Returns the `org-protocol://capture` URL of a link and its selected text, with the capture `template` key.
  public static func protocolURL(title: String, url: String, body: String, template: String? = nil) -> String {
    var result =
      "org-protocol://capture?title=\(encodeForQuery(title))&url=\(encodeForQuery(url))&body=\(encodeForQuery(body))"
    if let template {
      result += "&template=" + template
    }
    return result
  }
}

/// The current buffer of Emacs, as printed by the eval of `EmacsBuffer.sexp` through the Emacs server.
public struct EmacsBuffer: Equatable, Sendable, Decodable {
  public var buffer: String
  public var file: String?
  public var directory: String?
  public var mode: String
  public var line: Double?
  public var start: Double?
  public var end: Double?
  public var heading: String?
  public var region: String?

  /// The expression returning the buffer as base64 encoded JSON. Single quotes are avoided so it can be single quoted
  /// for a shell.
  public static let sexp = """
    (with-current-buffer (window-buffer (selected-window))
      (base64-encode-string
       (encode-coding-string
        (json-encode
         (list (cons (quote buffer) (buffer-name))
               (cons (quote file) buffer-file-name)
               (cons (quote directory) default-directory)
               (cons (quote mode) (symbol-name major-mode))
               (cons (quote line) (line-number-at-pos))
               (cons (quote start) (line-number-at-pos (if (use-region-p) (region-beginning) (point))))
               (cons (quote end) (line-number-at-pos (if (use-region-p) (max (region-beginning) (1- (region-end))) (point))))
               (cons (quote heading) (and (derived-mode-p (quote org-mode)) (ignore-errors (org-get-heading t t t t))))
               (cons (quote region) (and (use-region-p) (buffer-substring-no-properties (region-beginning) (region-end))))))
         (quote utf-8))
        t))
    """

  /// Returns the buffer of the value printed by the eval, a quoted base64 string, nil when it is not that.
  public static func parse(output: String) -> EmacsBuffer? {
    guard let regex = try? NSRegularExpression(pattern: #""([A-Za-z0-9+/=]+)""#),
      let match = regex.firstMatch(in: output, range: NSRange(output.startIndex..., in: output)),
      let range = Range(match.range(at: 1), in: output),
      let data = Data(base64Encoded: String(output[range]))
    else {
      return nil
    }
    return try? JSONDecoder().decode(EmacsBuffer.self, from: data)
  }

  /// The file and line, or the directory without a file.
  public var url: String? {
    if let file {
      return "\(file):\(Int(line ?? 0))"
    }
    return directory
  }

  /// The org heading, when there is one, and the major mode.
  public var details: [String] {
    return (heading.map { ["* " + $0] } ?? []) + [mode]
  }
}
