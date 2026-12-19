// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// Tells the user what an edit did to a neighbor, so the screen can say so.
public struct TrimNotice: Hashable, Sendable {
  public enum Kind: String, Hashable, Sendable { case trimmed, split, removed }
  public var kind: Kind
  public var stretchID: UUID
  /// The neighbor as it was before the edit.
  public var before: Stretch

  public init(kind: Kind, stretchID: UUID, before: Stretch) {
    self.kind = kind
    self.stretchID = stretchID
    self.before = before
  }
}

/// Tells the user that an edit cut time off a break made by hand, so the screen can say so. The
/// time from `keptEnd` to `requestedEnd` was not recorded.
public struct BreakCut: Hashable, Sendable {
  /// The break stretch the cut was made on: the first stretch of the hand-made break.
  public var stretchID: UUID
  public var requestedStart: Date
  /// Where the edit asked the break to end.
  public var requestedEnd: Date
  /// Where the break ends now.
  public var keptEnd: Date

  public init(stretchID: UUID, requestedStart: Date, requestedEnd: Date, keptEnd: Date) {
    self.stretchID = stretchID
    self.requestedStart = requestedStart
    self.requestedEnd = requestedEnd
    self.keptEnd = keptEnd
  }
}

public struct ChangeSet: Hashable, Sendable {
  public var id: UUID
  public var changes: [StretchChange]
  public var notices: [TrimNotice]
  /// Time the edit cut off a break made by hand. Empty for every other edit, and for undo.
  public var cuts: [BreakCut]

  public init(
    id: UUID, changes: [StretchChange], notices: [TrimNotice], cuts: [BreakCut] = []
  ) {
    self.id = id
    self.changes = changes
    self.notices = notices
    self.cuts = cuts
  }
}

public enum TimesheetEdit: Hashable, Sendable {
  case setTimes(id: UUID, start: Date, end: Date)
  case split(id: UUID, at: Date)
  case merge(first: UUID, second: UUID)
  case move(id: UUID, to: WorkTarget)
  /// `.work` or `.breakTime` only.
  case setKind(id: UUID, kind: Stretch.Kind)
  case add(target: WorkTarget, kind: Stretch.Kind, start: Date, end: Date, timeZoneID: String)
  /// Sets the stored rate by hand and recomputes `paid`. nil means no rate (unpaid).
  case setRate(id: UUID, hourlyRate: Decimal?)
  /// Gives a stretch whose rate was set by hand back to the rate book: clears `rateSetByHand` and
  /// prices the stretch like a new one starting where it starts now. A stretch that is not set by
  /// hand is left alone, and the change set is empty. As `setRate` does, it first refuses a stretch
  /// that cannot be edited (no length, ending in the future, or reaching into the running timer),
  /// with the same error.
  case useRateBook(id: UUID)
  case delete(id: UUID)
  case restore(id: UUID)
}

public enum TimesheetError: Error, Hashable, Sendable {
  case notFound, endNotAfterStart, endInFuture, overlapsRunningTimer, invalidKind
  case cannotMerge(MergeProblem)

  public enum MergeProblem: String, Hashable, Sendable {
    case notTouching, differentTarget, differentKind, differentRate, crossesMidnight
  }
}

public struct EditContext: Sendable {
  public var rates: RateBook
  /// The break-pay history. A stretch is judged by the setting in effect at its start, and a job
  /// with no entry in effect there does not pay for breaks.
  public var breaksPaid: BreaksPaidBook
  /// The running timer's unsettled time starts here. No edit may end after it.
  public var lockedFrom: Date?
  public var now: Date
  public var device: DeviceID
  /// The Pomodoro plan's short-break length when the edit is made: how long a break made by hand is
  /// paid for at most.
  public var shortBreak: TimeInterval
  public var makeID: @Sendable () -> UUID

  public init(
    rates: RateBook, breaksPaid: BreaksPaidBook, lockedFrom: Date?, now: Date, device: DeviceID,
    shortBreak: TimeInterval = PomodoroSettings.standard.shortBreak,
    makeID: @escaping @Sendable () -> UUID
  ) {
    self.rates = rates
    self.breaksPaid = breaksPaid
    self.lockedFrom = lockedFrom
    self.now = now
    self.device = device
    self.shortBreak = shortBreak
    self.makeID = makeID
  }
}

/// Hand edits to saved stretches. Stretches never overlap, time never lands on the wrong job,
/// and a stretch is priced only by the rate and the break-pay setting in effect at its start.
///
/// A break made by hand is capped (spec 5.4). That is a break an edit adds (`add`), whose times it
/// changes (`setTimes`), that work or an overrun is turned into (`setKind`), or that two breaks are
/// joined into (`merge`). It is paid for at most `EditContext.shortBreak`, and only if the job pays
/// for breaks. The rest, up to `handMadeBreakLimit` from its start, becomes an unpaid overrun
/// stretch right after it, and time past the limit is cut and not recorded: the change set's `cuts`
/// say so. Breaks the timer records are not capped, and neither are moving, splitting, re-rating,
/// deleting or restoring them, or an edit to an overrun.
public enum Timesheet {
  /// How long a break made by hand can last, counted from its start: 60 minutes.
  public static let handMadeBreakLimit: TimeInterval = BreakCap.limit

  public static func apply(
    _ edit: TimesheetEdit, to stretches: [Stretch], context: EditContext
  ) throws -> ChangeSet {
    var session = EditSession(stretches: stretches, context: context)
    let changeSetID = context.makeID()
    let primary = try session.run(edit)
    return session.finish(id: changeSetID, leading: [primary])
  }

  /// A change set that puts every stretch in `changeSet` back to its earlier content and
  /// tombstones the ones it created. Restored ranges clear their live neighbors the same way
  /// other edits do (trim, split or remove, with notices), so undo never leaves an overlap.
  /// Entries already identical to their target content are skipped.
  ///
  /// A restored stretch that takes time it does not hold now (a different start or end, or one
  /// that comes back from deleted) is checked like any other edit, against the context's `now` and
  /// `lockedFrom`. If it ends in the future or over the running timer, undo throws `.endInFuture`
  /// or `.overlapsRunningTimer`, and nothing is changed: restoring it would bill that time twice.
  public static func undo(
    _ changeSet: ChangeSet, current: [Stretch], context: EditContext
  ) throws -> ChangeSet {
    var session = EditSession(stretches: current, context: context)
    try session.validateRestore(changeSet)
    let changeSetID = context.makeID()
    session.restore(changeSet)
    return session.finish(id: changeSetID, leading: session.restoredOrder)
  }
}

/// The working state of one `apply` call.
private struct EditSession {
  let context: EditContext
  var working: [UUID: Stretch]
  let original: [UUID: Stretch]
  var touched: Set<UUID> = []
  var notices: [TrimNotice] = []
  var cuts: [BreakCut] = []
  var restoredOrder: [UUID] = []

  init(stretches: [Stretch], context: EditContext) {
    self.context = context
    let byID = Dictionary(stretches.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    working = byID
    original = byID
  }

  /// Runs the edit and returns the ID of the stretch that goes first in the change set.
  mutating func run(_ edit: TimesheetEdit) throws -> UUID {
    switch edit {
    case .setTimes(let id, let start, let end):
      var stretch = try live(id)
      let timesChanged = start.millis != stretch.start.millis || end.millis != stretch.end.millis
      try validateRange(start, end)
      // Moving the start prices it like a new stretch at the new start. An end-only edit
      // keeps the stored rate, and so does a rate set by hand. Midnight pieces copy whichever price results.
      if start != stretch.start && !stretch.rateSetByHand {
        let price = price(kind: stretch.kind, target: stretch.target, start: start)
        stretch.hourlyRate = price.hourlyRate
        stretch.paid = price.paid
      }
      stretch.start = start
      stretch.end = end
      stretch.edited = true
      // A break whose times change is a break made by hand: the cap applies.
      if stretch.kind == .breakTime && timesChanged {
        place(pieces: handMadeBreak(stretch))
      } else {
        place(stretch)
      }
      return id

    case .split(let id, let at):
      var first = try live(id)
      guard at > first.start, at < first.end else { throw TimesheetError.endNotAfterStart }
      var second = first
      second.id = context.makeID()
      second.start = at
      second.meta = RecordMeta.new(at: context.now, by: context.device)
      first.end = at
      first.edited = true
      second.edited = true
      save(first)
      save(second)
      return id

    case .merge(let firstID, let secondID):
      var first = try live(firstID)
      var second = try live(secondID)
      try checkMergeable(first, second)
      first.end = second.end
      first.rateSetByHand = first.rateSetByHand || second.rateSetByHand
      first.needsReview = first.needsReview || second.needsReview
      first.edited = true
      second.edited = true
      second.meta.deletedAt = context.now
      // Two breaks joined are one break made by hand: the cap applies to the whole.
      if first.kind == .breakTime {
        for piece in handMadeBreak(first) { save(piece) }
      } else {
        save(first)
      }
      save(second)
      return firstID

    case .move(let id, let target):
      var stretch = try live(id)
      guard target != stretch.target else { return id }
      let repriced =
        target.jobID != stretch.target.jobID || target.projectID != stretch.target.projectID
      stretch.target = target
      if repriced {
        let price = price(kind: stretch.kind, target: target, start: stretch.start)
        stretch.hourlyRate = price.hourlyRate
        stretch.paid = price.paid
        stretch.rateSetByHand = false
      }
      stretch.edited = true
      save(stretch)
      return id

    case .setKind(let id, let kind):
      guard kind == .work || kind == .breakTime else { throw TimesheetError.invalidKind }
      var stretch = try live(id)
      guard kind != stretch.kind else { return id }
      stretch.kind = kind
      stretch.paid = isPaid(
        kind: kind, hasRate: stretch.hourlyRate != nil, target: stretch.target, start: stretch.start
      )
      stretch.edited = true
      // Work or an overrun turned into a break is a break made by hand: the cap applies.
      if kind == .breakTime {
        for piece in handMadeBreak(stretch) { save(piece) }
      } else {
        save(stretch)
      }
      return id

    case .add(let target, let kind, let start, let end, let timeZoneID):
      guard kind == .work || kind == .breakTime else { throw TimesheetError.invalidKind }
      try validateRange(start, end)
      let price = price(kind: kind, target: target, start: start)
      let stretch = Stretch(
        id: context.makeID(), sessionID: nil, target: target, kind: kind, start: start, end: end,
        timeZoneID: timeZoneID, paid: price.paid, hourlyRate: price.hourlyRate, source: .manual,
        edited: false, needsReview: false,
        meta: RecordMeta.new(at: context.now, by: context.device), rateSetByHand: false)
      if kind == .breakTime {
        place(pieces: handMadeBreak(stretch))
      } else {
        place(stretch)
      }
      return stretch.id

    case .setRate(let id, let hourlyRate):
      var stretch = try live(id)
      try validateRange(stretch.start, stretch.end)
      guard hourlyRate != stretch.hourlyRate || !stretch.rateSetByHand else { return id }
      stretch.hourlyRate = hourlyRate
      stretch.rateSetByHand = true
      stretch.paid = isPaid(
        kind: stretch.kind, hasRate: hourlyRate != nil, target: stretch.target, start: stretch.start
      )
      stretch.edited = true
      save(stretch)
      return id

    case .useRateBook(let id):
      var stretch = try live(id)
      // As for setRate, a stretch that cannot be edited is refused first, whether or not its rate
      // was set by hand.
      try validateRange(stretch.start, stretch.end)
      // Not set by hand: nothing to give back, so the change set is empty, as it is for setRate
      // with the rate a hand-set stretch already has.
      guard stretch.rateSetByHand else { return id }
      let price = price(kind: stretch.kind, target: stretch.target, start: stretch.start)
      stretch.hourlyRate = price.hourlyRate
      stretch.paid = price.paid
      stretch.rateSetByHand = false
      stretch.edited = true
      save(stretch)
      return id

    case .delete(let id):
      var stretch = try live(id)
      stretch.edited = true
      stretch.meta.deletedAt = context.now
      save(stretch)
      return id

    case .restore(let id):
      guard var stretch = working[id], stretch.meta.isDeleted else {
        throw TimesheetError.notFound
      }
      try validateRange(stretch.start, stretch.end)
      stretch.meta.deletedAt = nil
      stretch.edited = true
      place(stretch)
      return id
    }
  }

  /// Throws if undoing `changeSet` would put a live stretch where an edit may not go: ending in the
  /// future, or after the running timer's start. Only a stretch that takes time it does not hold now
  /// is checked: its start or end changes, or it comes back from deleted. Saves nothing.
  func validateRestore(_ changeSet: ChangeSet) throws {
    for change in changeSet.changes {
      guard let target = undone(change), !target.meta.isDeleted else { continue }
      if let current = working[target.id], !current.meta.isDeleted,
        current.start.millis == target.start.millis, current.end.millis == target.end.millis
      {
        continue
      }
      try validateRange(target.start, target.end)
    }
  }

  /// Puts back each changed stretch's earlier content and tombstones the ones the change set
  /// created, then clears neighbors around every restored live range.
  mutating func restore(_ changeSet: ChangeSet) {
    var restoredLive: [Stretch] = []
    for change in changeSet.changes {
      guard var target = undone(change) else { continue }
      target.meta.touch(at: context.now, by: context.device)
      save(target)
      restoredOrder.append(change.after.id)
      if !target.meta.isDeleted { restoredLive.append(target) }
    }
    for stretch in restoredLive { clearNeighbors(of: stretch) }
  }

  /// What undoing `change` makes of its stretch: the content it had before, or a tombstone if the
  /// change created it. Nil when there is nothing to do, because the stretch is not here or already
  /// has that content.
  private func undone(_ change: StretchChange) -> Stretch? {
    let id = change.after.id
    var target: Stretch
    if let before = change.before {
      target = before
    } else if let current = working[id] {
      target = current
      target.meta.deletedAt = context.now
    } else {
      return nil
    }
    if let current = working[id], target.hasSameContent(as: current) { return nil }
    return target
  }

  /// The leading stretches first (if changed), then the others by start.
  func finish(id: UUID, leading: [UUID]) -> ChangeSet {
    let first = leading.filter { touched.contains($0) }.compactMap { working[$0] }
    let others = touched.subtracting(leading).compactMap { working[$0] }
      .sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
    let changes = (first + others).map { StretchChange(before: original[$0.id], after: $0) }
    return ChangeSet(id: id, changes: changes, notices: notices, cuts: cuts)
  }

  // MARK: Validation

  private func live(_ id: UUID) throws -> Stretch {
    guard let stretch = working[id], !stretch.meta.isDeleted else { throw TimesheetError.notFound }
    return stretch
  }

  private func validateRange(_ start: Date, _ end: Date) throws {
    guard end.millis > start.millis else { throw TimesheetError.endNotAfterStart }
    guard end <= context.now else { throw TimesheetError.endInFuture }
    if let lockedFrom = context.lockedFrom, end > lockedFrom {
      throw TimesheetError.overlapsRunningTimer
    }
  }

  private func checkMergeable(_ first: Stretch, _ second: Stretch) throws {
    if first.end != second.start { throw TimesheetError.cannotMerge(.notTouching) }
    if first.target != second.target { throw TimesheetError.cannotMerge(.differentTarget) }
    if first.kind != second.kind { throw TimesheetError.cannotMerge(.differentKind) }
    if first.hourlyRate != second.hourlyRate || first.paid != second.paid {
      throw TimesheetError.cannotMerge(.differentRate)
    }
    let span = DateInterval(start: first.start, end: second.end)
    if LocalTime.splitAtDayBoundaries(span, in: first.timeZoneID).count > 1 {
      throw TimesheetError.cannotMerge(.crossesMidnight)
    }
  }

  // MARK: Pricing

  /// Whether the job paid for breaks when a stretch starting at `start` began.
  private func paysForBreaks(_ target: WorkTarget, at start: Date) -> Bool {
    context.breaksPaid.paysForBreaks(jobID: target.jobID, at: start)
  }

  private func isPaid(kind: Stretch.Kind, hasRate: Bool, target: WorkTarget, start: Date) -> Bool {
    switch kind {
    case .work: return hasRate
    case .breakTime: return hasRate && paysForBreaks(target, at: start)
    case .breakOverrun: return false
    }
  }

  private func price(kind: Stretch.Kind, target: WorkTarget, start: Date) -> Price {
    Pricing.price(
      kind: kind, target: target, start: start, rates: context.rates,
      breaksPaid: context.breaksPaid)
  }

  // MARK: Breaks made by hand

  /// Divides a break made by hand (spec 5.4) into the stretches to save. The break itself keeps
  /// `stretch`'s ID and lasts at most the short-break length. An unpaid overrun follows it for the
  /// rest, up to 60 minutes in total from the start. Time past 60 minutes is cut, and the cut is
  /// recorded in `cuts`. The overrun copies the stretch's flags and is priced by the rate in effect
  /// where it starts (unless the rate was set by hand). Every piece stays inside the stretch's
  /// range, so dividing never creates an overlap.
  private mutating func handMadeBreak(_ stretch: Stretch) -> [Stretch] {
    let division = BreakCap.divide(
      start: stretch.start, end: stretch.end,
      paidLength: BreakCap.paidLength(shortBreak: context.shortBreak))
    var head = stretch
    head.end = division.breakEnd
    var pieces = [head]
    if let overrun = division.overrun {
      var rest = stretch
      rest.id = context.makeID()
      rest.kind = .breakOverrun
      rest.paid = false
      rest.start = overrun.start
      rest.end = overrun.end
      // Priced by the rate in effect where it starts, unless the rate was set by hand.
      if !rest.rateSetByHand {
        let price = price(kind: .breakOverrun, target: rest.target, start: rest.start)
        rest.hourlyRate = price.hourlyRate
      }
      rest.meta = RecordMeta.new(at: context.now, by: context.device)
      pieces.append(rest)
    }
    if let keptEnd = division.cutAt {
      cuts.append(
        BreakCut(
          stretchID: head.id, requestedStart: stretch.start, requestedEnd: stretch.end,
          keptEnd: keptEnd))
    }
    return pieces
  }

  // MARK: Saving and overlaps

  /// Touches the stretch and records it as changed.
  private mutating func save(_ stretch: Stretch) {
    var stretch = stretch
    stretch.meta.touch(at: context.now, by: context.device)
    working[stretch.id] = stretch
    touched.insert(stretch.id)
  }

  /// Saves `stretch` over its own range: clears every live neighbor out of the way, then splits
  /// the stretch at local midnights. The first piece keeps its ID.
  private mutating func place(_ stretch: Stretch) {
    clearNeighbors(of: stretch)
    saveSplittingAtMidnight(stretch)
  }

  /// Saves the pieces of a break made by hand (the break, then its overrun). The neighbors are
  /// cleared once, over the whole range the pieces cover, so the notices describe only stretches
  /// that existed before the edit and no stretch is created only to be removed. Each piece is then
  /// split at local midnights.
  private mutating func place(pieces: [Stretch]) {
    guard var covering = pieces.first, let last = pieces.last else { return }
    covering.end = last.end
    clearNeighbors(of: covering)
    for piece in pieces { saveSplittingAtMidnight(piece) }
  }

  /// Saves `stretch` split at local midnights. The first piece keeps its ID.
  private mutating func saveSplittingAtMidnight(_ stretch: Stretch) {
    let range = DateInterval(start: stretch.start, end: stretch.end)
    let pieces = LocalTime.splitAtDayBoundaries(range, in: stretch.timeZoneID)
    for (index, piece) in pieces.enumerated() {
      var part = stretch
      part.start = piece.start
      part.end = piece.end
      if index > 0 {
        part.id = context.makeID()
        part.meta = RecordMeta.new(at: context.now, by: context.device)
      }
      save(part)
    }
  }

  private mutating func clearNeighbors(of edited: Stretch) {
    let (s, e) = (edited.start, edited.end)
    let neighbors = working.values
      .filter { $0.id != edited.id && !$0.meta.isDeleted && $0.start < e && $0.end > s }
      .sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
    for neighbor in neighbors {
      var changed = neighbor
      changed.edited = true
      if neighbor.start >= s && neighbor.end <= e {
        changed.meta.deletedAt = context.now
        notices.append(TrimNotice(kind: .removed, stretchID: neighbor.id, before: neighbor))
      } else if neighbor.start < s && neighbor.end > e {
        var tail = neighbor
        tail.id = context.makeID()
        tail.start = e
        tail.edited = true
        tail.meta = RecordMeta.new(at: context.now, by: context.device)
        changed.end = s
        save(tail)
        notices.append(TrimNotice(kind: .split, stretchID: neighbor.id, before: neighbor))
      } else {
        if neighbor.start < s { changed.end = s } else { changed.start = e }
        notices.append(TrimNotice(kind: .trimmed, stretchID: neighbor.id, before: neighbor))
      }
      save(changed)
    }
  }
}
