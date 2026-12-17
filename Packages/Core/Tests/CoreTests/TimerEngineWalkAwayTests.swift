// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation
import Testing
import Core

let awaySteps = [step(0, start(B)), step(20, .markIdle, recordedAt: 30), step(45, .markReturned)]
let walkAwayCases: [EngineCase] = [
  .init(name: "keep it as work", steps: awaySteps + [step(46, .resolveWalkAway(choice: .keepAsWork))], now: 50, phase: .working, segs: [Seg(0, 20, w, "B"), Seg(20, 45, w, "B"), Seg(45, nil, w, "B")], endsAt: nil, pomodoros: 0),
  .init(name: "make it a break (Q4)", steps: awaySteps + [step(46, .resolveWalkAway(choice: .makeBreak))], now: 50, phase: .working, segs: [Seg(0, 20, w, "B"), Seg(20, 25, b, "B"), Seg(25, 45, o, "B"), Seg(45, nil, w, "B")], endsAt: nil, pomodoros: 0),
  .init(name: "drop it", steps: awaySteps + [step(46, .resolveWalkAway(choice: .drop))], now: 50, phase: .working, segs: [Seg(0, 20, w, "B"), Seg(45, nil, w, "B")], endsAt: nil, pomodoros: 0),
  .init(name: "a chime during the idle time", steps: [step(0, start(A)), step(5, .markIdle, recordedAt: 15), step(40, .back), step(41, .resolveWalkAway(choice: .makeBreak))], now: 42, phase: .working, segs: [Seg(0, 5, w, "A"), Seg(5, 10, b, "A"), Seg(10, 25, o, "A"), Seg(25, 30, b, "A"), Seg(30, 40, o, "A"), Seg(40, nil, w, "A")], endsAt: 65, pomodoros: 1),
  .init(name: "deferred break starts on the pause", steps: [step(0, start(A)), step(25, .deferBreakWhileActive, recordedAt: 25 + 1.0 / 60), step(27, .startBreak, recordedAt: 28)], now: 29, phase: .onBreak, segs: [Seg(0, 25, w, "A"), Seg(25, 27, w, "A"), Seg(27, nil, b, "A")], endsAt: 32, pomodoros: 1),
]
@Test(arguments: walkAwayCases) func walkAway(_ c: EngineCase) { check(c) }

@Test func unansweredRangeIsPendingThenFlaggedAtStop() {
  let pending = Scenario(steps: awaySteps)
  let s = pending.snapshot(at: 46)
  #expect(s.pendingWalkAway == DateInterval(start: pending.t0.addingTimeInterval(1200), end: pending.t0.addingTimeInterval(2700)))
  #expect(s.segments.map(\.isSettled) == [true, false, false])
  #expect(s.lockedFrom == pending.t0.addingTimeInterval(1200))  // no hand-made stretch can land in the open question
  let ended = Scenario(steps: awaySteps + [step(50, stopped)]).snapshot(at: 51)
  #expect(ended.segments.map(\.needsReview) == [false, true, false])
  #expect(ended.pendingWalkAway == nil)
}
