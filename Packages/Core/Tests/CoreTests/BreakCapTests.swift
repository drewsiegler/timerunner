// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

/// The cap on breaks made by hand (spec 5.4; Drew, 2026-12-18, corrected 2026-12-19). A break made by
/// hand is paid for at most the short-break length, and only if the job pays for breaks. The rest of
/// it, up to 60 minutes in total from its start, is unpaid overrun. Time past 60 minutes is cut and
/// not recorded. Breaks the timer records keep their scheduled length.
@Suite struct BreakCapTests {
  // MARK: Fixtures

  /// "HH:mm" local time on Dec 16 in Los Angeles (UTC = local + 8 h).
  func at(_ hhmm: String) -> Date { iso("2026-12-16T\(hhmm):00Z").addingTimeInterval(8 * 3600) }

  func later(_ date: Date, minutes: Int) -> Date { date.addingTimeInterval(Double(minutes) * 60) }

  let now = iso("2026-12-17T20:00:00Z")
  var start: Date { at("10:00") }

  /// Job A pays 60 an hour and pays for breaks, so a paid minute is worth exactly 1. Job B pays 30
  /// an hour and does not pay for breaks.
  func rate(_ target: WorkTarget) -> Decimal { target.jobID == jobA ? 60 : 30 }
  func paysForBreaks(_ target: WorkTarget) -> Bool { target.jobID == jobA }

  var rates: RateBook {
    func period(_ n: Int, _ job: UUID, _ hourly: Decimal) -> RatePeriod {
      RatePeriod(
        id: testID(n), owner: .job(job), effectiveFrom: nil, hourlyRate: hourly,
        meta: meta(iso("2026-01-01T00:00:00Z")))
    }
    return RateBook([period(1, jobA, 60), period(2, jobB, 30)])
  }

  func context(
    shortBreak: TimeInterval = 300, firstID: Int = 101, with book: RateBook? = nil
  ) -> EditContext {
    EditContext(
      rates: book ?? rates, breaksPaid: breaksPaidBook(paid: jobA), lockedFrom: nil, now: now,
      device: deviceB, shortBreak: shortBreak, makeID: sequentialIDs(from: firstID))
  }

  /// A saved stretch of `minutes` from `start`, priced the way the timer prices it.
  func make(
    _ n: Int, _ target: WorkTarget, _ kind: Stretch.Kind, at start: Date, minutes: Int,
    source: Stretch.Source = .timer
  ) -> Stretch {
    let paid = kind == .work || (kind == .breakTime && paysForBreaks(target))
    return Stretch(
      id: testID(n), sessionID: nil, target: target, kind: kind, start: start,
      end: later(start, minutes: minutes), timeZoneID: la, paid: paid, hourlyRate: rate(target),
      source: source, edited: false, needsReview: false, meta: meta(start), rateSetByHand: false)
  }

  /// Two hours of work that never touch the 10:00 area where the breaks go.
  var day: [Stretch] {
    [
      make(1, A, .work, at: at("08:00"), minutes: 60),
      make(2, A, .work, at: at("14:00"), minutes: 60),
    ]
  }

  func applying(_ cs: ChangeSet, to list: [Stretch]) -> [Stretch] {
    var byID = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
    for change in cs.changes { byID[change.after.id] = change.after }
    return Array(byID.values)
  }

  func live(_ list: [Stretch]) -> [Stretch] {
    list.filter { !$0.meta.isDeleted }
      .sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
  }

  func liveOverlaps(_ list: [Stretch]) -> Bool {
    let stretches = live(list)
    return zip(stretches, stretches.dropFirst()).contains { $0.end > $1.start }
  }

  // MARK: The table

  /// What a break made by hand to last `asked` minutes must come out as, with the short break at 5
  /// minutes: `kept` minutes of break, then `overrun` minutes of unpaid overrun, and `cut` minutes
  /// that are not recorded.
  struct Shape: Sendable, CustomTestStringConvertible {
    var asked: Int
    var kept: Int
    var overrun: Int
    var cut: Int
    var testDescription: String { "\(asked) minutes" }
  }

  static let shapes = [
    Shape(asked: 3, kept: 3, overrun: 0, cut: 0),
    Shape(asked: 5, kept: 5, overrun: 0, cut: 0),
    Shape(asked: 6, kept: 5, overrun: 1, cut: 0),
    Shape(asked: 30, kept: 5, overrun: 25, cut: 0),
    Shape(asked: 60, kept: 5, overrun: 55, cut: 0),
    Shape(asked: 61, kept: 5, overrun: 55, cut: 1),
    Shape(asked: 90, kept: 5, overrun: 55, cut: 30),
  ]

  // MARK: Checks

  /// The breaks and overruns in `list` are one unbroken run from `start` that ends where the cut
  /// leaves it. Only the break part can be paid, and only up to its length, as rate x time. Nothing
  /// overlaps.
  func expectShape(
    _ list: [Stretch], _ shape: Shape, from start: Date, breakOn: WorkTarget,
    overrunOn: WorkTarget, sourceLocation: SourceLocation = #_sourceLocation
  ) {
    let run = live(list).filter { $0.kind != .work }
    let breaks = run.filter { $0.kind == .breakTime }
    let overruns = run.filter { $0.kind == .breakOverrun }
    func total(_ stretches: [Stretch]) -> Int64 { stretches.reduce(0) { $0 + $1.millis } }
    #expect(total(breaks) == Int64(shape.kept) * 60_000, sourceLocation: sourceLocation)
    #expect(total(overruns) == Int64(shape.overrun) * 60_000, sourceLocation: sourceLocation)
    #expect(
      breaks.allSatisfy {
        $0.target == breakOn && $0.paid == paysForBreaks(breakOn) && $0.hourlyRate == rate(breakOn)
      }, sourceLocation: sourceLocation)
    #expect(
      overruns.allSatisfy {
        $0.target == overrunOn && !$0.paid && $0.hourlyRate == rate(overrunOn)
      },
      sourceLocation: sourceLocation)
    #expect(run.first?.start == start, sourceLocation: sourceLocation)
    #expect(
      run.last?.end == later(start, minutes: min(shape.asked, 60)), sourceLocation: sourceLocation)
    #expect(
      zip(run, run.dropFirst()).allSatisfy { $0.end == $1.start }, sourceLocation: sourceLocation)
    let paid = breaks.reduce(Decimal(0)) { $0 + $1.amount }
    let expected = paysForBreaks(breakOn) ? Decimal(shape.kept) * rate(breakOn) / 60 : 0
    #expect(paid == expected, sourceLocation: sourceLocation)
    #expect(!liveOverlaps(list), sourceLocation: sourceLocation)
  }

  /// A cut is reported when time was dropped, and not otherwise.
  func expectCut(
    _ cs: ChangeSet, _ shape: Shape, from start: Date,
    sourceLocation: SourceLocation = #_sourceLocation
  ) {
    guard shape.cut > 0 else {
      #expect(cs.cuts.isEmpty, sourceLocation: sourceLocation)
      return
    }
    #expect(cs.cuts.count == 1, sourceLocation: sourceLocation)
    let cut = cs.cuts.first
    #expect(cut?.stretchID == cs.changes.first?.after.id, sourceLocation: sourceLocation)
    #expect(cut?.requestedStart == start, sourceLocation: sourceLocation)
    #expect(cut?.requestedEnd == later(start, minutes: shape.asked), sourceLocation: sourceLocation)
    #expect(cut?.keptEnd == later(start, minutes: 60), sourceLocation: sourceLocation)
  }

  /// Undoing `cs` puts every live stretch back exactly as it was.
  func expectUndoRestores(
    _ cs: ChangeSet, original: [Stretch], after: [Stretch],
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let undo = try Timesheet.undo(cs, current: after, context: context(firstID: 501))
    let restored = live(applying(undo, to: after))
    let before = live(original)
    #expect(restored.count == before.count, sourceLocation: sourceLocation)
    for (now, was) in zip(restored, before) {
      #expect(now.hasSameContent(as: was), sourceLocation: sourceLocation)
    }
  }

  // MARK: One table through each edit that can make or lengthen a break

  @Test(arguments: BreakCapTests.shapes, [A, B])
  func aBreakAddedByHandIsCapped(shape: Shape, target: WorkTarget) throws {
    let cs = try Timesheet.apply(
      .add(
        target: target, kind: .breakTime, start: start, end: later(start, minutes: shape.asked),
        timeZoneID: la),
      to: day, context: context())
    let after = applying(cs, to: day)
    expectShape(after, shape, from: start, breakOn: target, overrunOn: target)
    expectCut(cs, shape, from: start)
    try expectUndoRestores(cs, original: day, after: after)
  }

  @Test(arguments: BreakCapTests.shapes, [A, B])
  func aBreakWhoseTimesAreEditedByHandIsCapped(shape: Shape, target: WorkTarget) throws {
    let existing = make(10, target, .breakTime, at: start, minutes: 5, source: .manual)
    let list = day + [existing]
    let cs = try Timesheet.apply(
      .setTimes(id: existing.id, start: existing.start, end: later(start, minutes: shape.asked)),
      to: list, context: context())
    let after = applying(cs, to: list)
    expectShape(after, shape, from: start, breakOn: target, overrunOn: target)
    expectCut(cs, shape, from: start)
    try expectUndoRestores(cs, original: list, after: after)
  }

  @Test(arguments: BreakCapTests.shapes, [A, B])
  func workTurnedIntoABreakIsCapped(shape: Shape, target: WorkTarget) throws {
    let work = make(10, target, .work, at: start, minutes: shape.asked)
    let list = day + [work]
    let cs = try Timesheet.apply(
      .setKind(id: work.id, kind: .breakTime), to: list, context: context())
    let after = applying(cs, to: list)
    expectShape(after, shape, from: start, breakOn: target, overrunOn: target)
    expectCut(cs, shape, from: start)
    try expectUndoRestores(cs, original: list, after: after)
  }

  @Test(arguments: BreakCapTests.shapes, [A, B])
  func joiningBreaksIntoALongBreakCapsIt(shape: Shape, target: WorkTarget) throws {
    let half = shape.asked / 2
    let first = make(10, target, .breakTime, at: start, minutes: half)
    let second = make(
      11, target, .breakTime, at: later(start, minutes: half), minutes: shape.asked - half)
    let list = day + [first, second]
    let cs = try Timesheet.apply(
      .merge(first: first.id, second: second.id), to: list, context: context())
    let after = applying(cs, to: list)
    expectShape(after, shape, from: start, breakOn: target, overrunOn: target)
    expectCut(cs, shape, from: start)
    try expectUndoRestores(cs, original: list, after: after)
  }

  /// A hand-made break made on one job and moved to the other: the break goes, the overrun stays,
  /// and nobody is paid for more than the cap whichever job pays for breaks.
  @Test(arguments: BreakCapTests.shapes, [A, B])
  func movingAHandMadeBreakNeverPaysMoreThanTheCap(shape: Shape, destination: WorkTarget) throws {
    let origin = destination == A ? B : A
    let added = try Timesheet.apply(
      .add(
        target: origin, kind: .breakTime, start: start, end: later(start, minutes: shape.asked),
        timeZoneID: la),
      to: day, context: context())
    let list = applying(added, to: day)
    let head = try #require(added.changes.first?.after)
    let moved = try Timesheet.apply(
      .move(id: head.id, to: destination), to: list, context: context(firstID: 301))
    let after = applying(moved, to: list)
    expectShape(after, shape, from: start, breakOn: destination, overrunOn: origin)
    #expect(moved.cuts.isEmpty)
    try expectUndoRestores(moved, original: list, after: after)
  }

  // MARK: Breaks the timer records

  @Test func aTimerMadeLongBreakMovedToAnotherJobStillPaysItsWholeLength() throws {
    let long = make(10, B, .breakTime, at: start, minutes: 15)
    let list = day + [long]
    let toA = try Timesheet.apply(.move(id: long.id, to: A), to: list, context: context())
    let moved = try #require(toA.changes.first?.after)
    #expect(toA.changes.count == 1 && toA.cuts.isEmpty)
    #expect(moved.target == A && moved.kind == .breakTime && moved.paid)
    #expect(moved.millis == 15 * 60_000 && moved.amount == 15)

    let back = try Timesheet.apply(
      .move(id: long.id, to: B), to: applying(toA, to: list), context: context(firstID: 301))
    let movedBack = try #require(back.changes.first?.after)
    #expect(back.changes.count == 1 && back.cuts.isEmpty)
    #expect(movedBack.target == B && movedBack.millis == 15 * 60_000 && movedBack.amount == 0)
  }

  @Test func aTimerMadeBreakWhoseTimesAreEditedByHandBecomesHandMadeAndIsCapped() throws {
    let long = make(10, A, .breakTime, at: start, minutes: 15)
    let list = day + [long]
    // Trimming 2 minutes off the end edits its times, so the cap applies to what is left.
    let cs = try Timesheet.apply(
      .setTimes(id: long.id, start: long.start, end: later(start, minutes: 13)),
      to: list, context: context())
    let shape = Shape(asked: 13, kept: 5, overrun: 8, cut: 0)
    expectShape(applying(cs, to: list), shape, from: start, breakOn: A, overrunOn: A)
    expectCut(cs, shape, from: start)
  }

  @Test func anEditThatLeavesATimerMadeBreaksTimesAloneDoesNotCapIt() throws {
    let long = make(10, A, .breakTime, at: start, minutes: 15)
    let list = day + [long]
    let cs = try Timesheet.apply(
      .setTimes(id: long.id, start: long.start, end: long.end), to: list, context: context())
    let after = live(applying(cs, to: list)).filter { $0.kind != .work }
    #expect(after.count == 1 && after.first?.kind == .breakTime)
    #expect(after.first?.millis == 15 * 60_000 && after.first?.amount == 15)
    #expect(cs.cuts.isEmpty)
  }

  @Test func splittingATimerMadeLongBreakCapsNothing() throws {
    let long = make(10, A, .breakTime, at: start, minutes: 15)
    let list = day + [long]
    let cs = try Timesheet.apply(
      .split(id: long.id, at: later(start, minutes: 5)), to: list, context: context())
    let pieces = live(applying(cs, to: list)).filter { $0.kind != .work }
    #expect(pieces.map(\.kind) == [.breakTime, .breakTime])
    #expect(pieces.map(\.millis) == [5 * 60_000, 10 * 60_000])
    #expect(pieces.reduce(Decimal(0)) { $0 + $1.amount } == 15)
    #expect(cs.cuts.isEmpty)
  }

  // MARK: Flagged cases, the cut, the setting

  @Test func workTurnedIntoABreakLosesItsCutPartAndUndoBringsItBack() throws {
    let work = make(10, A, .work, at: start, minutes: 90)
    let list = day + [work]
    let cs = try Timesheet.apply(
      .setKind(id: work.id, kind: .breakTime), to: list, context: context())
    let after = applying(cs, to: list)
    // 5 paid minutes, 55 unpaid, and the last 30 minutes are not recorded.
    let run = live(after).filter { $0.kind != .work }
    #expect(run.map(\.kind) == [.breakTime, .breakOverrun])
    #expect(run.map(\.millis) == [5 * 60_000, 55 * 60_000])
    #expect(run.last?.end == at("11:00"))
    #expect(
      cs.cuts == [
        BreakCut(
          stretchID: work.id, requestedStart: start, requestedEnd: at("11:30"),
          keptEnd: at("11:00"))
      ])
    try expectUndoRestores(cs, original: list, after: after)
    let undone = try Timesheet.undo(cs, current: after, context: context(firstID: 501))
    let back = live(applying(undone, to: after)).first { $0.id == work.id }
    #expect(back?.kind == .work && back?.end == at("11:30") && back?.millis == 90 * 60_000)
  }

  @Test func theCutNeverTouchesAStretchBeyondItAndNeighborsInTheKeptRangeAreCleared() throws {
    let inside = make(10, A, .work, at: at("10:20"), minutes: 20)  // inside the overrun: removed
    let straddling = make(11, A, .work, at: at("10:50"), minutes: 20)  // 10:50 to 11:10: trimmed
    let beyond = make(12, A, .work, at: at("11:10"), minutes: 15)  // after the cut: left alone
    let list = day + [inside, straddling, beyond]
    let cs = try Timesheet.apply(
      .add(target: A, kind: .breakTime, start: start, end: at("11:30"), timeZoneID: la),
      to: list, context: context())
    let after = applying(cs, to: list)
    #expect(cs.changes.first { $0.after.id == inside.id }?.after.meta.isDeleted == true)
    #expect(cs.changes.first { $0.after.id == straddling.id }?.after.start == at("11:00"))
    #expect(!cs.changes.contains { $0.after.id == beyond.id })
    #expect(live(after).first { $0.id == beyond.id }?.hasSameContent(as: beyond) == true)
    #expect(cs.notices.map(\.kind) == [.removed, .trimmed])
    #expect(!liveOverlaps(after))
    try expectUndoRestores(cs, original: list, after: after)
  }

  @Test func aBreakAcrossMidnightIsPaidForAtMostTheCapInTotal() throws {
    let cs = try Timesheet.apply(
      .add(
        target: A, kind: .breakTime, start: at("23:58"), end: later(at("23:58"), minutes: 30),
        timeZoneID: la),
      to: day, context: context())
    let after = applying(cs, to: day)
    let shape = Shape(asked: 30, kept: 5, overrun: 25, cut: 0)
    expectShape(after, shape, from: at("23:58"), breakOn: A, overrunOn: A)
    // The 5 paid minutes are split at midnight like any stretch: 2 minutes, then 3.
    let breaks = live(after).filter { $0.kind == .breakTime }
    #expect(breaks.map(\.millis) == [2 * 60_000, 3 * 60_000])
    try expectUndoRestores(cs, original: day, after: after)
  }

  struct Setting: Sendable, CustomTestStringConvertible {
    var seconds: TimeInterval
    var paidMinutes: Int
    var testDescription: String { "\(seconds) seconds" }
  }

  /// The paid length is the short-break setting when the edit is made. A setting of zero or less
  /// falls back to 5 minutes, and one above 60 minutes makes the whole 60 minutes the break.
  @Test(
    arguments: [
      Setting(seconds: 180, paidMinutes: 3), Setting(seconds: 300, paidMinutes: 5),
      Setting(seconds: 600, paidMinutes: 10), Setting(seconds: 3600, paidMinutes: 60),
      Setting(seconds: 7200, paidMinutes: 60), Setting(seconds: 0, paidMinutes: 5),
      Setting(seconds: -60, paidMinutes: 5),
    ])
  func theShortBreakSettingSetsThePaidLength(setting: Setting) throws {
    let cs = try Timesheet.apply(
      .add(target: A, kind: .breakTime, start: start, end: at("11:30"), timeZoneID: la),
      to: day, context: context(shortBreak: setting.seconds))
    let run = live(applying(cs, to: day)).filter { $0.kind != .work }
    let overrun = 60 - setting.paidMinutes
    #expect(
      run.first?.kind == .breakTime && run.first?.millis == Int64(setting.paidMinutes) * 60_000)
    #expect(run.dropFirst().map(\.kind) == (overrun > 0 ? [.breakOverrun] : []))
    #expect(run.last?.end == at("11:00"))
    #expect(cs.cuts.count == 1)
  }

  @Test func theShortBreakSettingDefaultsToThePomodoroDefault() {
    let plain = EditContext(
      rates: rates, breaksPaid: breaksPaidBook(), lockedFrom: nil, now: now, device: deviceB,
      makeID: sequentialIDs(from: 1))
    #expect(plain.shortBreak == PomodoroSettings.standard.shortBreak)
    #expect(plain.shortBreak == 300)
  }

  @Test func editsToAnOverrunAreNotCapped() throws {
    let overrun = make(10, A, .breakOverrun, at: start, minutes: 20)
    let list = day + [overrun]
    let cs = try Timesheet.apply(
      .setTimes(id: overrun.id, start: overrun.start, end: later(start, minutes: 100)),
      to: list, context: context())
    let run = live(applying(cs, to: list)).filter { $0.kind != .work }
    #expect(run.map(\.kind) == [.breakOverrun] && run.first?.millis == 100 * 60_000)
    #expect(run.first?.paid == false && cs.cuts.isEmpty)
  }

  // MARK: Pinned by the review

  /// A neighbor that runs across the point where the break ends and the overrun starts is cleared
  /// once, over the whole kept range. The notices then describe only stretches that existed before
  /// the edit, and no stretch is created only to be removed.
  @Test func aNeighborAcrossTheBoundaryIsSplitOnceWithTrueNotices() throws {
    let work = make(10, A, .work, at: at("09:00"), minutes: 120)  // 09:00 to 11:00
    let list = day + [work]
    let cs = try Timesheet.apply(
      .add(
        target: A, kind: .breakTime, start: start, end: later(start, minutes: 20), timeZoneID: la),
      to: list, context: context())
    #expect(cs.notices.map(\.kind) == [.split])
    #expect(cs.notices.first?.stretchID == work.id && cs.notices.first?.before == work)
    #expect(!cs.changes.contains { $0.before == nil && $0.after.meta.isDeleted })
    let after = applying(cs, to: list)
    #expect(live(after).first { $0.start == later(start, minutes: 20) }?.end == at("11:00"))
    #expect(!liveOverlaps(after))
    try expectUndoRestores(cs, original: list, after: after)
  }

  @Test func aNeighborEndingInsideTheOverrunIsTrimmedAndNothingIsCreatedThenRemoved() throws {
    let work = make(10, A, .work, at: at("09:50"), minutes: 30)  // 09:50 to 10:20
    let list = day + [work]
    let cs = try Timesheet.apply(
      .add(
        target: A, kind: .breakTime, start: start, end: later(start, minutes: 30), timeZoneID: la),
      to: list, context: context())
    #expect(cs.notices.map(\.kind) == [.trimmed])
    #expect(cs.notices.first?.before == work)
    #expect(!cs.changes.contains { $0.before == nil && $0.after.meta.isDeleted })
    let after = applying(cs, to: list)
    #expect(live(after).first { $0.id == work.id }?.end == start)
    #expect(!liveOverlaps(after))
    try expectUndoRestores(cs, original: list, after: after)
  }

  @Test func aBreakExtendedByHandClearsItsNeighborsLikeAnyEdit() throws {
    let existing = make(10, A, .breakTime, at: start, minutes: 5, source: .manual)
    let neighbor = make(11, A, .work, at: later(start, minutes: 5), minutes: 20)  // 10:05 to 10:25
    let list = day + [existing, neighbor]
    let cs = try Timesheet.apply(
      .setTimes(id: existing.id, start: existing.start, end: later(start, minutes: 15)),
      to: list, context: context())
    let after = applying(cs, to: list)
    #expect(cs.notices.map(\.kind) == [.trimmed])
    #expect(live(after).first { $0.id == neighbor.id }?.start == later(start, minutes: 15))
    #expect(!liveOverlaps(after))
    try expectUndoRestores(cs, original: list, after: after)
  }

  @Test func aBreakEditedAcrossMidnightIsSplitAtMidnight() throws {
    let existing = make(10, A, .breakTime, at: at("23:58"), minutes: 2, source: .manual)
    let list = day + [existing]
    let cs = try Timesheet.apply(
      .setTimes(id: existing.id, start: existing.start, end: later(at("23:58"), minutes: 30)),
      to: list, context: context())
    let after = applying(cs, to: list)
    let shape = Shape(asked: 30, kept: 5, overrun: 25, cut: 0)
    expectShape(after, shape, from: at("23:58"), breakOn: A, overrunOn: A)
    let breakLengths = live(after).filter { $0.kind == .breakTime }.map(\.millis)
    #expect(breakLengths == [2 * 60_000, 3 * 60_000])
    try expectUndoRestores(cs, original: list, after: after)
  }

  @Test func editingOnlyTheStartOfATimerMadeBreakCapsIt() throws {
    let long = make(10, A, .breakTime, at: start, minutes: 15)
    let list = day + [long]
    let newStart = later(start, minutes: 2)
    let cs = try Timesheet.apply(
      .setTimes(id: long.id, start: newStart, end: long.end), to: list, context: context())
    let shape = Shape(asked: 13, kept: 5, overrun: 8, cut: 0)
    expectShape(applying(cs, to: list), shape, from: newStart, breakOn: A, overrunOn: A)
  }

  @Test func anOverrunTurnedIntoABreakIsCapped() throws {
    let overrun = make(10, A, .breakOverrun, at: start, minutes: 30)
    let list = day + [overrun]
    let cs = try Timesheet.apply(
      .setKind(id: overrun.id, kind: .breakTime), to: list, context: context())
    let after = applying(cs, to: list)
    let shape = Shape(asked: 30, kept: 5, overrun: 25, cut: 0)
    expectShape(after, shape, from: start, breakOn: A, overrunOn: A)
    try expectUndoRestores(cs, original: list, after: after)
  }

  /// A rate that changes between the break's start and the overrun's start prices each stretch by
  /// where it starts. The overrun is never paid, but it must keep the right rate in case it is
  /// turned into work later.
  @Test func theOverrunIsPricedByTheRateInEffectWhereItStarts() throws {
    func period(_ n: Int, _ hourly: Decimal, from: Date?) -> RatePeriod {
      RatePeriod(
        id: testID(n), owner: .job(jobA), effectiveFrom: from, hourlyRate: hourly,
        meta: meta(iso("2026-01-01T00:00:00Z")))
    }
    let changing = RateBook([period(1, 60, from: nil), period(2, 120, from: at("10:03"))])
    let cs = try Timesheet.apply(
      .add(
        target: A, kind: .breakTime, start: start, end: later(start, minutes: 30), timeZoneID: la),
      to: day, context: context(with: changing))
    let run = live(applying(cs, to: day)).filter { $0.kind != .work }
    #expect(run.map(\.kind) == [.breakTime, .breakOverrun])
    let rates: [Decimal?] = [60, 120]
    #expect(run.map(\.hourlyRate) == rates)
    #expect(run.map(\.paid) == [true, false])
  }
}
