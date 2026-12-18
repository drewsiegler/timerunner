// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

@Suite struct ActivityRulesTests {
  let sc = Scenario(steps: [step(0, start(A))])
  func t(_ m: Double) -> Date { sc.t0.addingTimeInterval(m * 60) }
  func decide(_ s: TimerSnapshot, input: Double?, now: Double) -> ActivityRules.Decision? {
    ActivityRules.decide(snapshot: s, lastInput: input.map(t), now: t(now), settings: .standard)
  }
  @Test func defersTheBreakWhenTypingAtTheChime() {
    #expect(
      decide(sc.snapshot(at: 25 + 1.0 / 60), input: 25 - 10.0 / 60, now: 25 + 1.0 / 60)
        == .init(kind: .deferBreakWhileActive, effectiveAt: t(25)))
  }
  @Test func noDeferAfter45SecondsQuietOrWhenLate() {
    #expect(
      decide(sc.snapshot(at: 25 + 1.0 / 60), input: 25 - 45.0 / 60, now: 25 + 1.0 / 60) == nil)
    // evaluated 2 min late (Mac was asleep)
    #expect(decide(sc.snapshot(at: 27), input: 25.5, now: 27) == nil)
  }
  @Test func deferredBreakStartsAfterA60SecondPauseBackdated() {
    let deferred = Scenario(steps: [
      step(0, start(A)), step(25, .deferBreakWhileActive, recordedAt: 25 + 1.0 / 60),
    ])
    #expect(
      decide(deferred.snapshot(at: 29 + 5.0 / 60), input: 28, now: 29 + 5.0 / 60)
        == .init(kind: .startBreak, effectiveAt: t(28)))
    #expect(decide(deferred.snapshot(at: 28 + 59.0 / 60), input: 28, now: 28 + 59.0 / 60) == nil)
    #expect(
      decide(deferred.snapshot(at: 25 + 55.0 / 60), input: 25 - 10.0 / 60, now: 25 + 55.0 / 60)
        == .init(kind: .startBreak, effectiveAt: t(25)))
  }
  @Test func inputDuringABreakDoesNotEndIt() {
    #expect(decide(sc.snapshot(at: 28), input: 27.5, now: 28) == nil)
  }
  @Test func firstInputAfterTheBreakEndsTheOverrun() {
    #expect(
      decide(sc.snapshot(at: 32), input: 32, now: 32 + 1.0 / 60)
        == .init(kind: .back, effectiveAt: t(32)))
  }
  @Test func walkAwayAfterTenQuietMinutesOnAnyJob() {
    let off = Scenario(steps: [step(0, start(B))])
    #expect(
      decide(off.snapshot(at: 30 + 5.0 / 60), input: 20, now: 30 + 5.0 / 60)
        == .init(kind: .markIdle, effectiveAt: t(20)))
    #expect(decide(off.snapshot(at: 29 + 59.0 / 60), input: 20, now: 29 + 59.0 / 60) == nil)
  }
  @Test func returnEndsTheIdleRange() {
    let idle = Scenario(steps: [step(0, start(B)), step(20, .markIdle, recordedAt: 30)])
    #expect(
      decide(idle.snapshot(at: 45), input: 45, now: 45 + 1.0 / 60)
        == .init(kind: .markReturned, effectiveAt: t(45)))
  }
  @Test func noDeferForABreakResumedAfterAPauseOrTakenByHand() {
    let resumed = Scenario(steps: [step(0, start(A)), step(26, .pause), step(27, .resume)])
    #expect(
      decide(resumed.snapshot(at: 27 + 1.0 / 60), input: 27 - 10.0 / 60, now: 27 + 1.0 / 60) == nil)
    let manual = Scenario(steps: [step(0, start(A)), step(10, .takeBreak)])
    #expect(
      decide(manual.snapshot(at: 10 + 1.0 / 60), input: 10 - 10.0 / 60, now: 10 + 1.0 / 60) == nil)
  }
  @Test func aDueBreakWithNoInputStartsAtOnce() {
    let deferred = Scenario(steps: [
      step(0, start(A)), step(25, .deferBreakWhileActive, recordedAt: 25 + 1.0 / 60),
    ])
    #expect(
      decide(deferred.snapshot(at: 26), input: nil, now: 26)
        == .init(kind: .startBreak, effectiveAt: t(25)))
  }
  @Test func noWalkAwayWhileABreakIsDueOrTheRangeIsOpen() {
    let deferred = Scenario(steps: [
      step(0, start(A)), step(25, .deferBreakWhileActive, recordedAt: 25 + 1.0 / 60),
    ])
    #expect(decide(deferred.snapshot(at: 40), input: 39.5, now: 40) == nil)
    let idle = Scenario(steps: [step(0, start(B)), step(20, .markIdle, recordedAt: 30)])
    // still away: no second range
    #expect(decide(idle.snapshot(at: 50), input: 20, now: 50) == nil)
    #expect(decide(idle.snapshot(at: 50), input: 10, now: 50) == nil)
  }
  @Test func noOverrunEndFromInputBeforeTheOverrunOrWhilePaused() {
    #expect(decide(sc.snapshot(at: 32), input: 29, now: 32) == nil)
    let paused = Scenario(steps: [step(0, start(B)), step(10, .pause)])
    #expect(decide(paused.snapshot(at: 40), input: 10, now: 40) == nil)
  }
}
