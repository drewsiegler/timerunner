// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

let stabilityScenarios: [Scenario] =
  (pomodoroCases + switchingCases).map { Scenario(steps: $0.steps) } + [
    Scenario(
      t0: iso("2026-12-17T07:50:00Z"),
      steps: [step(0, start(B)), step(30, switchTo(A)), step(70, .back)]),
    Scenario(
      t0: iso("2026-12-17T07:32:00Z"),
      steps: [step(0, start(A)), step(27, .keepGoing), step(40, stopped)]),
    Scenario(steps: awaySteps + [step(46, .resolveWalkAway(choice: .makeBreak))]),
    Scenario(
      steps: [
        step(0, start(A)), step(5, .markIdle, recordedAt: 15), step(40, .back),
        step(41, .resolveWalkAway(choice: .makeBreak)),
      ]),
    Scenario(
      steps: [
        step(0, start(B)), step(10, .markIdle, recordedAt: 20), step(25, .markReturned),
        step(40, .markIdle, recordedAt: 50), step(55, .markReturned),
        step(56, .resolveWalkAway(choice: .keepAsWork)),
      ]),
    Scenario(steps: [step(0, start(B)), step(20, .markIdle, recordedAt: 30), step(50, stopped)]),
    Scenario(
      steps: [
        step(0, start(A)), step(25, .deferBreakWhileActive, recordedAt: 25 + 1.0 / 60),
        step(26, switchTo(B)), step(27, switchTo(A)), step(35, .back),
      ]),
  ]

@Test(arguments: stabilityScenarios)
func settledPiecesNeverChange(_ sc: Scenario) throws {
  let actions = sc.actions().map(\.action)
  let last = try #require(actions.last)
  let final = TimerEngine.snapshot(
    actions: actions, now: last.recordedAt.addingTimeInterval(86_400))
  for k in 1..<actions.count {
    let before = TimerEngine.snapshot(actions: Array(actions[..<k]), now: actions[k].recordedAt)
    #expect(
      actions[k].effectiveAt >= (before.settledThrough ?? .distantPast), "scenario breaks the clamp"
    )
    for piece in before.segments where piece.isSettled {
      #expect(final.segments.contains(piece), "settled \(piece) changed after action \(k)")
    }
  }
  #expect(Set(final.segments.map(\.id)).count == final.segments.count)
}

/// D3's one exception. A conflict resolution ends the losing timer with
/// `stop(reason: .superseded)`, effective at the cut, and the cut can lie before pieces that are
/// already settled. The engine applies it there: the settled pieces after the cut go, and the piece
/// that spans it ends at the cut and is flagged. `TimerEngine.clamp` would move such an action up
/// to `settledThrough`, so a resolution's actions must not go through it.
@Test func aSupersededStopMayChangeSettledPieces() throws {
  // B starts at 23:50 on the 16th, pauses from minute 100 to 101, and runs on past three midnights.
  // Minutes: the midnights fall at 10, 1450 and 2890, and the cut is noon on the 17th.
  let sc = Scenario(
    t0: iso("2026-12-17T07:50:00Z"),
    steps: [
      step(0, start(B)), step(100, .pause), step(101, .resume),
      step(730, .stop(reason: .superseded), recordedAt: 3495),
    ])
  let cut = sc.date(730)

  // At 10:00 on the 19th, before anyone knows about the stop.
  let before = sc.snapshot(at: 3490)
  #expect(
    sc.segs(before) == [
      Seg(0, 10, w, "B"), Seg(10, 100, w, "B"), Seg(101, 1450, w, "B"), Seg(1450, 2890, w, "B"),
      Seg(2890, nil, w, "B"),
    ])
  #expect(before.segments.map(\.isSettled) == [true, true, true, true, false])
  #expect(before.settledThrough == sc.date(2890))
  // The cut is below that boundary, so a user's action there would be moved up to it.
  #expect(TimerEngine.clamp(cut, snapshot: before, now: sc.date(3490)) == sc.date(2890))

  // After the stop is known: the session ended at the cut.
  let after = sc.snapshot(at: 3500)
  #expect(after.phase == .ended)
  #expect(after.endedAt == cut)
  #expect(sc.segs(after) == [Seg(0, 10, w, "B"), Seg(10, 100, w, "B"), Seg(101, 730, w, "B")])
  #expect(after.settledThrough == cut)  // the boundary moved back from 2890

  // The pieces before the cut that the stop did not close come out unchanged.
  #expect(Array(after.segments.prefix(2)) == Array(before.segments.prefix(2)))
  // The piece that spans the cut keeps its identity, but now ends there and needs review.
  let trimmed = after.segments[2]
  #expect(trimmed.id == before.segments[2].id)
  #expect(trimmed.isSettled && trimmed.needsReview)
  // So two settled pieces did not survive: the trimmed one, and the one after the cut.
  let changed = before.segments.filter { $0.isSettled && !after.segments.contains($0) }
  #expect(changed.map(\.id) == [before.segments[2].id, before.segments[3].id])
}
