// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

let awaySteps = [step(0, start(B)), step(20, .markIdle, recordedAt: 30), step(45, .markReturned)]
let walkAwayCases: [EngineCase] = [
  .init(
    name: "keep it as work", steps: awaySteps + [step(46, .resolveWalkAway(choice: .keepAsWork))],
    now: 50, phase: .working,
    segs: [Seg(0, 20, w, "B"), Seg(20, 45, w, "B"), Seg(45, nil, w, "B")], endsAt: nil, pomodoros: 0
  ),
  .init(
    name: "make it a break (Q4)",
    steps: awaySteps + [step(46, .resolveWalkAway(choice: .makeBreak))], now: 50, phase: .working,
    segs: [Seg(0, 20, w, "B"), Seg(20, 25, b, "B"), Seg(25, 45, o, "B"), Seg(45, nil, w, "B")],
    endsAt: nil, pomodoros: 0),
  .init(
    name: "drop it", steps: awaySteps + [step(46, .resolveWalkAway(choice: .drop))], now: 50,
    phase: .working, segs: [Seg(0, 20, w, "B"), Seg(45, nil, w, "B")], endsAt: nil, pomodoros: 0),
  .init(
    name: "a chime during the idle time",
    steps: [
      step(0, start(A)), step(5, .markIdle, recordedAt: 15), step(40, .back),
      step(41, .resolveWalkAway(choice: .makeBreak)),
    ], now: 42, phase: .working,
    segs: [
      Seg(0, 5, w, "A"), Seg(5, 10, b, "A"), Seg(10, 25, o, "A"), Seg(25, 30, b, "A"),
      Seg(30, 40, o, "A"), Seg(40, nil, w, "A"),
    ], endsAt: 65, pomodoros: 1),
  .init(
    name: "deferred break starts on the pause",
    steps: [
      step(0, start(A)), step(25, .deferBreakWhileActive, recordedAt: 25 + 1.0 / 60),
      step(27, .startBreak, recordedAt: 28),
    ], now: 29, phase: .onBreak,
    segs: [Seg(0, 25, w, "A"), Seg(25, 27, w, "A"), Seg(27, nil, b, "A")], endsAt: 32, pomodoros: 1),
  .init(
    name: "pause and resume keep the due break",
    steps: [
      step(0, start(A)), step(25, .deferBreakWhileActive, recordedAt: 25 + 1.0 / 60),
      step(26, .pause), step(27, .resume), step(28, .startBreak),
    ], now: 29, phase: .onBreak,
    segs: [Seg(0, 25, w, "A"), Seg(25, 26, w, "A"), Seg(27, 28, w, "A"), Seg(28, nil, b, "A")],
    endsAt: 33, pomodoros: 1),
  .init(
    name: "take a break starts the due break",
    steps: [
      step(0, start(A)), step(25, .deferBreakWhileActive, recordedAt: 25 + 1.0 / 60),
      step(26, .takeBreak),
    ], now: 27, phase: .onBreak,
    segs: [Seg(0, 25, w, "A"), Seg(25, 26, w, "A"), Seg(26, nil, b, "A")], endsAt: 31, pomodoros: 1),
  .init(
    name: "a Pomodoro-off switch drops the due break, so switching back chimes at once",
    steps: [
      step(0, start(A)), step(25, .deferBreakWhileActive, recordedAt: 25 + 1.0 / 60),
      step(26, switchTo(B)), step(27, switchTo(A)),
    ], now: 27.5, phase: .onBreak,
    segs: [Seg(0, 25, w, "A"), Seg(25, 26, w, "A"), Seg(26, 27, w, "B"), Seg(27, nil, b, "A")],
    endsAt: 32, pomodoros: 1),
  .init(
    name: "a switch made at the chime takes over when the break is deferred",
    steps: [
      step(0, start(A)), step(25, switchTo(B), recordedAt: 25 + 0.5 / 60),
      step(25, .deferBreakWhileActive, recordedAt: 25 + 1.0 / 60),
    ], now: 26, phase: .working, segs: [Seg(0, 25, w, "A"), Seg(25, nil, w, "B")], endsAt: nil,
    pomodoros: 0),
  .init(
    name: "a break resumed after a pause cannot be deferred",
    steps: [
      step(0, start(A)), step(26, .pause), step(27, .resume),
      step(27, .deferBreakWhileActive, recordedAt: 27 + 1.0 / 60),
    ], now: 28, phase: .onBreak,
    segs: [Seg(0, 25, w, "A"), Seg(25, 26, b, "A"), Seg(27, nil, b, "A")], endsAt: 31, pomodoros: 1),
]
@Test(arguments: walkAwayCases) func walkAway(_ c: EngineCase) { check(c) }

@Test func unansweredRangeIsPendingThenFlaggedAtStop() {
  let pending = Scenario(steps: awaySteps)
  let s = pending.snapshot(at: 46)
  #expect(
    s.pendingWalkAway
      == DateInterval(
        start: pending.t0.addingTimeInterval(1200), end: pending.t0.addingTimeInterval(2700)))
  #expect(s.segments.map(\.isSettled) == [true, false, false])
  // no hand-made stretch can land in the open question
  #expect(s.lockedFrom == pending.t0.addingTimeInterval(1200))
  let ended = Scenario(steps: awaySteps + [step(50, stopped)]).snapshot(at: 51)
  #expect(ended.segments.map(\.needsReview) == [false, true, false])
  #expect(ended.pendingWalkAway == nil)
}

let newYork = "America/New_York"

@Test func theIdleRangeTakesTheZoneOfTheMarkIdleAction() {
  let sc = Scenario(steps: [
    step(0, start(B)), step(20, .markIdle, recordedAt: 30, zone: newYork),
    step(45, .markReturned, zone: "Asia/Tokyo"),
  ])
  let s = sc.snapshot(at: 46)
  #expect(s.segments.map(\.timeZoneID) == [la, newYork, "Asia/Tokyo"])
}

@Test func aSecondIdleRangeTurnsTheUnansweredOneIntoReviewedWork() {
  let sc = Scenario(steps: [
    step(0, start(B)), step(10, .markIdle, recordedAt: 20), step(25, .markReturned),
    step(40, .markIdle, recordedAt: 50),
  ])
  let s = sc.snapshot(at: 51)
  #expect(
    sc.segs(s) == [
      Seg(0, 10, w, "B"), Seg(10, 25, w, "B"), Seg(25, 40, w, "B"), Seg(40, nil, w, "B"),
    ])
  #expect(s.segments.map(\.needsReview) == [false, true, false, false])
  #expect(s.segments.map(\.isSettled) == [true, true, true, false])
  #expect(s.walkAwayOpen)
  #expect(s.pendingWalkAway == nil)
}

@Test func anAnswerIsIgnoredWhileTheRangeIsStillOpen() {
  let sc = Scenario(steps: [
    step(0, start(B)), step(20, .markIdle, recordedAt: 30),
    step(35, .resolveWalkAway(choice: .drop)),
  ])
  let s = sc.snapshot(at: 36)
  #expect(sc.segs(s) == [Seg(0, 20, w, "B"), Seg(20, nil, w, "B")])
  #expect(s.walkAwayOpen)
  #expect(s.lastEffectiveAt == sc.date(20))  // the ignored answer is not an applied action
}

@Test func stoppingWhileAwayFlagsTheOpenRange() {
  let sc = Scenario(steps: [
    step(0, start(B)), step(20, .markIdle, recordedAt: 30), step(50, stopped),
  ])
  let s = sc.snapshot(at: 51)
  #expect(sc.segs(s) == [Seg(0, 20, w, "B"), Seg(20, 50, w, "B")])
  #expect(s.segments.map(\.needsReview) == [false, true])
  #expect(s.segments.map(\.isSettled) == [true, true])
  #expect(!s.walkAwayOpen)
}

@Test func anOverrunAutoEndFlagsTheUnansweredRange() {
  let sc = Scenario(steps: [step(0, start(A)), step(5, .markIdle, recordedAt: 15)])
  let s = sc.snapshot(at: 61)  // chime 25, break to 30, overrun from 30, auto-end at 60
  #expect(s.phase == .ended)
  #expect(sc.segs(s) == [Seg(0, 5, w, "A"), Seg(5, 25, w, "A"), Seg(25, 30, b, "A")])
  #expect(s.segments.map(\.needsReview) == [false, true, false])
  #expect(s.segments.allSatisfy { $0.isSettled })
  #expect(s.pendingWalkAway == nil)
}

@Test func anUnansweredRangeAcrossMidnightStaysUnsettledInEveryPiece() {
  // 09:00 Los Angeles + 15 h is local midnight.
  let sc = Scenario(steps: [
    step(0, start(B)), step(800, .markIdle, recordedAt: 860), step(1000, .markReturned),
  ])
  let open = sc.snapshot(at: 950)
  #expect(sc.segs(open) == [Seg(0, 800, w, "B"), Seg(800, 900, w, "B"), Seg(900, nil, w, "B")])
  #expect(open.segments.map(\.isSettled) == [true, false, false])
  let closed = sc.snapshot(at: 1001)
  #expect(closed.segments.map(\.isSettled) == [true, false, false, false])
  #expect(closed.pendingWalkAway == DateInterval(start: sc.date(800), end: sc.date(1000)))
  #expect(closed.lockedFrom == sc.date(800))
}

@Test func breakDueSurvivesAnotherPomodoroJobButNotAPomodoroOffOne() {
  let defer25 = step(25, .deferBreakWhileActive, recordedAt: 25 + 1.0 / 60)
  let other = Scenario(steps: [step(0, start(A)), defer25, step(26, switchTo(AX))]).snapshot(at: 27)
  #expect(other.breakDue == .short)
  #expect(other.phaseEndsAt == nil)
  let off = Scenario(steps: [step(0, start(A)), defer25, step(26, switchTo(B))]).snapshot(at: 27)
  #expect(off.breakDue == nil)
  #expect(off.nextChime == nil)
  // A switch waiting through a pause lands on resume, and turns the rhythm off then.
  let paused = Scenario(steps: [
    step(0, start(A)), defer25, step(26, .pause), step(26.5, switchTo(B)), step(27, .resume),
    step(28, .startBreak),
  ]).snapshot(at: 29)
  #expect(paused.phase == .working)
  #expect(paused.target == B)
  #expect(paused.breakDue == nil)  // the later startBreak found nothing due
}
