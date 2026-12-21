import Foundation

/// Prints `message` to stderr and exits with `code`.
package func fail(_ message: String, code: Int32 = 1) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(code)
}

/// Returns the value of `--<name>` in `arguments`, removing both, or nil when missing.
package func takeOption(_ name: String, from arguments: inout [String]) -> String? {
  guard let index = arguments.firstIndex(of: "--" + name) else {
    return nil
  }
  guard index + 1 < arguments.count else {
    fail("--\(name) needs a value")
  }
  let value = arguments[index + 1]
  arguments.removeSubrange(index...(index + 1))
  return value
}
