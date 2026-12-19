// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

/// The break-pay history in the timesheet edits (Drew, 2026-12-19, deciding Q2). An edit that prices
/// a stretch asks the history at the stretch's start, so turning a job's setting on or off today
/// never changes what an old break is judged by. Edits that do not re-price keep the stored flag.
@Suite struct BreaksPaidHistoryTests {
  // MARK: Fixtures

  /// "HH:mm" local time on Dec 16 in Los Angeles (UTC = local + 8 h).
  func at(_ hhmm: String) -> Date { iso("2026-12-16T\(hhmm):00Z").addingTimeInterval(8 * 3600) }

  func later(_ date: Date, minutes: Int) -> Date { date.addingTimeInterval(Double(minutes) * 60) }

  let now = iso("2026-12-17T20:00:00Z")

  /// Job A pays 60 an hour, so a paid minute is worth exactly 1. Job B pays 30 an hour.
  var rates: RateBook {
    func period(_ n: Int, _ job: UUID, _ hourly: Decimal) -> RatePeriod {
      RatePeriod(
        id: testID(n), owner: .job(job), effectiveFrom: nil, hourlyRate: hourly,
        meta: meta(iso("2026-01-01T00:00:00Z")))
    }
    return RateBook([period(1, jobA, 60), period(2, jobB, 30)])
  }

  func entry(_ n: Int, from: Date?, _ paid: Bool) -> BreaksPaidPeriod {
    BreaksPaidPeriod(
      id: testID(0x100 + n), jobID: jobA, effectiveFrom: from, breaksPaid: paid,
      meta: meta(iso("2026-01-01T00:00:00Z")))
  }

  /// Job A's breaks were not paid, and are paid from 12:00.
  var turnedOn: BreaksPaidBook {
    BreaksPaidBook([entry(1, from: nil, false), entry(2, from: at("12:00"), true)])
  }

  /// Job A's breaks were paid, and are not paid from 12:00.
  var turnedOff: BreaksPaidBook {
    BreaksPaidBook([entry(1, from: nil, true), entry(2, from: at("12:00"), false)])
  }

  func apply(
    _ edit: TimesheetEdit, to list: [Stretch], _ book: BreaksPaidBook
  ) throws -> ChangeSet {
    let context = EditContext(
      rates: rates, breaksPaid: book, lockedFrom: nil, now: now, device: deviceB, shortBreak: 300,
      makeID: sequentialIDs(from: 101))
    return try Timesheet.apply(edit, to: list, context: context)
  }

  /// A saved stretch, as the timer or an earlier edit left it.
  func saved(
    _ n: Int, _ kind: Stretch.Kind, _ target: WorkTarget = A, at start: Date, minutes: Int = 5,
    paid: Bool, rate: Decimal = 60, byHand: Bool = false
  ) -> Stretch {
    Stretch(
      id: testID(n), sessionID: nil, target: target, kind: kind, start: start,
      end: later(start, minutes: minutes), timeZoneID: la, paid: paid, hourlyRate: rate,
      source: .timer, edited: false, needsReview: false, meta: meta(start), rateSetByHand: byHand)
  }

  func after(_ cs: ChangeSet, _ id: UUID) throws -> Stretch {
    try #require(cs.changes.first { $0.after.id == id }?.after)
  }

  // MARK: The Q2 case, in both directions

  @Test func turnedOnTodayAnOldBreakStaysUnpaidWhenItsStartMoves() throws {
    // The break was unpaid when it was made. The setting was turned on at 12:00 afterwards.
    let old = saved(1, .breakTime, at: at("09:00"), paid: false)
    let cs = try apply(
      .setTimes(id: old.id, start: at("09:01"), end: at("09:05")), to: [old], turnedOn)
    let edited = try after(cs, old.id)
    #expect(!edited.paid && edited.hourlyRate == 60)
  }

  @Test func turnedOffTodayAnOldPaidBreakStaysPaidWhenItsStartMoves() throws {
    let old = saved(1, .breakTime, at: at("09:00"), paid: true)
    let cs = try apply(
      .setTimes(id: old.id, start: at("09:01"), end: at("09:05")), to: [old], turnedOff)
    #expect(try after(cs, old.id).paid)
  }

  // MARK: Edits that re-price ask the history at the stretch's start

  @Test func aBreakAddedUsesTheSettingAtItsStart() throws {
    // 11:55 to 12:00 starts before the change. 12:00 to 12:05 starts exactly at it.
    let cases: [(start: String, end: String, paid: Bool)] = [
      ("10:00", "10:05", false), ("11:55", "12:00", false), ("12:00", "12:05", true),
      ("13:00", "13:05", true),
    ]
    for c in cases {
      let cs = try apply(
        .add(target: A, kind: .breakTime, start: at(c.start), end: at(c.end), timeZoneID: la),
        to: [], turnedOn)
      let added = try #require(cs.changes.first?.after)
      #expect(added.paid == c.paid, "break at \(c.start)")
    }
  }

  @Test func aBreakStartingBeforeAChangeIsUnpaidForItsWholeLength() throws {
    let cs = try apply(
      .add(target: A, kind: .breakTime, start: at("11:58"), end: at("12:03"), timeZoneID: la),
      to: [], turnedOn)
    #expect(cs.changes.count == 1)
    let added = try #require(cs.changes.first?.after)
    #expect(!added.paid && added.amount == 0)
  }

  @Test func movingTheStartAcrossAChangeRePricesAtTheNewStart() throws {
    let morning = saved(1, .breakTime, at: at("09:00"), paid: false)
    let toAfternoon = try apply(
      .setTimes(id: morning.id, start: at("13:00"), end: at("13:05")), to: [morning], turnedOn)
    #expect(try after(toAfternoon, morning.id).paid)
    let afternoon = saved(2, .breakTime, at: at("13:00"), paid: true)
    let toMorning = try apply(
      .setTimes(id: afternoon.id, start: at("09:00"), end: at("09:05")), to: [afternoon], turnedOn)
    #expect(try !after(toMorning, afternoon.id).paid)
  }

  @Test func movingToAnotherJobUsesThatJobsSettingAtTheStart() throws {
    // Job B has no entry, so a break moved there is unpaid.
    let inA = saved(1, .breakTime, at: at("13:00"), paid: true)
    let toB = try apply(.move(id: inA.id, to: B), to: [inA], turnedOn)
    let movedToB = try after(toB, inA.id)
    #expect(movedToB.hourlyRate == 30 && !movedToB.paid)
    // Job A pays from 12:00, so a break moved there is paid or not by where it starts.
    let afternoonInB = saved(2, .breakTime, B, at: at("13:00"), paid: false, rate: 30)
    let toAAfternoon = try apply(.move(id: afternoonInB.id, to: A), to: [afternoonInB], turnedOn)
    let afternoonInA = try after(toAAfternoon, afternoonInB.id)
    #expect(afternoonInA.hourlyRate == 60 && afternoonInA.paid)
    let morningInB = saved(3, .breakTime, B, at: at("09:00"), paid: false, rate: 30)
    let toAMorning = try apply(.move(id: morningInB.id, to: A), to: [morningInB], turnedOn)
    let morningInA = try after(toAMorning, morningInB.id)
    #expect(morningInA.hourlyRate == 60 && !morningInA.paid)
  }

  @Test func everyRePricingEditJudgesABreakStraddlingAChangeByItsStart() throws {
    // 11:58 to 12:03 starts before the change at 12:00, so none of these may come out paid.
    let start = at("11:58")
    let end = at("12:03")

    let late = saved(1, .breakTime, at: at("13:00"), paid: true)
    let movedStart = try apply(.setTimes(id: late.id, start: start, end: end), to: [late], turnedOn)
    #expect(try !after(movedStart, late.id).paid)

    let work = saved(2, .work, at: start, paid: true)
    let asBreak = try apply(.setKind(id: work.id, kind: .breakTime), to: [work], turnedOn)
    #expect(try !after(asBreak, work.id).paid)

    let plain = saved(3, .breakTime, at: start, paid: false)
    let typed = try apply(.setRate(id: plain.id, hourlyRate: 70), to: [plain], turnedOn)
    #expect(try !after(typed, plain.id).paid)

    let byHand = saved(4, .breakTime, at: start, paid: false, rate: 99, byHand: true)
    let fromBook = try apply(.useRateBook(id: byHand.id), to: [byHand], turnedOn)
    #expect(try !after(fromBook, byHand.id).paid)

    let inB = saved(5, .breakTime, B, at: start, paid: false, rate: 30)
    let movedJob = try apply(.move(id: inB.id, to: A), to: [inB], turnedOn)
    #expect(try !after(movedJob, inB.id).paid)
  }

  @Test func turningWorkIntoABreakUsesTheSettingAtItsStart() throws {
    let morning = saved(1, .work, at: at("09:00"), paid: true)
    let afternoon = saved(2, .work, at: at("13:00"), paid: true)
    let early = try apply(.setKind(id: morning.id, kind: .breakTime), to: [morning], turnedOn)
    #expect(try !after(early, morning.id).paid)
    let late = try apply(.setKind(id: afternoon.id, kind: .breakTime), to: [afternoon], turnedOn)
    #expect(try after(late, afternoon.id).paid)
    // A break turned into work is paid whatever the setting says, because it has a rate.
    let aBreak = saved(3, .breakTime, at: at("09:00"), paid: false)
    let work = try apply(.setKind(id: aBreak.id, kind: .work), to: [aBreak], turnedOn)
    #expect(try after(work, aBreak.id).paid)
  }

  @Test func typingARateUsesTheSettingAtTheStart() throws {
    let morning = saved(1, .breakTime, at: at("09:00"), paid: false)
    let afternoon = saved(2, .breakTime, at: at("13:00"), paid: true)
    let early = try apply(
      .setRate(id: morning.id, hourlyRate: 70), to: [morning], turnedOn)
    let earlyBreak = try after(early, morning.id)
    #expect(!earlyBreak.paid && earlyBreak.rateSetByHand)
    let late = try apply(
      .setRate(id: afternoon.id, hourlyRate: 70), to: [afternoon], turnedOn)
    let lateBreak = try after(late, afternoon.id)
    #expect(lateBreak.paid && lateBreak.rateSetByHand)
    let none = try apply(
      .setRate(id: afternoon.id, hourlyRate: nil), to: [afternoon], turnedOn)
    #expect(try !after(none, afternoon.id).paid)
  }

  @Test func givingTheRateBookBackUsesTheSettingAtTheStart() throws {
    let afternoon = saved(1, .breakTime, at: at("13:00"), paid: false, rate: 99, byHand: true)
    let morning = saved(2, .breakTime, at: at("09:00"), paid: true, rate: 99, byHand: true)
    let late = try apply(.useRateBook(id: afternoon.id), to: [afternoon], turnedOn)
    let lateBreak = try after(late, afternoon.id)
    #expect(lateBreak.hourlyRate == 60 && lateBreak.paid && !lateBreak.rateSetByHand)
    let early = try apply(.useRateBook(id: morning.id), to: [morning], turnedOn)
    let earlyBreak = try after(early, morning.id)
    #expect(earlyBreak.hourlyRate == 60 && !earlyBreak.paid && !earlyBreak.rateSetByHand)
  }

  // MARK: Edits that do not re-price keep what was saved

  @Test func editsThatDoNotRePriceKeepTheStoredFlag() throws {
    // The history says unpaid at 13:00, but this break was saved as paid. Nothing here re-prices it.
    let kept = saved(1, .breakTime, at: at("13:00"), paid: true)
    let shorter = try apply(
      .setTimes(id: kept.id, start: kept.start, end: at("13:04")), to: [kept], turnedOff)
    #expect(try after(shorter, kept.id).paid)
    let split = try apply(.split(id: kept.id, at: at("13:02")), to: [kept], turnedOff)
    #expect(split.changes.count == 2 && split.changes.allSatisfy { $0.after.paid })
    let deleted = try apply(.delete(id: kept.id), to: [kept], turnedOff)
    let gone = try after(deleted, kept.id)
    let restored = try apply(.restore(id: kept.id), to: [gone], turnedOff)
    #expect(try after(restored, kept.id).paid)
  }

  @Test func aBackdatedEntryLeavesSavedStretchesAloneUntilTheyAreRePriced() throws {
    let work = saved(1, .work, at: at("08:00"), minutes: 60, paid: true)
    let aBreak = saved(2, .breakTime, at: at("13:00"), paid: true)
    // An entry that says unpaid from 12:30 was added after both were saved.
    let book = BreaksPaidBook([entry(1, from: nil, true), entry(2, from: at("12:30"), false)])
    let first = try apply(
      .setTimes(id: work.id, start: work.start, end: at("09:05")), to: [work, aBreak], book)
    #expect(first.changes.map(\.after.id) == [work.id])
    let second = try apply(
      .setTimes(id: aBreak.id, start: at("13:01"), end: at("13:05")), to: [work, aBreak], book)
    #expect(try !after(second, aBreak.id).paid)
  }

  // MARK: The break cap, a hand-set rate and midnight

  @Test func theCapFollowsTheHistory() throws {
    func paidAmount(from start: String, to end: String) throws -> Decimal {
      let cs = try apply(
        .add(target: A, kind: .breakTime, start: at(start), end: at(end), timeZoneID: la),
        to: [], turnedOn)
      return cs.changes.map(\.after.amount).reduce(0, +)
    }
    // A 20-minute break is 5 paid minutes and 15 of unpaid overrun. The setting decides the 5.
    #expect(try paidAmount(from: "10:00", to: "10:20") == 0)
    #expect(try paidAmount(from: "13:00", to: "13:20") == 5)
  }

  @Test func aHandSetRateStretchMovedAcrossAChangeKeepsItsFlag() throws {
    let typed = saved(1, .breakTime, at: at("09:00"), paid: false, rate: 99, byHand: true)
    let cs = try apply(
      .setTimes(id: typed.id, start: at("13:00"), end: at("13:05")), to: [typed], turnedOn)
    let moved = try after(cs, typed.id)
    #expect(moved.hourlyRate == 99 && !moved.paid)
  }

  @Test func aBreakAcrossMidnightKeepsOneFlag() throws {
    // The setting changes at local midnight. The break starts two minutes before it.
    let midnight = iso("2026-12-17T08:00:00Z")
    let book = BreaksPaidBook([entry(1, from: nil, false), entry(2, from: midnight, true)])
    let start = iso("2026-12-17T07:58:00Z")
    let cs = try apply(
      .add(
        target: A, kind: .breakTime, start: start, end: iso("2026-12-17T08:03:00Z"),
        timeZoneID: la),
      to: [], book)
    #expect(cs.changes.count == 2)
    #expect(cs.changes.map(\.after.start).sorted() == [start, midnight])
    #expect(cs.changes.allSatisfy { !$0.after.paid })
  }
}
