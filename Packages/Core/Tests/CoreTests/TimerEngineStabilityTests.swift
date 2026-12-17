// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation
import Testing
import Core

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
  let final = TimerEngine.snapshot(actions: actions, now: last.recordedAt.addingTimeInterval(86_400))
  for k in 1..<actions.count {
    let before = TimerEngine.snapshot(actions: Array(actions[..<k]), now: actions[k].recordedAt)
    #expect(actions[k].effectiveAt >= (before.settledThrough ?? .distantPast), "scenario breaks the clamp")
    for piece in before.segments where piece.isSettled {
      #expect(final.segments.contains(piece), "settled \(piece) changed after action \(k)")
    }
  }
  #expect(Set(final.segments.map(\.id)).count == final.segments.count)
}
