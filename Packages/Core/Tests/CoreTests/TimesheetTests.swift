// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

@Suite struct TimesheetTests {
  /// "HH:mm" local time on Dec 16 in Los Angeles (UTC = local + 8 h).
  func at(_ hhmm: String) -> Date { iso("2026-12-16T\(hhmm):00Z").addingTimeInterval(8 * 3600) }

  let now = iso("2026-12-17T20:00:00Z")

  var s1: Stretch {
    stretch(
      testID(1), A, .work, from: "2026-12-16T17:00:00Z", to: "2026-12-16T18:00:00Z", rate: 40,
      paid: true)
  }
  var s2: Stretch {
    stretch(
      testID(2), B, .work, from: "2026-12-16T18:00:00Z", to: "2026-12-16T19:00:00Z", rate: 24,
      paid: true)
  }
  var s3: Stretch {
    stretch(
      testID(3), A, .breakTime, from: "2026-12-16T19:00:00Z", to: "2026-12-16T19:30:00Z", rate: 50,
      paid: true)
  }
  var day: [Stretch] { [s1, s2, s3] }

  var rates: RateBook {
    func p(_ n: Int, _ owner: RatePeriod.Owner, _ from: String?, _ rate: Decimal) -> RatePeriod {
      RatePeriod(
        id: testID(n), owner: owner, effectiveFrom: from.map(iso), hourlyRate: rate,
        meta: meta(iso("2026-01-01T00:00:00Z")))
    }
    return RateBook([
      p(1, .job(jobA), nil, 40),
      p(2, .job(jobA), "2026-12-16T18:30:00Z", 50),
      p(3, .job(jobB), nil, 24),
    ])
  }

  func context(lockedFrom: Date? = nil, now: Date? = nil) -> EditContext {
    EditContext(
      rates: rates, breaksPaid: breaksPaidBook(paid: jobA), lockedFrom: lockedFrom,
      now: now ?? self.now, device: deviceB, makeID: sequentialIDs(from: 101))
  }

  var ctx: EditContext { context() }

  @Test func extendingTrimsTheNextStretch() throws {
    let cs = try Timesheet.apply(
      .setTimes(id: s1.id, start: s1.start, end: at("10:15")), to: day, context: ctx)
    #expect(cs.changes.map(\.after.id) == [s1.id, s2.id])
    #expect(cs.changes[1].after.start == at("10:15") && cs.changes[1].after.edited)
    #expect(cs.notices.map(\.kind) == [.trimmed])
    #expect(cs.changes[0].after.hourlyRate == 40)
    #expect(
      cs.changes[0].diffs == [
        FieldDiff(field: .end, old: "2026-12-16T18:00:00.000Z", new: "2026-12-16T18:15:00.000Z"),
        FieldDiff(field: .edited, old: "false", new: "true"),
      ])
    #expect(
      cs.changes[0].after.meta.modifiedAt == now && cs.changes[0].after.meta.modifiedBy == deviceB)
  }

  @Test func anAddedStretchIsPricedByTheRateBookNotSetByHand() throws {
    let cs = try Timesheet.apply(
      .add(target: A, kind: .work, start: at("12:00"), end: at("12:30"), timeZoneID: la), to: day,
      context: ctx)
    let added = try #require(cs.changes.first?.after)
    #expect(added.hourlyRate == 50 && added.paid)  // job A's rate from 10:30
    #expect(!added.rateSetByHand)
  }

  @Test func addingInsideAStretchSplitsIt() throws {
    let cs = try Timesheet.apply(
      .add(target: B, kind: .work, start: at("09:20"), end: at("09:40"), timeZoneID: la), to: day,
      context: ctx)
    let manual = try #require(cs.changes.first?.after)
    #expect(
      manual.id == testID(102) && manual.source == .manual && manual.hourlyRate == 24 && manual.paid
        && !manual.edited)
    #expect(cs.changes.contains { $0.after.id == s1.id && $0.after.end == at("09:20") })
    #expect(
      cs.changes.contains {
        $0.after.id == testID(103) && $0.after.start == at("09:40") && $0.after.end == at("10:00")
      })
    #expect(cs.notices.map(\.kind) == [.split])
    #expect(cs.id == testID(101))
  }

  @Test func coveringANeighborRemovesIt() throws {
    let cs = try Timesheet.apply(
      .setTimes(id: s1.id, start: s1.start, end: at("11:00")), to: day, context: ctx)
    let gone = try #require(cs.changes.first { $0.after.id == s2.id })
    #expect(gone.after.meta.deletedAt == now)
    #expect(cs.notices.map(\.kind) == [.removed])
    #expect(cs.notices.first?.before == s2)
  }

  @Test func splitKeepsRate() throws {
    let cs = try Timesheet.apply(.split(id: s1.id, at: at("09:30")), to: day, context: ctx)
    let second = try #require(cs.changes.first { $0.after.id == testID(102) }?.after)
    #expect(
      second.start == at("09:30") && second.end == at("10:00") && second.hourlyRate == 40
        && second.edited)
    let first = try #require(cs.changes.first { $0.after.id == s1.id }?.after)
    #expect(first.end == at("09:30") && first.edited && first.hourlyRate == 40)
  }

  @Test func mergeRules() throws {
    #expect(throws: TimesheetError.cannotMerge(.differentTarget)) {
      try Timesheet.apply(.merge(first: s1.id, second: s2.id), to: day, context: ctx)
    }
    let split = try Timesheet.apply(.split(id: s1.id, at: at("09:30")), to: day, context: ctx)
    let after =
      day.map { old in split.changes.first { $0.after.id == old.id }?.after ?? old }
      + split.changes.filter { $0.before == nil }.map(\.after)
    let merged = try Timesheet.apply(
      .merge(first: s1.id, second: testID(102)), to: after, context: context())
    let first = try #require(merged.changes.first?.after)
    #expect(first.id == s1.id && first.start == at("09:00") && first.end == at("10:00"))
    let second = try #require(merged.changes.first { $0.after.id == testID(102) }?.after)
    #expect(second.meta.deletedAt == now)
  }

  @Test func mergeProblems() throws {
    let a = s1
    var gap = a
    gap.id = testID(20)
    gap.start = at("10:30")
    gap.end = at("11:00")
    #expect(throws: TimesheetError.cannotMerge(.notTouching)) {
      try Timesheet.apply(.merge(first: a.id, second: gap.id), to: [a, gap], context: ctx)
    }
    var kind = a
    kind.id = testID(21)
    kind.kind = .breakTime
    kind.start = a.end
    kind.end = at("10:30")
    #expect(throws: TimesheetError.cannotMerge(.differentKind)) {
      try Timesheet.apply(.merge(first: a.id, second: kind.id), to: [a, kind], context: ctx)
    }
    var rate = a
    rate.id = testID(22)
    rate.hourlyRate = 45
    rate.start = a.end
    rate.end = at("10:30")
    #expect(throws: TimesheetError.cannotMerge(.differentRate)) {
      try Timesheet.apply(.merge(first: a.id, second: rate.id), to: [a, rate], context: ctx)
    }
    var late = a
    late.id = testID(23)
    late.start = iso("2026-12-17T08:00:00Z")
    late.end = iso("2026-12-17T08:30:00Z")
    var early = a
    early.id = testID(24)
    early.start = iso("2026-12-17T07:30:00Z")
    early.end = late.start
    #expect(throws: TimesheetError.cannotMerge(.crossesMidnight)) {
      try Timesheet.apply(
        .merge(first: early.id, second: late.id), to: [early, late], context: ctx)
    }
  }

  @Test func mergeKeepsAReviewFlag() throws {
    // `needsReview` is a warning for a person to look at the time. A merge must not lose it
    // because the flagged piece happened to be the second one.
    func merged(firstFlagged: Bool, secondFlagged: Bool) throws -> Stretch {
      var first = s1
      first.needsReview = firstFlagged
      var second = s1
      second.id = testID(60)
      second.start = first.end
      second.end = at("10:30")
      second.needsReview = secondFlagged
      let cs = try Timesheet.apply(
        .merge(first: first.id, second: second.id), to: [first, second], context: ctx)
      return try #require(cs.changes.first { $0.after.id == first.id }?.after)
    }
    #expect(try merged(firstFlagged: true, secondFlagged: false).needsReview)
    #expect(try merged(firstFlagged: false, secondFlagged: true).needsReview)
    #expect(try merged(firstFlagged: true, secondFlagged: true).needsReview)
    #expect(try !merged(firstFlagged: false, secondFlagged: false).needsReview)
  }

  @Test func moveReprices() throws {
    let cs = try Timesheet.apply(.move(id: s2.id, to: A), to: day, context: ctx)
    let moved = try #require(cs.changes.first?.after)
    #expect(moved.target == A && moved.hourlyRate == 40 && moved.paid && moved.edited)

    let late = stretch(
      testID(30), B, .work, from: "2026-12-16T19:45:00Z", to: "2026-12-16T20:15:00Z", rate: 24,
      paid: true)
    let cs2 = try Timesheet.apply(.move(id: late.id, to: A), to: day + [late], context: ctx)
    #expect(cs2.changes.first?.after.hourlyRate == 50)
  }

  @Test func setKindRecomputesPaid() throws {
    let a = try Timesheet.apply(.setKind(id: s1.id, kind: .breakTime), to: day, context: ctx)
    #expect(a.changes.first?.after.kind == .breakTime && a.changes.first?.after.paid == true)
    let b = try Timesheet.apply(.setKind(id: s2.id, kind: .breakTime), to: day, context: ctx)
    #expect(b.changes.first?.after.paid == false && b.changes.first?.after.hourlyRate == 24)
    let c = try Timesheet.apply(.setKind(id: s3.id, kind: .work), to: day, context: ctx)
    #expect(c.changes.first?.after.paid == true)
  }

  @Test func endPastMidnightSplits() throws {
    let cs = try Timesheet.apply(
      .setTimes(id: s2.id, start: s2.start, end: iso("2026-12-17T08:30:00Z")), to: day, context: ctx
    )
    let first = try #require(cs.changes.first?.after)
    #expect(
      first.id == s2.id && first.start == at("10:00") && first.end == iso("2026-12-17T08:00:00Z"))
    let piece = try #require(cs.changes.first { $0.after.id == testID(102) }?.after)
    #expect(piece.start == iso("2026-12-17T08:00:00Z") && piece.end == iso("2026-12-17T08:30:00Z"))
    #expect(piece.hourlyRate == 24 && piece.paid)
    let removed = try #require(cs.changes.first { $0.after.id == s3.id }?.after)
    #expect(removed.meta.deletedAt == now)
    #expect(cs.notices.map(\.kind) == [.removed])
  }

  @Test func validation() throws {
    let lock = at("11:00")
    #expect(throws: TimesheetError.notFound) {
      try Timesheet.apply(.delete(id: testID(99)), to: day, context: ctx)
    }
    #expect(throws: TimesheetError.endNotAfterStart) {
      try Timesheet.apply(
        .setTimes(id: s1.id, start: at("10:00"), end: at("10:00")), to: day, context: ctx)
    }
    #expect(throws: TimesheetError.endInFuture) {
      try Timesheet.apply(
        .setTimes(id: s1.id, start: s1.start, end: iso("2026-12-17T20:00:01Z")), to: day,
        context: ctx)
    }
    #expect(throws: TimesheetError.overlapsRunningTimer) {
      try Timesheet.apply(
        .add(target: A, kind: .work, start: at("11:30"), end: at("12:00"), timeZoneID: la), to: day,
        context: context(lockedFrom: lock))
    }
    #expect(throws: TimesheetError.invalidKind) {
      try Timesheet.apply(.setKind(id: s1.id, kind: .breakOverrun), to: day, context: ctx)
    }
    // Ending exactly at the lock is fine.
    let ok = try Timesheet.apply(
      .add(target: A, kind: .work, start: at("10:30"), end: lock, timeZoneID: la), to: day,
      context: context(lockedFrom: lock))
    #expect(ok.changes.first?.after.end == lock)
    // Deleted stretches are ignored.
    var dead = s1
    dead.meta.deletedAt = now
    #expect(throws: TimesheetError.notFound) {
      try Timesheet.apply(.setKind(id: dead.id, kind: .breakTime), to: [dead], context: ctx)
    }
    #expect(throws: TimesheetError.notFound) {
      try Timesheet.apply(.restore(id: s1.id), to: day, context: ctx)
    }
  }

  @Test func deleteThenRestoreTrimsWhatWasAddedSince() throws {
    let del = try Timesheet.apply(.delete(id: s1.id), to: day, context: ctx)
    #expect(del.changes.map(\.after.id) == [s1.id])
    #expect(del.changes[0].after.meta.deletedAt == now)
    #expect(del.changes[0].after.hourlyRate == 40)
    let afterDelete = [del.changes[0].after, s2, s3]

    let add = try Timesheet.apply(
      .add(target: B, kind: .work, start: at("09:00"), end: at("09:30"), timeZoneID: la),
      to: afterDelete, context: context())
    let manual = try #require(add.changes.first?.after)
    let now2 = [del.changes[0].after, manual, s2, s3]

    let restored = try Timesheet.apply(.restore(id: s1.id), to: now2, context: context())
    let r = try #require(restored.changes.first?.after)
    #expect(
      r.id == s1.id && r.meta.deletedAt == nil && r.start == at("09:00") && r.end == at("10:00"))
    let trimmed = try #require(restored.changes.first { $0.after.id == manual.id }?.after)
    #expect(trimmed.meta.deletedAt == now)
    #expect(restored.notices.map(\.kind) == [.removed])
  }

  @Test func undoRestoresEverything() throws {
    let add = try Timesheet.apply(
      .add(target: B, kind: .work, start: at("09:20"), end: at("09:40"), timeZoneID: la), to: day,
      context: ctx)
    var current = day.filter { $0.id != s1.id }
    current += add.changes.map(\.after)
    let undo = try Timesheet.undo(add, current: current, context: context())
    let s1Back = try #require(undo.changes.first { $0.after.id == s1.id }?.after)
    #expect(s1Back.hasSameContent(as: s1))
    #expect(s1Back.meta.modifiedAt == now)
    for id in [testID(102), testID(103)] {
      let c = try #require(undo.changes.first { $0.after.id == id })
      #expect(c.after.meta.deletedAt == now)
      #expect(c.before?.meta.deletedAt == nil)
    }
    #expect(undo.changes.count == 3)
  }

  @Test func subTaskOnlyMoveKeepsTheStoredRate() throws {
    // Re-pricing at 11:45 would give A's 50 and paid; the stored 40 / unpaid must stay.
    let old = stretch(
      testID(30), A, .work, from: "2026-12-16T19:45:00Z", to: "2026-12-16T20:15:00Z", rate: 40,
      paid: false)
    let target = WorkTarget(jobID: jobA, subTaskID: testID(0x51))
    let cs = try Timesheet.apply(.move(id: old.id, to: target), to: day + [old], context: ctx)
    let moved = try #require(cs.changes.first?.after)
    #expect(moved.target == target && moved.hourlyRate == 40 && !moved.paid && moved.edited)
    // A project change does re-price.
    let cs2 = try Timesheet.apply(.move(id: old.id, to: AX), to: day + [old], context: ctx)
    #expect(cs2.changes.first?.after.hourlyRate == 50 && cs2.changes.first?.after.paid == true)
  }

  @Test func editsThatChangeNothingReturnNoChanges() throws {
    let same = try Timesheet.apply(.move(id: s1.id, to: A), to: day, context: ctx)
    #expect(same.changes.isEmpty && same.notices.isEmpty)
    // A past break stored unpaid must not flip when the job's breaks switch is now on.
    let unpaidBreak = stretch(
      testID(31), A, .breakTime, from: "2026-12-16T20:00:00Z", to: "2026-12-16T20:10:00Z", rate: 50,
      paid: false)
    let kind = try Timesheet.apply(
      .setKind(id: unpaidBreak.id, kind: .breakTime), to: day + [unpaidBreak], context: ctx)
    #expect(kind.changes.isEmpty && kind.notices.isEmpty)
  }

  func liveOverlaps(_ list: [Stretch]) -> Bool {
    let live = list.filter { !$0.meta.isDeleted }.sorted { $0.start < $1.start }
    return zip(live, live.dropFirst()).contains { $0.end > $1.start }
  }

  func applying(_ cs: ChangeSet, to list: [Stretch]) -> [Stretch] {
    var byID = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
    for c in cs.changes { byID[c.after.id] = c.after }
    return Array(byID.values)
  }

  @Test func undoClearsWhatWasAddedSince() throws {
    let shrink = try Timesheet.apply(
      .setTimes(id: s2.id, start: s2.start, end: at("10:30")), to: day, context: ctx)
    var list = applying(shrink, to: day)
    let add = try Timesheet.apply(
      .add(target: A, kind: .work, start: at("10:30"), end: at("10:50"), timeZoneID: la), to: list,
      context: context(lockedFrom: nil))
    list = applying(add, to: list)
    let manualID = try #require(add.changes.first?.after.id)
    let undo = try Timesheet.undo(shrink, current: list, context: context())
    let result = applying(undo, to: list)
    let restored = try #require(result.first { $0.id == s2.id })
    #expect(restored.hasSameContent(as: s2))
    #expect(result.first { $0.id == manualID }?.meta.deletedAt == now)
    #expect(undo.notices.map(\.kind) == [.removed])
    #expect(!liveOverlaps(result))
  }

  @Test func undoOfARemovalBringsBothBackWithoutOverlap() throws {
    let cover = try Timesheet.apply(
      .setTimes(id: s1.id, start: s1.start, end: at("11:00")), to: day, context: ctx)
    let list = applying(cover, to: day)
    let undo = try Timesheet.undo(cover, current: list, context: context())
    let result = applying(undo, to: list)
    #expect(result.first { $0.id == s1.id }?.hasSameContent(as: s1) == true)
    #expect(result.first { $0.id == s2.id }?.hasSameContent(as: s2) == true)
    #expect(!liveOverlaps(result))
    #expect(undo.notices.isEmpty)
  }

  @Test func undoTrimsALaterEditThatNowOverlaps() throws {
    // Cover s2 with s1, then add a stretch where s2 was; undoing the cover restores s2 and splits/trims the new one.
    let cover = try Timesheet.apply(
      .setTimes(id: s1.id, start: s1.start, end: at("11:00")), to: day, context: ctx)
    var list = applying(cover, to: day)
    let add = try Timesheet.apply(
      .add(target: B, kind: .work, start: at("10:30"), end: at("11:00"), timeZoneID: la), to: list,
      context: context())
    list = applying(add, to: list)
    let undo = try Timesheet.undo(cover, current: list, context: context())
    let result = applying(undo, to: list)
    #expect(!liveOverlaps(result))
  }

  /// A stretch from 09:00 to 17:00 that was cut back to end at 10:00: it, the change set that cut it,
  /// and the list after the cut.
  func cutBackTo10() throws -> (long: Stretch, cut: ChangeSet, list: [Stretch]) {
    var long = s1
    long.end = at("17:00")
    let cut = try Timesheet.apply(
      .setTimes(id: long.id, start: long.start, end: at("10:00")), to: [long], context: ctx)
    return (long, cut, applying(cut, to: [long]))
  }

  @Test func undoCannotRestoreIntoTheRunningTimer() throws {
    // A timer started at 10:30, and it is now 17:30. The cut gave up 10:00 to 17:00, and the timer
    // saves its own time as stretches, so putting the range back would pay 10:30 to 17:00 twice.
    let (_, cut, list) = try cutBackTo10()
    let busy = context(lockedFrom: at("10:30"), now: at("17:30"))
    #expect(throws: TimesheetError.overlapsRunningTimer) {
      try Timesheet.undo(cut, current: list, context: busy)
    }
    // The refusal changes nothing, not even the IDs the context hands out.
    #expect(busy.makeID() == testID(101))
  }

  @Test func undoCannotRestoreAnEndInTheFuture() throws {
    // No timer is running, but it is only 11:00. The 17:00 end that the cut gave up is still ahead.
    let (_, cut, list) = try cutBackTo10()
    #expect(throws: TimesheetError.endInFuture) {
      try Timesheet.undo(cut, current: list, context: context(now: at("11:00")))
    }
  }

  @Test func undoOfADeleteCannotBringTheStretchBackOverTheRunningTimer() throws {
    // The delete leaves start and end alone, but the stretch comes back to life, and a timer has
    // started over its time since (the user gave it a start of 09:30).
    let del = try Timesheet.apply(.delete(id: s1.id), to: day, context: ctx)
    let list = applying(del, to: day)
    #expect(throws: TimesheetError.overlapsRunningTimer) {
      try Timesheet.undo(del, current: list, context: context(lockedFrom: at("09:30")))
    }
  }

  @Test func undoStillWorksWhenTheRestoredRangeIsFine() throws {
    // The timer started at 17:00, exactly where the restored range ends, and it is now 17:30.
    let (long, cut, list) = try cutBackTo10()
    let undo = try Timesheet.undo(
      cut, current: list, context: context(lockedFrom: at("17:00"), now: at("17:30")))
    let back = try #require(undo.changes.first?.after)
    #expect(undo.changes.count == 1 && back.hasSameContent(as: long))
  }

  @Test func undoOfAChangeThatLeftTheRangeAloneIsNotChecked() throws {
    // Only a start or an end that the undo would change is checked. s1 ends at 10:00, past a lock
    // at 09:30, and undoing its new rate still goes through.
    let rate = try Timesheet.apply(.setRate(id: s1.id, hourlyRate: 65), to: day, context: ctx)
    let rated = applying(rate, to: day)
    let busy = context(lockedFrom: at("09:30"), now: at("17:30"))
    let undo = try Timesheet.undo(rate, current: rated, context: busy)
    #expect(undo.changes.first?.after.hourlyRate == 40)
  }

  @Test func movingTheStartRepricesAtTheNewStart() throws {
    // A's rate is 40 until 10:30 and 50 after.
    let cs = try Timesheet.apply(
      .setTimes(id: s1.id, start: at("10:30"), end: at("10:45")), to: day, context: ctx)
    let moved = try #require(cs.changes.first?.after)
    #expect(moved.hourlyRate == 50 && moved.paid)
    // An unpaid stored price becomes paid when the new start has a rate.
    var unpaid = s1
    unpaid.paid = false
    unpaid.hourlyRate = nil
    let cs2 = try Timesheet.apply(
      .setTimes(id: unpaid.id, start: at("10:30"), end: at("10:45")), to: [unpaid, s2, s3],
      context: ctx)
    #expect(cs2.changes.first?.after.hourlyRate == 50 && cs2.changes.first?.after.paid == true)
  }

  @Test func aBackdatedRatePeriodLeavesASavedStretchAlone() throws {
    // s1 was saved at $40, when job A's whole rate history was "$40 from the beginning".
    func period(_ n: Int, from: String?, rate: Decimal, enteredAt: String) -> RatePeriod {
      RatePeriod(
        id: testID(n), owner: .job(jobA), effectiveFrom: from.map(iso), hourlyRate: rate,
        meta: meta(iso(enteredAt)))
    }
    // Later the user enters $50 for job A, effective from 08:00 on Dec 16: before s1 started.
    let history = RateBook([
      period(1, from: nil, rate: 40, enteredAt: "2026-01-01T00:00:00Z"),
      period(2, from: "2026-12-16T16:00:00Z", rate: 50, enteredAt: "2026-12-17T19:00:00Z"),
    ])
    #expect(history.rate(for: A, at: s1.start) == 50)  // a stretch priced now would earn $50

    // The saved stretch keeps its rate and its amount, and so does a report over it.
    let saved = s1
    #expect(saved.hourlyRate == 40 && saved.paid && saved.amount == 40)
    let report = ReportBuilder.build(
      range: .day(LocalDate(year: 2026, month: 12, day: 16)), stretches: [saved], sessions: [],
      names: NameBook())
    #expect(report.totals.earnings == 40)
    #expect(Money.csvString(report.totals.earnings) == "40.00")

    // Editing only the end keeps the price. Editing the start re-prices at the new start (D6),
    // and there the backdated period applies.
    let editing = EditContext(
      rates: history, breaksPaid: breaksPaidBook(paid: jobA), lockedFrom: nil, now: now,
      device: deviceB, makeID: sequentialIDs(from: 101))
    let endOnly = try Timesheet.apply(
      .setTimes(id: saved.id, start: saved.start, end: at("10:30")), to: [saved], context: editing)
    #expect(endOnly.changes.first?.after.hourlyRate == 40)
    let startMoved = try Timesheet.apply(
      .setTimes(id: saved.id, start: at("09:15"), end: saved.end), to: [saved], context: editing)
    let repriced = try #require(startMoved.changes.first?.after)
    #expect(repriced.hourlyRate == 50 && repriced.paid)
    #expect(repriced.amount == Decimal(string: "37.5"))  // 45 minutes at $50
  }

  @Test func changingOnlyTheEndKeepsTheRateAcrossARateChange() throws {
    let cs = try Timesheet.apply(
      .setTimes(id: s1.id, start: s1.start, end: at("10:45")), to: day, context: ctx)
    let kept = try #require(cs.changes.first?.after)
    #expect(kept.hourlyRate == 40 && kept.paid)
  }

  @Test func midnightPiecesInheritTheNewPrice() throws {
    let cs = try Timesheet.apply(
      .setTimes(id: s1.id, start: at("10:30"), end: iso("2026-12-17T08:30:00Z")), to: day,
      context: ctx)
    let first = try #require(cs.changes.first?.after)
    let piece = try #require(cs.changes.first { $0.after.id == testID(102) }?.after)
    #expect(first.hourlyRate == 50 && piece.hourlyRate == 50 && piece.paid)
  }

  @Test func setRateOnWorkAndBreaks() throws {
    let work = try Timesheet.apply(.setRate(id: s1.id, hourlyRate: 65), to: day, context: ctx)
    let w = try #require(work.changes.first?.after)
    #expect(w.hourlyRate == 65 && w.paid && w.edited && w.start == s1.start && w.end == s1.end)
    #expect(work.notices.isEmpty && work.changes.count == 1)
    let none = try Timesheet.apply(.setRate(id: s1.id, hourlyRate: nil), to: day, context: ctx)
    #expect(none.changes.first?.after.hourlyRate == nil && none.changes.first?.after.paid == false)
    let brk = try Timesheet.apply(.setRate(id: s3.id, hourlyRate: 30), to: day, context: ctx)
    #expect(brk.changes.first?.after.hourlyRate == 30 && brk.changes.first?.after.paid == true)
    var unpaidJobBreak = s3
    unpaidJobBreak.id = testID(40)
    unpaidJobBreak.target = B
    let brkB = try Timesheet.apply(
      .setRate(id: unpaidJobBreak.id, hourlyRate: 30), to: [unpaidJobBreak], context: ctx)
    #expect(brkB.changes.first?.after.hourlyRate == 30 && brkB.changes.first?.after.paid == false)
    #expect(throws: TimesheetError.notFound) {
      try Timesheet.apply(.setRate(id: testID(99), hourlyRate: 1), to: day, context: ctx)
    }
  }

  @Test func setRateOnAnOverrunStaysUnpaid() throws {
    // Job A pays its breaks, but an overrun is never paid (spec 5.3), whatever rate is typed.
    var overrun = s3
    overrun.kind = .breakOverrun
    overrun.paid = false
    let cs = try Timesheet.apply(
      .setRate(id: overrun.id, hourlyRate: 65), to: [overrun], context: ctx)
    let rated = try #require(cs.changes.first?.after)
    #expect(rated.hourlyRate == 65 && rated.rateSetByHand)
    #expect(!rated.paid && rated.amount == 0)
  }

  @Test func settingTheSameRateChangesNothing() throws {
    var byHand = s1
    byHand.rateSetByHand = true
    let cs = try Timesheet.apply(
      .setRate(id: s1.id, hourlyRate: 40), to: [byHand, s2, s3], context: ctx)
    #expect(cs.changes.isEmpty && cs.notices.isEmpty)
  }

  /// Applies a change set's results onto a list.
  func handSet(_ list: [Stretch], id: UUID, rate: Decimal?) throws -> [Stretch] {
    let cs = try Timesheet.apply(.setRate(id: id, hourlyRate: rate), to: list, context: context())
    return applying(cs, to: list)
  }

  @Test func startEditKeepsAHandSetRate() throws {
    let list = try handSet(day, id: s1.id, rate: 65)
    let cs = try Timesheet.apply(
      .setTimes(id: s1.id, start: at("10:30"), end: at("10:45")), to: list, context: ctx)
    let moved = try #require(cs.changes.first?.after)
    #expect(moved.hourlyRate == 65 && moved.paid && moved.rateSetByHand)
    let none = try handSet(day, id: s1.id, rate: nil)
    let cs2 = try Timesheet.apply(
      .setTimes(id: s1.id, start: at("10:30"), end: at("10:45")), to: none, context: ctx)
    #expect(cs2.changes.first?.after.hourlyRate == nil && cs2.changes.first?.after.paid == false)
    #expect(cs2.changes.first?.after.rateSetByHand == true)
  }

  @Test func setRateMarksTheRateAsSetByHand() throws {
    let cs = try Timesheet.apply(.setRate(id: s1.id, hourlyRate: 65), to: day, context: ctx)
    #expect(cs.changes.first?.after.rateSetByHand == true)
    let list = applying(cs, to: day)
    let again = try Timesheet.apply(
      .setRate(id: s1.id, hourlyRate: 65), to: list, context: context())
    #expect(again.changes.isEmpty)
    let same = try Timesheet.apply(.setRate(id: s1.id, hourlyRate: 40), to: day, context: context())
    #expect(same.changes.count == 1)
    #expect(
      same.changes[0].diffs.contains {
        $0.field == .rateSetByHand && $0.old == "false" && $0.new == "true"
      })
    #expect(same.changes[0].after.edited)
  }

  @Test func moveToAnotherJobClearsAHandSetRate() throws {
    let list = try handSet(day, id: s2.id, rate: 99)
    let job = try Timesheet.apply(.move(id: s2.id, to: A), to: list, context: context())
    let moved = try #require(job.changes.first?.after)
    #expect(moved.hourlyRate == 40 && !moved.rateSetByHand)
    let sub = WorkTarget(jobID: jobB, subTaskID: testID(0x51))
    let subMove = try Timesheet.apply(.move(id: s2.id, to: sub), to: list, context: context())
    let kept = try #require(subMove.changes.first?.after)
    #expect(kept.hourlyRate == 99 && kept.rateSetByHand && kept.paid)
  }

  @Test func piecesAndMergesKeepAHandSetRate() throws {
    let list = try handSet(day, id: s1.id, rate: 65)
    let split = try Timesheet.apply(
      .split(id: s1.id, at: at("09:30")), to: list, context: context())
    #expect(
      split.changes.count == 2
        && split.changes.allSatisfy { $0.after.rateSetByHand && $0.after.hourlyRate == 65 })

    let mid = try Timesheet.apply(
      .setTimes(id: s1.id, start: at("10:30"), end: iso("2026-12-17T08:30:00Z")), to: list,
      context: context())
    let pieces = mid.changes.filter { $0.after.id == s1.id || $0.after.id == testID(102) }
    #expect(
      pieces.count == 2 && pieces.allSatisfy { $0.after.rateSetByHand && $0.after.hourlyRate == 65 }
    )

    var book = s1
    book.id = testID(50)
    book.start = s1.end
    book.end = at("10:30")
    book.hourlyRate = 65
    let merged = try Timesheet.apply(
      .merge(first: s1.id, second: book.id),
      to: [try #require(list.first { $0.id == s1.id }), book], context: context())
    #expect(merged.changes.first?.after.rateSetByHand == true)
    let flipped = try Timesheet.apply(
      .merge(first: book.id, second: s1.id),
      to: [book, try #require(list.first { $0.id == s1.id })].map {
        var x = $0
        if x.id == book.id {
          x.start = at("08:30")
          x.end = at("09:00")
        }
        return x
      }, context: context())
    #expect(flipped.changes.first?.after.rateSetByHand == true)
  }

  @Test func undoOfSetRateRestoresRateBookPricing() throws {
    let cs = try Timesheet.apply(.setRate(id: s1.id, hourlyRate: 65), to: day, context: ctx)
    let list = applying(cs, to: day)
    let undo = try Timesheet.undo(cs, current: list, context: context())
    let back = try #require(undo.changes.first?.after)
    #expect(back.hourlyRate == 40 && !back.rateSetByHand)
  }

  // MARK: Use the rate book again (Q10)

  /// `stretch` with `rate` typed by hand: the rate and the flag as `setRate` leaves them, but
  /// without the `edited` mark, so a test can see the edit set it.
  func pricedByHand(_ stretch: Stretch, rate: Decimal) -> Stretch {
    var byHand = stretch
    byHand.hourlyRate = rate
    byHand.rateSetByHand = true
    return byHand
  }

  @Test func useRateBookGivesAHandSetRateBackToTheRateBook() throws {
    // s1 is job A work at 09:00, where the book says $40.
    let byHand = pricedByHand(s1, rate: 60)
    #expect(byHand.amount == 60 && !byHand.edited)
    let cs = try Timesheet.apply(.useRateBook(id: s1.id), to: [byHand, s2, s3], context: ctx)
    #expect(cs.changes.count == 1 && cs.notices.isEmpty)
    let change = try #require(cs.changes.first)
    let back = change.after
    #expect(back.hourlyRate == 40 && back.paid && !back.rateSetByHand && back.edited)
    #expect(back.amount == 40)
    #expect(change.before == byHand)
    // Only the price, the flag and `edited` change: the time, the job and the kind stay.
    #expect(
      change.diffs == [
        FieldDiff(field: .hourlyRate, old: "60", new: "40"),
        FieldDiff(field: .rateSetByHand, old: "true", new: "false"),
        FieldDiff(field: .edited, old: "false", new: "true"),
      ])
    #expect(back.meta.modifiedAt == now && back.meta.modifiedBy == deviceB)
  }

  @Test func useRateBookPricesAtTheStretchsCurrentStart() throws {
    // The rate of this stretch was typed by hand, and its start now sits at 10:45, where job A's
    // book says $50. It gets the book's rate for where it starts now, not where it started once.
    var late = pricedByHand(s1, rate: 60)
    late.start = at("10:45")
    late.end = at("11:15")
    let cs = try Timesheet.apply(.useRateBook(id: late.id), to: [late], context: ctx)
    let back = try #require(cs.changes.first?.after)
    #expect(back.hourlyRate == 50 && back.paid && !back.rateSetByHand)
    #expect(back.start == at("10:45") && back.end == at("11:15"))
    #expect(back.amount == 25)  // half an hour at $50
  }

  @Test func useRateBookClearsTheFlagEvenWhenTheRatesMatch() throws {
    // The hand-set $40 is the book's $40, but the flag would still hold it through a start edit.
    let byHand = pricedByHand(s1, rate: 40)
    let cs = try Timesheet.apply(.useRateBook(id: s1.id), to: [byHand, s2, s3], context: ctx)
    #expect(cs.changes.count == 1)
    let change = try #require(cs.changes.first)
    #expect(
      change.diffs == [
        FieldDiff(field: .rateSetByHand, old: "true", new: "false"),
        FieldDiff(field: .edited, old: "false", new: "true"),
      ])
    #expect(change.after.hourlyRate == 40 && change.after.paid)
  }

  @Test func afterUseRateBookAStartEditRepricesByTheRateBook() throws {
    let list = try handSet(day, id: s1.id, rate: 60)
    let move = TimesheetEdit.setTimes(id: s1.id, start: at("10:30"), end: at("10:45"))
    // Set by hand, the start edit keeps the $60 (startEditKeepsAHandSetRate pins this).
    let kept = try Timesheet.apply(move, to: list, context: ctx)
    #expect(kept.changes.first?.after.hourlyRate == 60)
    // Back on the book, the same edit prices at the new start: job A's $50 from 10:30 (D6).
    let back = try Timesheet.apply(.useRateBook(id: s1.id), to: list, context: context())
    let repriced = try Timesheet.apply(move, to: applying(back, to: list), context: ctx)
    let moved = try #require(repriced.changes.first?.after)
    #expect(moved.hourlyRate == 50 && moved.paid && !moved.rateSetByHand)
  }

  @Test func useRateBookOnAStretchNotSetByHandChangesNothing() throws {
    // The same convention as settingTheSameRateChangesNothing: no changes, no notices, no error.
    let cs = try Timesheet.apply(.useRateBook(id: s1.id), to: day, context: ctx)
    #expect(cs.changes.isEmpty && cs.notices.isEmpty)
    // A saved price stays even when it is not the book's: only a hand-set rate goes back.
    var stale = s1
    stale.hourlyRate = 35
    let cs2 = try Timesheet.apply(.useRateBook(id: s1.id), to: [stale, s2, s3], context: ctx)
    #expect(cs2.changes.isEmpty && cs2.notices.isEmpty)
  }

  @Test func useRateBookOnAJobWithNoRateGivesNoRateAndNoPay() throws {
    var byHand = pricedByHand(s1, rate: 60)
    byHand.target = WorkTarget(jobID: testID(0xC))  // a job the rate book has never heard of
    let cs = try Timesheet.apply(.useRateBook(id: byHand.id), to: [byHand], context: ctx)
    let back = try #require(cs.changes.first?.after)
    #expect(back.hourlyRate == nil && !back.paid && !back.rateSetByHand && back.edited)
    #expect(back.amount == 0)
  }

  @Test func useRateBookLetsTheJobsBreakSwitchDecidePaid() throws {
    // Job A pays for breaks: s3 goes back to the book's $50 and is paid.
    let paidBreak = pricedByHand(s3, rate: 30)
    let a = try Timesheet.apply(.useRateBook(id: s3.id), to: [s1, s2, paidBreak], context: ctx)
    let backA = try #require(a.changes.first?.after)
    #expect(backA.hourlyRate == 50 && backA.paid && !backA.rateSetByHand)
    #expect(backA.amount == 25)  // half an hour at $50
    // Job B does not: the book's $24 comes back, and the break stays unpaid.
    var unpaid = pricedByHand(s3, rate: 30)
    unpaid.id = testID(40)
    unpaid.target = B
    unpaid.paid = false
    let b = try Timesheet.apply(.useRateBook(id: unpaid.id), to: [unpaid], context: ctx)
    let backB = try #require(b.changes.first?.after)
    #expect(backB.hourlyRate == 24 && !backB.paid && !backB.rateSetByHand)
    #expect(backB.amount == 0)
  }

  @Test func useRateBookOnAnOverrunStaysUnpaid() throws {
    // Job A pays for breaks, but an overrun is never paid (spec 5.3).
    var overrun = pricedByHand(s3, rate: 65)
    overrun.kind = .breakOverrun
    overrun.paid = false
    let cs = try Timesheet.apply(.useRateBook(id: overrun.id), to: [overrun], context: ctx)
    let back = try #require(cs.changes.first?.after)
    #expect(back.hourlyRate == 50 && !back.rateSetByHand && back.edited)
    #expect(!back.paid && back.amount == 0)
  }

  @Test func undoOfUseRateBookBringsBackTheHandSetRate() throws {
    let list = try handSet(day, id: s1.id, rate: 60)
    let handSetStretch = try #require(list.first { $0.id == s1.id })
    let cs = try Timesheet.apply(.useRateBook(id: s1.id), to: list, context: context())
    let undo = try Timesheet.undo(cs, current: applying(cs, to: list), context: context())
    let restored = try #require(undo.changes.first?.after)
    #expect(restored.hourlyRate == 60 && restored.paid && restored.rateSetByHand)
    #expect(restored.hasSameContent(as: handSetStretch))
  }

  @Test func useRateBookOnADeletedOrUnknownStretchThrows() {
    var dead = pricedByHand(s1, rate: 60)
    dead.meta.deletedAt = now
    #expect(throws: TimesheetError.notFound) {
      try Timesheet.apply(.useRateBook(id: dead.id), to: [dead, s2, s3], context: ctx)
    }
    #expect(throws: TimesheetError.notFound) {
      try Timesheet.apply(.useRateBook(id: testID(99)), to: day, context: ctx)
    }
  }

  // A stretch that cannot be edited is refused first, as `setRate` refuses it (`validateRange`),
  // whether or not its rate was set by hand. Each test shows what `setRate` says about the stretch
  // and then that `useRateBook` says the same.

  @Test(arguments: [true, false])
  func useRateBookRefusesAStretchThatEndsAfterNow(setByHand: Bool) {
    // "Now" is 20:00:00 UTC on the 17th, and this stretch ends one second later.
    var future = setByHand ? pricedByHand(s1, rate: 60) : s1
    future.start = iso("2026-12-17T19:30:00Z")
    future.end = iso("2026-12-17T20:00:01Z")
    #expect(throws: TimesheetError.endInFuture) {
      try Timesheet.apply(.setRate(id: future.id, hourlyRate: 65), to: [future], context: ctx)
    }
    #expect(throws: TimesheetError.endInFuture) {
      try Timesheet.apply(.useRateBook(id: future.id), to: [future], context: ctx)
    }
  }

  @Test(arguments: [true, false])
  func useRateBookRefusesAStretchUnderTheRunningTimer(setByHand: Bool) {
    // s1 ends at 10:00 local, and the timer's unsettled time starts at 09:30.
    let stretch = setByHand ? pricedByHand(s1, rate: 60) : s1
    let busy = context(lockedFrom: at("09:30"))
    #expect(throws: TimesheetError.overlapsRunningTimer) {
      try Timesheet.apply(.setRate(id: stretch.id, hourlyRate: 65), to: [stretch], context: busy)
    }
    #expect(throws: TimesheetError.overlapsRunningTimer) {
      try Timesheet.apply(.useRateBook(id: stretch.id), to: [stretch], context: busy)
    }
  }

  @Test(arguments: [true, false])
  func useRateBookRefusesAStretchWhoseEndIsNotAfterItsStart(setByHand: Bool) {
    var empty = setByHand ? pricedByHand(s1, rate: 60) : s1
    empty.end = empty.start
    #expect(throws: TimesheetError.endNotAfterStart) {
      try Timesheet.apply(.setRate(id: empty.id, hourlyRate: 65), to: [empty], context: ctx)
    }
    #expect(throws: TimesheetError.endNotAfterStart) {
      try Timesheet.apply(.useRateBook(id: empty.id), to: [empty], context: ctx)
    }
  }

  @Test func rateSetByHandIsAField() {
    let fields = Stretch.Field.allCases
    #expect(
      fields.firstIndex(of: .rateSetByHand) == fields.firstIndex(of: .hourlyRate).map { $0 + 1 })
    var t = s1
    t.rateSetByHand = true
    #expect(!s1.hasSameContent(as: t))
    #expect(t.value(of: .rateSetByHand) == "true" && s1.value(of: .rateSetByHand) == "false")
  }

  @Test func fieldValuesAreCanonical() {
    let s = s1
    #expect(s.value(of: .start) == "2026-12-16T17:00:00.000Z")
    #expect(s.value(of: .hourlyRate) == "40")
    #expect(s.value(of: .paid) == "true")
    #expect(s.value(of: .jobID) == jobA.uuidString)
    #expect(s.value(of: .projectID) == nil)
    #expect(s.value(of: .kind) == "work")
    #expect(s.value(of: .deletedAt) == nil)
    var t = s
    t.meta.modifiedAt = iso("2030-01-01T00:00:00Z")
    #expect(s.hasSameContent(as: t))
    t.paid = false
    #expect(!s.hasSameContent(as: t))
  }
}
