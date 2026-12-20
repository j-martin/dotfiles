import Foundation

/// Transitions a space's tasks through their tracker, prompting for the fields their screens require: `space
/// transition`, the automatic In Progress of `space create`/`add` and the Done offered by `space rm`.
public struct SpaceTransitions {
  public var trackers: Trackers
  public var prompter: Prompter
  public var report: (String) -> Void

  /// Returns the transitions helper.
  public init(trackers: Trackers, prompter: Prompter, report: @escaping (String) -> Void) {
    self.trackers = trackers
    self.prompter = prompter
    self.report = report
  }

  /// Returns the URL of the task `key` in its tracker, what reports and questions name it by so it can be clicked;
  /// `key` itself when the tracker cannot be made.
  public func link(_ key: String, tracker name: String? = nil) -> String {
    return (try? trackers.tracker(name).url(of: key)) ?? key
  }

  /// Picks one of the transitions the task offers now, those matching `filter` (fuzzy, case ignored) when given, the only
  /// match picking itself, then applies it. Returns it, nil when none is offered.
  @discardableResult
  public func transition(_ key: String, tracker name: String?, filter: String?) throws -> TrackerTransition? {
    let tracker = try trackers.tracker(name)
    report("Fetching the transitions of \(tracker.url(of: key))…")
    var offered = try tracker.transitions(key)
    if let filter, !filter.isEmpty {
      offered = offered.filter { FuzzyMatcher.matches($0.label, query: filter) }
    }
    guard !offered.isEmpty else {
      report("\(tracker.url(of: key)) offers no transition" + (filter.map { " matching \($0)" } ?? ""))
      return nil
    }
    let picked = try offered.count == 1 ? 0 : prompter.pickOne("Transition \(key)", items: offered.map(\.label))
    try apply(offered[picked], to: key, tracker: tracker)
    return offered[picked]
  }

  /// Moves the task to `stage` when it is at `from` (e.g. To Do → In Progress), any other stage when nil, with the
  /// first transition leading to that stage, its status named like `preferred` first. Returns whether it moved.
  @discardableResult
  public func move(
    _ key: String, tracker name: String?, from: TrackerTask.Stage?, to stage: TrackerTask.Stage, preferred: String
  )
    throws -> Bool
  {
    let tracker = try trackers.tracker(name)
    let task = try tracker.task(key)
    guard from.map({ task.stage == $0 }) ?? (task.stage != stage) else {
      return false
    }
    let offered = try tracker.transitions(key).filter { $0.stage == stage }
    guard let transition = offered.first(where: { $0.to.lowercased() == preferred.lowercased() }) ?? offered.first
    else {
      report("\(tracker.url(of: key)) offers no transition to \(preferred)")
      return false
    }
    try apply(transition, to: key, tracker: tracker)
    return true
  }

  /// Assigns the task to me when it is unassigned; asks first when someone else has it.
  public func claim(_ key: String, tracker name: String?) throws {
    let tracker = try trackers.tracker(name)
    let task = try tracker.task(key)
    if task.assignedToMe {
      return
    }
    if !task.assignee.isEmpty, try !prompter.confirm("\(key) is assigned to \(task.assignee): take it?", default: false)
    {
      return
    }
    try tracker.assignToMe(key)
    report("Assigned \(tracker.url(of: key)) to you")
  }

  /// Applies `transition`, asking for its required fields, then once more for the fields the tracker still asks for;
  /// a refusal naming fields of the task (e.g. `Classification and Assignee are Required`) has them set first, see
  /// `fix(_:of:tracker:)`, then the transition tried again.
  func apply(_ transition: TrackerTransition, to key: String, tracker: Tracker) throws {
    var values = try ask(transition.requiredFields, of: key)
    report("Moving \(tracker.url(of: key)) to \(transition.to)…")
    do {
      try tracker.transition(key, transition, values: values)
    } catch let missing as TrackerMissingFields {
      for field in missing.fields where values[field.id] == nil {
        values[field.id] = .text(try prompter.text("\(field.id) (\(field.message))", initial: ""))
      }
      try tracker.transition(key, transition, values: values)
    } catch let refused as TrackerRefused {
      try fix(refused, of: key, tracker: tracker)
      try tracker.transition(key, transition, values: values)
    }
    report("Moved \(tracker.url(of: key)) to \(transition.to)")
  }

  /// Sets the fields of the task `refused` names, the cached ones read again when one is missing: the assignee to the
  /// authenticated user, the others asked (a pick among their options). Rethrows `refused` when it names none.
  func fix(_ refused: TrackerRefused, of key: String, tracker: Tracker) throws {
    var fields = refused.named(among: try tracker.editableFields(key, refresh: false))
    if fields.isEmpty {
      fields = refused.named(among: try tracker.editableFields(key, refresh: true))
    }
    guard !fields.isEmpty else {
      throw refused
    }
    report("\(tracker.url(of: key)): \(refused)")
    let values = try ask(fields.filter { !$0.isAssignee }, of: key)
    if fields.contains(where: \.isAssignee) {
      try tracker.assignToMe(key)
      report("Assigned \(tracker.url(of: key)) to you")
    }
    if !values.isEmpty {
      try tracker.update(key, values: values)
    }
  }

  /// Asks a value for each field: a pick among its options, several for a list, else a text.
  func ask(_ fields: [TrackerField], of key: String) throws -> [String: TrackerFieldValue] {
    var values: [String: TrackerFieldValue] = [:]
    for field in fields {
      if field.options.isEmpty {
        values[field.id] = .text(try prompter.text("\(field.name) of \(key)", initial: ""))
      } else if field.isArray {
        let picked = try prompter.pick(
          "\(field.name) of \(key)", items: field.options.map(\.label), multiple: true, preselected: [])
        values[field.id] = .options(picked.map { field.options[$0].id })
      } else {
        let picked = try prompter.pickOne("\(field.name) of \(key)", items: field.options.map(\.label))
        values[field.id] = .option(field.options[picked].id)
      }
    }
    return values
  }
}
