// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

let s0 = step(0, start(A))
let pomodoroCases: [EngineCase] = [
  .init(
    name: "work counts toward the chime", steps: [s0], now: 10, phase: .working,
    segs: [Seg(0, nil, w, "A")], endsAt: 25, pomodoros: 0),
  .init(
    name: "the chime starts a short break", steps: [s0], now: 27, phase: .onBreak,
    segs: [Seg(0, 25, w, "A"), Seg(25, nil, b, "A")], endsAt: 30, pomodoros: 1),
  .init(
    name: "overrun after the break", steps: [s0], now: 33, phase: .overrun,
    segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, nil, o, "A")], endsAt: nil, pomodoros: 1
  ),
  .init(
    name: "back ends the overrun", steps: [s0, step(34, .back)], now: 40, phase: .working,
    segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, 34, o, "A"), Seg(34, nil, w, "A")],
    endsAt: 59, pomodoros: 1),
  .init(
    name: "back ends a break early", steps: [s0, step(27, .back)], now: 28, phase: .working,
    segs: [Seg(0, 25, w, "A"), Seg(25, 27, b, "A"), Seg(27, nil, w, "A")], endsAt: 52, pomodoros: 1),
  .init(
    name: "back at the break's end leaves no overrun", steps: [s0, step(30, .back)], now: 31,
    phase: .working, segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, nil, w, "A")],
    endsAt: 55, pomodoros: 1),
  .init(
    name: "overrun still open at 29 minutes", steps: [s0], now: 59, phase: .overrun,
    segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, nil, o, "A")], endsAt: nil, pomodoros: 1
  ),
  .init(
    name: "30 minutes of overrun ends the session at the break's end", steps: [s0], now: 60,
    phase: .ended, segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A")], endsAt: nil, pomodoros: 1),
  .init(
    name: "keep going before the chime extends without a split", steps: [s0, step(20, .keepGoing)],
    now: 28, phase: .working, segs: [Seg(0, nil, w, "A")], endsAt: 30, pomodoros: 0),
  .init(
    name: "keep going at the chime splits at the chime", steps: [s0, step(25, .keepGoing)], now: 28,
    phase: .working, segs: [Seg(0, 25, w, "A"), Seg(25, nil, w, "A")], endsAt: 30, pomodoros: 0),
  .init(
    name: "late keep going cancels the break (Q1)", steps: [s0, step(27, .keepGoing)], now: 28,
    phase: .working, segs: [Seg(0, 25, w, "A"), Seg(25, nil, w, "A")], endsAt: 32, pomodoros: 0),
  .init(
    name: "keep going in overrun acts as back (Q1)", steps: [s0, step(33, .keepGoing)], now: 34,
    phase: .working,
    segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, 33, o, "A"), Seg(33, nil, w, "A")],
    endsAt: 58, pomodoros: 1),
  .init(
    name: "the fourth break is long",
    steps: [s0, step(30, .back), step(60, .back), step(90, .back)], now: 116, phase: .onBreak,
    segs: [
      Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, 55, w, "A"), Seg(55, 60, b, "A"),
      Seg(60, 85, w, "A"), Seg(85, 90, b, "A"), Seg(90, 115, w, "A"), Seg(115, nil, b, "A"),
    ], endsAt: 130, pomodoros: 4),
  .init(
    name: "stop during work", steps: [s0, step(12, stopped)], now: 20, phase: .ended,
    segs: [Seg(0, 12, w, "A")], endsAt: nil, pomodoros: 0),
  .init(
    name: "stop during overrun keeps it up to the stop (Q5)", steps: [s0, step(40, stopped)],
    now: 41, phase: .ended, segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, 40, o, "A")],
    endsAt: nil, pomodoros: 1),
  .init(
    name: "actions after stop are ignored", steps: [s0, step(12, stopped), step(15, .back)],
    now: 20, phase: .ended, segs: [Seg(0, 12, w, "A")], endsAt: nil, pomodoros: 0),
  .init(
    name: "two backs in the same millisecond act once",
    steps: [s0, step(27, .back), step(27, .back)], now: 28, phase: .working,
    segs: [Seg(0, 25, w, "A"), Seg(25, 27, b, "A"), Seg(27, nil, w, "A")], endsAt: 52, pomodoros: 1),
  .init(
    name: "an action dated after now is ignored (Review Focus 2)",
    steps: [s0, step(12, stopped, recordedAt: 5)], now: 10, phase: .working,
    segs: [Seg(0, nil, w, "A")], endsAt: 25, pomodoros: 0),
]

@Test(arguments: pomodoroCases) func pomodoroCycle(_ c: EngineCase) { check(c) }

@Test func settlingIdsAndChimes() {
  let scenario = Scenario(steps: [s0])
  let s = scenario.snapshot(at: 27)
  #expect(s.segments.map(\.isSettled) == [true, false])
  #expect(s.settledThrough == scenario.t0.addingTimeInterval(25 * 60))
  #expect(
    s.segments[1].id
      == StableID.derive(
        from: Scenario.sessionID, purpose: .segment,
        index: scenario.t0.addingTimeInterval(25 * 60).millis))
  #expect(s.nextChime == Chime(kind: .breakEnd, at: scenario.t0.addingTimeInterval(30 * 60)))
  #expect(TimerEngine.snapshot(actions: [], now: scenario.t0) == .idle)
}

let ny = "America/New_York"

@Test func zoneOfAnActionThatOpensASegment() {
  let scenario = Scenario(steps: [s0, step(27, .back, zone: ny)])
  let s = scenario.snapshot(at: 28)
  #expect(s.segments.map(\.timeZoneID) == [la, la, ny])
}

@Test func transitionSegmentsTakeTheLatestAppliedActionsZone() {
  // keepGoing while working opens no segment but is applied: the chime break and overrun use its zone.
  let scenario = Scenario(steps: [
    s0, step(20, .keepGoing, zone: ny), step(21, .back, zone: "Asia/Tokyo"),
  ])
  let s = scenario.snapshot(at: 40)
  #expect(s.segments.map(\.kind) == [w, b, o])
  #expect(s.segments.map(\.timeZoneID) == [la, ny, ny])
  // An ignored action (back while working) doesn't change the zone.
  let ignored = Scenario(steps: [s0, step(10, .back, zone: "Asia/Tokyo")]).snapshot(at: 27)
  #expect(ignored.segments.map(\.timeZoneID) == [la, la])
}

@Test func recordedAtBreaksTiesBetweenActionsAtTheSameInstant() {
  let startsAFirst = Scenario(steps: [
    step(0, start(A), recordedAt: 1), step(0, start(B), recordedAt: 2),
  ])
  let startsBFirst = Scenario(steps: [
    step(0, start(A), recordedAt: 2), step(0, start(B), recordedAt: 1),
  ])
  #expect(startsAFirst.snapshot(at: 10).target == A)
  #expect(startsBFirst.snapshot(at: 10).target == B)

  // On a chime break: keepGoing first cancels the break; back first ends it.
  let keepFirst = Scenario(steps: [
    s0, step(27, .keepGoing, recordedAt: 27.1), step(27, .back, recordedAt: 27.2),
  ])
  let backFirst = Scenario(steps: [
    s0, step(27, .keepGoing, recordedAt: 27.2), step(27, .back, recordedAt: 27.1),
  ])
  #expect(keepFirst.segs(keepFirst.snapshot(at: 28)) == [Seg(0, 25, w, "A"), Seg(25, nil, w, "A")])
  #expect(
    backFirst.segs(backFirst.snapshot(at: 28)) == [
      Seg(0, 25, w, "A"), Seg(25, 27, b, "A"), Seg(27, nil, w, "A"),
    ])
}

@Test func idBreaksTiesWhenTimesAreEqual() {
  let at = iso("2026-12-16T17:00:00Z")
  func startAction(_ n: Int, _ target: WorkTarget) -> TimerAction {
    TimerAction(
      id: testID(n), sessionID: Scenario.sessionID, effectiveAt: at, recordedAt: at,
      deviceID: deviceA, timeZoneID: la,
      kind: .start(target: target, targetPomodoro: true, sessionPomodoro: true, settings: .standard)
    )
  }
  let low = startAction(1, A)
  let high = startAction(2, B)
  let now = at.addingTimeInterval(60)
  let forward = TimerEngine.snapshot(actions: [low, high], now: now)
  let reversed = TimerEngine.snapshot(actions: [high, low], now: now)
  #expect(forward == reversed)
  #expect(forward.target == A)  // the lower id is applied first
}
