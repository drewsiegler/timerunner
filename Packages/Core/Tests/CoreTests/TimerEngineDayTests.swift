// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

@Suite struct TimerEngineDayTests {
  @Test func workAcrossMidnightSplitsIntoASettledPieceAndAnOpenOne() {
    let sc = Scenario(t0: iso("2026-12-17T07:50:00Z"), steps: [step(0, start(B))])
    let s = sc.snapshot(at: 30)
    #expect(sc.segs(s) == [Seg(0, 10, w, "B"), Seg(10, nil, w, "B")])
    #expect(s.segments.map(\.isSettled) == [true, false])
    #expect(s.settledThrough == iso("2026-12-17T08:00:00Z"))
    #expect(s.nextTransitionAt == iso("2026-12-18T08:00:00Z"))
  }
  @Test func breakPiecesStayUnsettledWhileTheBreakIsOpen() {
    let sc = Scenario(t0: iso("2026-12-17T07:32:00Z"), steps: [step(0, start(A))])
    let s = sc.snapshot(at: 29)  // break 07:57–08:02, split at 08:00
    #expect(sc.segs(s) == [Seg(0, 25, w, "A"), Seg(25, 28, b, "A"), Seg(28, nil, b, "A")])
    #expect(s.segments.map(\.isSettled) == [true, false, false])
  }
  @Test func daylightSavingUsesRealElapsedTime() {
    let spring = Scenario(
      t0: iso("2026-03-08T09:30:00Z"), steps: [step(0, start(B)), step(60, stopped)])
    #expect(
      spring.snapshot(at: 61).segments.map { Millis.between($0.start, $0.end!) } == [3_600_000])
    let fall = Scenario(
      t0: iso("2026-11-01T07:30:00Z"), steps: [step(0, start(B)), step(120, stopped)])
    #expect(fall.snapshot(at: 121).segments.count == 1)
  }
  @Test func santiagoSplitsWhereItsDayReallyStarts() {
    let sc = Scenario(
      t0: iso("2026-09-06T03:30:00Z"),
      steps: [
        step(0, start(B), zone: "America/Santiago"), step(60, stopped, zone: "America/Santiago"),
      ])
    #expect(
      sc.snapshot(at: 61).segments.map(\.start)
        == [iso("2026-09-06T03:30:00Z"), iso("2026-09-06T04:00:00Z")])
  }
  @Test func zoneComesFromTheOpeningAction() {
    let sc = Scenario(steps: [
      step(0, start(B)), step(30, switchTo(AX), zone: "America/New_York"),
    ])
    #expect(sc.snapshot(at: 31).segments.map(\.timeZoneID) == [la, "America/New_York"])
  }
  @Test func seventyTwoHourForgottenTimer() {  // Review Focus 3
    let sc = Scenario(steps: [step(0, start(B))])
    let s = sc.snapshot(at: 72 * 60)
    #expect(s.segments.count == 4)
    #expect(s.segments.map(\.isSettled) == [true, true, true, false])
  }
  @Test(arguments: daylightSavingDays)
  func workAcrossMidnightOnADaylightSavingDaySplitsAtTheRealMidnight(_ day: DaylightSavingDay)
    throws
  {
    // Job B has Pomodoro off, so work runs as one stretch from `start` to `stop` (UTC instants,
    // 00:30 local in Los Angeles on both days). The split is at the real local midnight.
    let first = iso(day.start)
    let minutes = iso(day.stop).timeIntervalSince(first) / 60
    let sc = Scenario(t0: first, steps: [step(0, start(B)), step(minutes, stopped)])
    let snapshot = sc.snapshot(at: minutes + 10)
    #expect(snapshot.phase == .ended)
    #expect(sc.segs(snapshot) == day.pieces.map { Seg($0.from, $0.to, w, "B") })
    let lengths = snapshot.segments.map { piece in
      piece.end.map { Millis.between(piece.start, $0) }
    }
    #expect(lengths == day.pieces.map { Optional($0.millis) })
    let dates = snapshot.segments.map {
      LocalTime.date(of: $0.start, in: $0.timeZoneID).description
    }
    #expect(dates == day.pieces.map(\.date))
  }

  @Test func nextTransitionTimes() {
    let a = Scenario(steps: [step(0, start(A))])
    #expect(a.minute(a.snapshot(at: 10).nextTransitionAt) == 25)
    #expect(a.minute(a.snapshot(at: 33).nextTransitionAt) == 60)
  }
  @Test func aTimerStretchIsNotSetByHand() throws {
    let sc = Scenario(steps: [step(0, start(A))])
    let settled = try #require(sc.snapshot(at: 27).segments.first)
    let stretch = try #require(
      Stretch(
        settled: settled, price: Price(hourlyRate: 40, paid: true), now: sc.date(27),
        device: deviceA))
    #expect(stretch.hourlyRate == 40 && !stretch.rateSetByHand)
  }
  @Test func clampAndMaterialize() throws {
    let sc = Scenario(steps: [step(0, start(A))])
    let s = sc.snapshot(at: 27)
    let t = { sc.t0.addingTimeInterval($0 * 60) }
    #expect(TimerEngine.clamp(t(20), snapshot: s, now: t(27)) == t(25))
    #expect(TimerEngine.clamp(t(30), snapshot: s, now: t(27)) == t(27))
    let stretch = try #require(
      Stretch(
        settled: s.segments[0], price: Price(hourlyRate: 40, paid: true), now: t(27),
        device: deviceA))
    #expect(
      Stretch(
        settled: s.segments[1], price: Price(hourlyRate: 40, paid: true), now: t(27),
        device: deviceA) == nil)
    #expect(s.lockedFrom == t(25))
    #expect(
      stretch.id == s.segments[0].id && stretch.source == .timer && !stretch.edited
        && stretch.millis == 1_500_000)
  }

  /// The closed overrun of a session that went five minutes over its break before the user came back.
  func closedOverrun(_ sc: Scenario) throws -> Segment {
    try #require(sc.snapshot(at: 40).segments.first { $0.kind == .breakOverrun })
  }

  @Test func anOverrunIsNeverPaidWhateverThePrice() throws {
    // Spec 5.3. A price that says paid, from a caller that got it wrong, must not pay an overrun.
    let sc = Scenario(steps: [step(0, start(A)), step(34, .back)])
    let overrun = try closedOverrun(sc)
    let stretch = try #require(
      Stretch(
        settled: overrun, price: Price(hourlyRate: 40, paid: true), now: sc.date(40),
        device: deviceA))
    #expect(!stretch.paid && stretch.amount == 0)
    #expect(stretch.hourlyRate == 40 && stretch.millis == 240_000)  // the rate is kept, unpaid
    // A stretch that arrives marked paid anyway, from synced data, still earns nothing. Work does.
    var marked = stretch
    marked.paid = true
    #expect(marked.amount == 0)
    marked.kind = .work
    #expect(marked.amount == Money.amount(hourlyRate: 40, millis: 240_000))
  }

  @Test func anEngineOverrunIsUnpaidEndToEnd() throws {
    // Job A pays breaks, at $40 an hour. The engine's overrun goes through Pricing and then
    // Stretch(settled:), the way phase 2's TimerService will save it.
    let sc = Scenario(steps: [step(0, start(A)), step(34, .back)])
    let overrun = try closedOverrun(sc)
    let book = RateBook([
      RatePeriod(
        id: testID(1), owner: .job(jobA), effectiveFrom: nil, hourlyRate: 40, meta: meta(sc.t0))
    ])
    let price = Pricing.price(
      kind: overrun.kind, target: overrun.target, start: overrun.start, rates: book,
      breaksPaid: breaksPaidBook(paid: overrun.target.jobID))
    let stretch = try #require(
      Stretch(settled: overrun, price: price, now: sc.date(40), device: deviceA))
    #expect(stretch.kind == .breakOverrun && !stretch.paid && stretch.amount == 0)
    #expect(stretch.hourlyRate == 40)
  }
}

/// A day when the clocks change, and the work that crosses its midnight. The pieces are in
/// minutes after `start`, with their length in milliseconds and the local date each is counted on.
struct DaylightSavingDay: Sendable, CustomTestStringConvertible {
  struct Piece: Sendable {
    var from: Double
    var to: Double
    var millis: Millis
    var date: String
  }

  var name: String
  var start: String
  var stop: String
  var pieces: [Piece]
  var testDescription: String { name }
}

let daylightSavingDays: [DaylightSavingDay] = [
  // 2026-11-01 has 25 hours: 00:30 that day to 00:30 the next is 25 hours of work.
  DaylightSavingDay(
    name: "the 25-hour day, 2026-11-01", start: "2026-11-01T07:30:00Z",
    stop: "2026-11-02T08:30:00Z",
    pieces: [
      .init(from: 0, to: 1470, millis: 88_200_000, date: "2026-11-01"),
      .init(from: 1470, to: 1500, millis: 1_800_000, date: "2026-11-02"),
    ]),
  // 2026-03-08 has 23 hours: 00:30 that day to 00:30 the next is 23 hours of work.
  DaylightSavingDay(
    name: "the 23-hour day, 2026-03-08", start: "2026-03-08T08:30:00Z",
    stop: "2026-03-09T07:30:00Z",
    pieces: [
      .init(from: 0, to: 1350, millis: 81_000_000, date: "2026-03-08"),
      .init(from: 1350, to: 1380, millis: 1_800_000, date: "2026-03-09"),
    ]),
]
