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
  @Test func nextTransitionTimes() {
    let a = Scenario(steps: [step(0, start(A))])
    #expect(a.minute(a.snapshot(at: 10).nextTransitionAt) == 25)
    #expect(a.minute(a.snapshot(at: 33).nextTransitionAt) == 60)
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
}
