import Foundation

/// Runs AppleScript in this process, sending its Apple Events directly instead of starting `osascript`.
package enum AppleScript {
  // The `msng` type code of `missing value`.
  static let missingValue: OSType = 0x6D73_6E67

  struct Failure: Error, CustomStringConvertible {
    var message: String
    var number: Int

    var description: String { "\(message) (\(number))" }
  }

  /// Returns `value` as an AppleScript string literal.
  static func literal(_ value: String) -> String {
    var result = "\""
    for character in value {
      switch character {
      case "\\": result += "\\\\"
      case "\"": result += "\\\""
      case "\n": result += "\\n"
      case "\r": result += "\\r"
      case "\t": result += "\\t"
      default: result.append(character)
      }
    }
    return result + "\""
  }

  /// Runs `source` and returns its result as strings, numbers, booleans and arrays, nil for `missing value`.
  @discardableResult
  package static func run(_ source: String) throws -> Any? {
    guard let script = NSAppleScript(source: source) else {
      throw Failure(message: "Invalid script", number: 0)
    }
    var error: NSDictionary?
    let result = script.executeAndReturnError(&error)
    if let error {
      throw Failure(
        message: error[NSAppleScript.errorMessage] as? String ?? "Unknown error",
        number: error[NSAppleScript.errorNumber] as? Int ?? 0)
    }
    return value(of: result)
  }

  /// Returns the Swift value of `descriptor`.
  static func value(of descriptor: NSAppleEventDescriptor) -> Any? {
    switch descriptor.descriptorType {
    case typeAEList:
      guard descriptor.numberOfItems > 0 else {
        return [Any?]()
      }
      return (1...descriptor.numberOfItems).map { index -> Any? in
        descriptor.atIndex(index).flatMap { value(of: $0) } ?? nil
      }
    case typeTrue, typeFalse, typeBoolean:
      return descriptor.booleanValue
    case typeSInt16, typeSInt32, typeSInt64, typeUInt32:
      return Int(descriptor.int32Value)
    case typeIEEE32BitFloatingPoint, typeIEEE64BitFloatingPoint:
      return descriptor.doubleValue
    case typeNull:
      return nil
    case typeType:
      return descriptor.typeCodeValue == missingValue ? nil : descriptor.stringValue
    default:
      return descriptor.stringValue
    }
  }

  /// Returns `value` as a string, empty for `missing value`.
  package static func string(_ value: Any?) -> String {
    return value as? String ?? ""
  }
}
