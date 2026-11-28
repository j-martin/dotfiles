import Foundation

/// Evaluates the arithmetic typed in the launcher: `+ - * / % ^` (also `×` and `÷`), parentheses, decimals,
/// functions like `sqrt(2)`, and the constants `pi` and `e`. A recursive descent parser rather than `NSExpression`,
/// which raises an Objective-C exception on a syntax error that Swift cannot catch.
public enum Calculator {
  private static let functions: [String: @Sendable (Double) -> Double] = [
    "sqrt": { $0.squareRoot() }, "abs": { Swift.abs($0) }, "round": { $0.rounded(.toNearestOrAwayFromZero) },
    "floor": { $0.rounded(.down) }, "ceil": { $0.rounded(.up) }, "trunc": { $0.rounded(.towardZero) },
    "log": { Foundation.log10($0) }, "log2": { Foundation.log2($0) }, "ln": { Foundation.log($0) },
    "exp": { Foundation.exp($0) }, "sin": { Foundation.sin($0) }, "cos": { Foundation.cos($0) },
    "tan": { Foundation.tan($0) }, "asin": { Foundation.asin($0) }, "acos": { Foundation.acos($0) },
    "atan": { Foundation.atan($0) }, "sinh": { Foundation.sinh($0) }, "cosh": { Foundation.cosh($0) },
    "tanh": { Foundation.tanh($0) },
  ]
  private static let constants: [String: Double] = ["pi": .pi, "e": M_E]
  private static let currencySymbols: Set<Character> = ["$", "£", "€", "¥"]

  private enum Token: Equatable {
    case number(Double)
    case name(String)
    case symbol(Character)
  }

  /// Returns the value of `query`, after an optional `=`, nil when it is not a finite calculation holding at least an
  /// operator or a function, so a plain number is not one.
  public static func evaluate(_ query: String) -> Double? {
    var text = Substring(query.trimmingCharacters(in: .whitespaces))
    if text.hasPrefix("=") {
      text = text.dropFirst()
    }
    guard let tokens = tokenize(text), isCalculation(tokens) else {
      return nil
    }
    var parser = Parser(tokens: tokens)
    guard let value = parser.expression(), parser.isAtEnd, value.isFinite else {
      return nil
    }
    return value
  }

  /// Returns `value` without decimals when it is an integer, else with up to 10 significant digits.
  public static func format(_ value: Double) -> String {
    if value == value.rounded(), Swift.abs(value) < 1e15 {
      return String(Int64(value))
    }
    return String(format: "%.10g", value)
  }

  /// Whether `tokens` hold a name or an operator after the first token, so `42` and `-3` are not calculations.
  private static func isCalculation(_ tokens: [Token]) -> Bool {
    return tokens.count > 1
      && tokens.enumerated().contains { index, token in
        switch token {
        case .name: return true
        case .symbol(let symbol): return index > 0 && symbol != "(" && symbol != ")"
        case .number: return false
        }
      }
  }

  private static func tokenize(_ text: Substring) -> [Token]? {
    var tokens: [Token] = []
    var index = text.startIndex
    while index < text.endIndex {
      let character = text[index]
      if character.isWhitespace || currencySymbols.contains(character) {
        index = text.index(after: index)
      } else if character.isNumber || character == "." {
        guard let (value, end) = number(text, from: index) else {
          return nil
        }
        tokens.append(.number(value))
        index = end
      } else if character.isLetter {
        let end = text[index...].firstIndex { !$0.isLetter && !$0.isNumber } ?? text.endIndex
        tokens.append(.name(text[index..<end].lowercased()))
        index = end
      } else if "+-*/%^()×÷".contains(character) {
        tokens.append(.symbol(character == "×" ? "*" : character == "÷" ? "/" : character))
        index = text.index(after: index)
      } else {
        return nil
      }
    }
    return tokens
  }

  /// Reads a number at `start`, with commas only as thousands separators, e.g. `1,250.5`.
  private static func number(_ text: Substring, from start: Substring.Index) -> (Double, Substring.Index)? {
    let end = text[start...].firstIndex { !($0.isNumber || $0 == "." || $0 == ",") } ?? text.endIndex
    let literal = text[start..<end]
    let parts = literal.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count <= 2, !parts[0].hasSuffix(",") || parts[0].isEmpty else {
      return nil
    }
    let groups = parts[0].split(separator: ",", omittingEmptySubsequences: false)
    guard groups.count == 1 || (groups[0].count <= 3 && groups.dropFirst().allSatisfy { $0.count == 3 }) else {
      return nil
    }
    if parts.count == 2 && parts[1].contains(",") {
      return nil
    }
    guard let value = Double(literal.replacingOccurrences(of: ",", with: "")) else {
      return nil
    }
    return (value, end)
  }

  private struct Parser {
    let tokens: [Token]
    var position = 0

    var isAtEnd: Bool { position == tokens.count }

    private var next: Token? { position < tokens.count ? tokens[position] : nil }

    private mutating func take(_ symbol: Character) -> Bool {
      if next == .symbol(symbol) {
        position += 1
        return true
      }
      return false
    }

    mutating func expression() -> Double? {
      guard var value = term() else {
        return nil
      }
      while true {
        if take("+") {
          guard let right = term() else { return nil }
          value += right
        } else if take("-") {
          guard let right = term() else { return nil }
          value -= right
        } else {
          return value
        }
      }
    }

    private mutating func term() -> Double? {
      guard var value = unary() else {
        return nil
      }
      while true {
        if take("*") {
          guard let right = unary() else { return nil }
          value *= right
        } else if take("/") {
          guard let right = unary() else { return nil }
          value /= right
        } else if take("%") {
          guard let right = unary() else { return nil }
          value = value.truncatingRemainder(dividingBy: right)
        } else {
          return value
        }
      }
    }

    // Unary minus binds looser than `^`, so `-2^2` is -4.
    private mutating func unary() -> Double? {
      if take("-") {
        return unary().map { -$0 }
      }
      if take("+") {
        return unary()
      }
      return power()
    }

    private mutating func power() -> Double? {
      guard let base = primary() else {
        return nil
      }
      if take("^") {
        guard let exponent = unary() else { return nil }
        return Foundation.pow(base, exponent)
      }
      return base
    }

    private mutating func primary() -> Double? {
      switch next {
      case .number(let value):
        position += 1
        return value
      case .name(let name):
        position += 1
        if let constant = Calculator.constants[name] {
          return constant
        }
        guard let function = Calculator.functions[name], take("("), let argument = expression(), take(")") else {
          return nil
        }
        return function(argument)
      case .symbol("("):
        position += 1
        guard let value = expression(), take(")") else {
          return nil
        }
        return value
      default:
        return nil
      }
    }
  }
}
