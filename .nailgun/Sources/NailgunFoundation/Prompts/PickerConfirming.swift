import Foundation

/// A prompter asking its yes/no questions as a pick of Yes or No, so in the terminal they show in the same
/// full-screen picker as the rest (e.g. `space cd`'s), rather than on a line of the shell. Everything else goes to
/// `base`.
public struct PickerConfirming: Prompter {
  public var base: Prompter

  /// Returns the prompter.
  public init(_ base: Prompter) {
    self.base = base
  }

  public func pick(_ title: String, items: [String], multiple: Bool, preselected: Set<Int>) throws -> [Int] {
    return try base.pick(title, items: items, multiple: multiple, preselected: preselected)
  }

  public func pick(_ title: String, items: [String], multiple: Bool, preselected: Set<Int>, keys: [PromptKey]) throws
    -> PickOutcome
  {
    return try base.pick(title, items: items, multiple: multiple, preselected: preselected, keys: keys)
  }

  public func pickOne(_ title: String, items: [String], details: PickerDetails) throws -> Int {
    return try base.pickOne(title, items: items, details: details)
  }

  public func pickOne(_ title: String, tabs: [PickerTab], selected: Int) throws -> TabPick {
    return try base.pickOne(title, tabs: tabs, selected: selected)
  }

  public func text(_ title: String, initial: String) throws -> String {
    return try base.text(title, initial: initial)
  }

  /// Returns whether Yes is picked, the `default` answer highlighted first; escape answers no.
  public func confirm(_ title: String, default yes: Bool) throws -> Bool {
    do {
      return try base.pickOne(title, items: ["Yes", "No"], preselected: yes ? 0 : 1) == 0
    } catch let cancelled as PromptCancelled where !cancelled.isNoTerminal {
      return false
    }
  }
}
