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
    name: "stop during overrun drops it, like the auto-end (Q5, Drew)",
    steps: [s0, step(40, stopped)], now: 41, phase: .ended,
    segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A")], endsAt: nil, pomodoros: 1),
  .init(
    name: "stop during a break keeps it up to the stop: only an overrun is dropped (Q5)",
    steps: [s0, step(27, stopped)], now: 28, phase: .ended,
    segs: [Seg(0, 25, w, "A"), Seg(25, 27, b, "A")], endsAt: nil, pomodoros: 1),
  .init(
    name: "stop 1 ms into an overrun drops it (Q5)", steps: [s0, step(30 + 0.001 / 60, stopped)],
    now: 31, phase: .ended, segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A")], endsAt: nil,
    pomodoros: 1),
  .init(
    name: "stop at the auto-end limit is the auto-end (Q5)", steps: [s0, step(60, stopped)],
    now: 61, phase: .ended, segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A")], endsAt: nil,
    pomodoros: 1),
  .init(
    name: "stop during the overrun after a long break drops it too (Q5)",
    steps: [s0, step(30, .back), step(60, .back), step(90, .back), step(140, stopped)], now: 141,
    phase: .ended,
    segs: [
      Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, 55, w, "A"), Seg(55, 60, b, "A"),
      Seg(60, 85, w, "A"), Seg(85, 90, b, "A"), Seg(90, 115, w, "A"), Seg(115, 130, b, "A"),
    ], endsAt: nil, pomodoros: 4),
  .init(
    name: "stop during the overrun after a break taken by hand drops it too (Q5)",
    steps: [s0, step(10, .takeBreak), step(30, stopped)], now: 31, phase: .ended,
    segs: [Seg(0, 10, w, "A"), Seg(10, 15, b, "A")], endsAt: nil, pomodoros: 0),
  .init(
    name: "an overrun closed by a pause keeps its stretch when the session is stopped later (Q5)",
    steps: [s0, step(35, .pause), step(40, stopped)], now: 41, phase: .ended,
    segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, 35, o, "A")], endsAt: nil,
    pomodoros: 1),
  .init(
    name: "an overrun closed by back keeps its stretch when the session is stopped later (Q5)",
    steps: [s0, step(34, .back), step(50, stopped)], now: 51, phase: .ended,
    segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, 34, o, "A"), Seg(34, 50, w, "A")],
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

@Test func aStopDuringAnOverrunLeavesWhatTheAutoEndLeaves() {
  // The overrun began at minute 30, when the break was scheduled to end, so its limit is minute 60.
  let auto = Scenario(steps: [s0]).snapshot(at: 61)
  #expect(auto.phase == .ended)
  #expect(auto.endedAt == Scenario(steps: [s0]).date(30))
  // Whenever the stop comes, from 1 ms into the overrun to the limit itself, the snapshot is the
  // auto-end's: the overrun is gone and the session ended at the break's scheduled end. Only
  // `lastEffectiveAt` can differ, because the stop is an applied action and the auto-end is not.
  for stopAt in [30 + 0.001 / 60, 30.5, 31, 45, 59, 60 - 0.001 / 60, 60] {
    let scenario = Scenario(steps: [s0, step(stopAt, stopped)])
    let afterStop = scenario.snapshot(at: 61)
    var expected = auto
    expected.lastEffectiveAt = afterStop.lastEffectiveAt
    #expect(afterStop == expected, "a stop at minute \(stopAt)")
  }
}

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

@Test func aSupersededStopDuringAnOverrunDropsItLikeAUserStop() {
  // A sync conflict's stop is a stop like any other (R23): the overrun goes and the session ends
  // at the break's scheduled end. The break ends at minute 30, so when a sync conflict cuts the
  // timer at 33, inside the dropped overrun, the break at the overrun's start is the stretch that
  // is flagged, as when the cut falls exactly at 30 (Ruling 65, spec section 6: both timers'
  // stretches are flagged).
  let scenario = Scenario(steps: [s0, step(33, .stop(reason: .superseded))])
  let s = scenario.snapshot(at: 34)
  #expect(s.phase == .ended)
  #expect(scenario.segs(s) == [Seg(0, 25, w, "A"), Seg(25, 30, b, "A")])
  #expect(s.endedAt == scenario.date(30))
  #expect(s.segments.map(\.needsReview) == [false, true])
}

@Test func aSupersededStopInsideAnOverrunFlagsTheBreakItFollowed() {
  // The break ended at minute 30, where the overrun began, and a sync conflict cuts the timer
  // 5 minutes into the overrun. The overrun goes, and the break, now the last stretch the timer
  // keeps, is flagged "needs review" (spec section 6: both timers' stretches are flagged).
  let scenario = Scenario(steps: [s0, step(35, .stop(reason: .superseded))])
  let s = scenario.snapshot(at: 36)
  #expect(s.phase == .ended)
  #expect(scenario.segs(s) == [Seg(0, 25, w, "A"), Seg(25, 30, b, "A")])
  #expect(s.endedAt == scenario.date(30))
  #expect(s.segments.map(\.needsReview) == [false, true])
}

@Test func aSupersededStopFlagsTheBreakWhereverTheCutFallsInTheOverrun() {
  // From 1 ms into the overrun to 1 ms before its limit at minute 60 (a stop at the limit comes
  // after the auto-end has ended the session, so it changes nothing).
  for cut in [30 + 0.001 / 60, 35, 59, 60 - 0.001 / 60] {
    let scenario = Scenario(steps: [s0, step(cut, .stop(reason: .superseded))])
    let s = scenario.snapshot(at: 61)
    #expect(scenario.segs(s) == [Seg(0, 25, w, "A"), Seg(25, 30, b, "A")], "a cut at \(cut)")
    #expect(s.segments.map(\.needsReview) == [false, true], "a cut at \(cut)")
  }
  // After a long break, the break is still the stretch that is flagged, and nothing before it.
  let afterLong = Scenario(steps: [
    s0, step(30, .back), step(60, .back), step(90, .back), step(140, .stop(reason: .superseded)),
  ])
  let s = afterLong.snapshot(at: 141)
  #expect(s.segments.count == 8 && s.segments.last?.kind == b)
  #expect(s.segments.map(\.needsReview) == Array(repeating: false, count: 7) + [true])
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

// MARK: Synced data the engine must survive

/// One start action at `effectiveAt`, as a corrupt or foreign record might carry it.
private func startAt(
  _ effectiveAt: Date, id: Int = 1, settings: PomodoroSettings = .standard
) -> TimerAction {
  TimerAction(
    id: testID(id), sessionID: Scenario.sessionID, effectiveAt: effectiveAt,
    recordedAt: effectiveAt, deviceID: deviceA, timeZoneID: la,
    kind: .start(target: A, targetPomodoro: true, sessionPomodoro: true, settings: settings))
}

@Test func anActionBefore1970IsIgnored() {
  // The engine derives IDs from instants in milliseconds, which only make sense from 1970 up to
  // year 10000. One bad record there must not crash every device that replays the log.
  // `now` is after year 10000, so no action counts as "in the future": only the range can exclude it.
  let now = Date(timeIntervalSince1970: 3e11)
  let outside = [
    Date(timeIntervalSince1970: -5), Date(timeIntervalSince1970: -1e300),
    Date(timeIntervalSince1970: 253_402_300_800),  // 10000-01-01T00:00:00Z
    Date(timeIntervalSince1970: 2.9e11), Date(timeIntervalSince1970: 1e300),
    Date(timeIntervalSince1970: .infinity), Date(timeIntervalSince1970: -.infinity),
    Date(timeIntervalSince1970: .nan),
  ]
  for date in outside {
    let snapshot = TimerEngine.snapshot(actions: [startAt(date)], now: now)
    #expect(snapshot == .idle, "an action at \(date.timeIntervalSince1970) was not ignored")
  }

  // Next to a good action, the bad ones change nothing.
  let good = startAt(iso("2026-12-16T17:00:00Z"), id: 99)
  let later = good.effectiveAt.addingTimeInterval(600)
  let bad = outside.enumerated().map { index, date in startAt(date, id: 100 + index) }
  let alone = TimerEngine.snapshot(actions: [good], now: later)
  #expect(alone.phase == .working && alone.segments.count == 1)
  #expect(TimerEngine.snapshot(actions: bad + [good], now: later) == alone)
}

@Test(arguments: [0.0, 253_402_300_799])
func anActionAtEitherEndOfTheSupportedRangeIsApplied(_ seconds: Double) {
  // 1970-01-01T00:00:00Z and 9999-12-31T23:59:59Z are inside the range.
  let at = Date(timeIntervalSince1970: seconds)
  let snapshot = TimerEngine.snapshot(actions: [startAt(at)], now: at.addingTimeInterval(600))
  #expect(snapshot.phase == .working)
  #expect(snapshot.segments.map(\.start) == [at])
}

@Test func longBreakEveryZeroDoesNotCrash() {
  // The settings travel inside the synced start action, so 0 can arrive from another device. It
  // acts like 1: every Pomodoro break is a long one, and the timer runs on.
  var settings = PomodoroSettings.standard
  settings.longBreakEvery = 0
  let scenario = Scenario(steps: [
    step(0, .start(target: A, targetPomodoro: true, sessionPomodoro: true, settings: settings)),
    step(30, .back), step(60, .back), step(90, .back), step(120, .back),
  ])
  let first = scenario.snapshot(at: 27)
  #expect(first.phase == .onBreak)
  #expect(first.breakKind == .long)
  // 25 minutes of work, then a 15 minute long break.
  #expect(scenario.minute(first.phaseEndsAt) == 40)
  let later = scenario.snapshot(at: 125)
  #expect(later.pomodorosCompleted == 4)
  #expect(later.phase == .working)
  #expect(later.segments.filter { $0.kind == .work }.count == 5)
}
