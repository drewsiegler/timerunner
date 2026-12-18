// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Testing

let switchingCases: [EngineCase] = [
  .init(
    name: "switching keeps the rhythm", steps: [step(0, start(A)), step(10, switchTo(AX))], now: 27,
    phase: .onBreak, segs: [Seg(0, 10, w, "A"), Seg(10, 25, w, "AX"), Seg(25, nil, b, "AX")],
    endsAt: 30, pomodoros: 1),
  .init(
    name: "a Pomodoro-off job has no chime", steps: [step(0, start(B))], now: 100, phase: .working,
    segs: [Seg(0, nil, w, "B")], endsAt: nil, pomodoros: 0),
  .init(
    name: "off job pauses the rhythm, switching back resumes it",
    steps: [step(0, start(A)), step(10, switchTo(B)), step(40, switchTo(A))], now: 50,
    phase: .working, segs: [Seg(0, 10, w, "A"), Seg(10, 40, w, "B"), Seg(40, nil, w, "A")],
    endsAt: 55, pomodoros: 0),
  .init(
    name: "a session without Pomodoro never chimes",
    steps: [step(0, start(A, session: false)), step(10, switchTo(AX))], now: 60, phase: .working,
    segs: [Seg(0, 10, w, "A"), Seg(10, nil, w, "AX")], endsAt: nil, pomodoros: 0),
  .init(
    name: "a switch during a break applies when work resumes",
    steps: [step(0, start(A)), step(27, switchTo(B)), step(32, .back)], now: 40, phase: .working,
    segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, 32, o, "A"), Seg(32, nil, w, "B")],
    endsAt: nil, pomodoros: 1),
  .init(
    name: "after a break, back to a Pomodoro job starts a full interval",
    steps: [step(0, start(A)), step(27, switchTo(B)), step(32, .back), step(50, switchTo(A))],
    now: 51, phase: .working,
    segs: [
      Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, 32, o, "A"), Seg(32, 50, w, "B"),
      Seg(50, nil, w, "A"),
    ], endsAt: 75, pomodoros: 1),
  .init(
    name: "paused time is not recorded", steps: [step(0, start(A)), step(10, .pause)], now: 15,
    phase: .paused, segs: [Seg(0, 10, w, "A")], endsAt: nil, pomodoros: 0),
  .init(
    name: "resume keeps the remaining interval",
    steps: [step(0, start(A)), step(10, .pause), step(20, .resume)], now: 21, phase: .working,
    segs: [Seg(0, 10, w, "A"), Seg(20, nil, w, "A")], endsAt: 35, pomodoros: 0),
  .init(
    name: "pause during a break keeps the remaining break",
    steps: [step(0, start(A)), step(27, .pause), step(40, .resume)], now: 41, phase: .onBreak,
    segs: [Seg(0, 25, w, "A"), Seg(25, 27, b, "A"), Seg(40, nil, b, "A")], endsAt: 43, pomodoros: 1),
  .init(
    name: "resume after pausing an overrun starts work",
    steps: [step(0, start(A)), step(35, .pause), step(50, .resume)], now: 51, phase: .working,
    segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, 35, o, "A"), Seg(50, nil, w, "A")],
    endsAt: 75, pomodoros: 1),
  .init(
    name: "a manual break abandons the interval",
    steps: [step(0, start(A)), step(10, .takeBreak), step(15, .back)], now: 16, phase: .working,
    segs: [Seg(0, 10, w, "A"), Seg(10, 15, b, "A"), Seg(15, nil, w, "A")], endsAt: 40, pomodoros: 0),
  .init(
    name: "a manual break without Pomodoro uses the short-break length",
    steps: [step(0, start(B)), step(50, .takeBreak)], now: 57, phase: .overrun,
    segs: [Seg(0, 50, w, "B"), Seg(50, 55, b, "B"), Seg(55, nil, o, "B")], endsAt: nil, pomodoros: 0
  ),
  .init(
    name: "a switch while paused applies on resume",
    steps: [step(0, start(A)), step(10, .pause), step(12, switchTo(B)), step(20, .resume)], now: 21,
    phase: .working, segs: [Seg(0, 10, w, "A"), Seg(20, nil, w, "B")], endsAt: nil, pomodoros: 0),
  .init(
    name: "switching to the same target does not split",
    steps: [step(0, start(A)), step(10, switchTo(A))], now: 12, phase: .working,
    segs: [Seg(0, nil, w, "A")], endsAt: 25, pomodoros: 0),
  .init(
    name: "same-millisecond pause, resume, resume (Review Focus 1)",
    steps: [step(0, start(A)), step(10, .pause), step(10, .resume), step(10, .resume)], now: 11,
    phase: .working, segs: [Seg(0, 10, w, "A"), Seg(10, nil, w, "A")], endsAt: 25, pomodoros: 0),
  .init(
    name: "keep going after a switch during the break",
    steps: [step(0, start(A)), step(26, switchTo(B)), step(27, .keepGoing)], now: 28,
    phase: .working, segs: [Seg(0, 25, w, "A"), Seg(25, 27, w, "A"), Seg(27, nil, w, "B")],
    endsAt: nil, pomodoros: 0),
]
@Test(arguments: switchingCases) func switchingAndPausing(_ c: EngineCase) { check(c) }

@Suite struct PendingTargetTests {
  private func pending(_ steps: [Step], at now: Double) -> WorkTarget? {
    Scenario(steps: steps).snapshot(at: now).pendingTarget
  }

  @Test func switchDuringBreakOverrunOrPauseIsPending() {
    #expect(pending([step(0, start(A)), step(27, switchTo(B))], at: 28) == B)
    #expect(pending([step(0, start(A)), step(35, switchTo(B))], at: 36) == B)
    #expect(pending([step(0, start(A)), step(10, .pause), step(12, switchTo(B))], at: 13) == B)
  }

  @Test func workingSwitchIsNotPending() {
    #expect(pending([step(0, start(A)), step(10, switchTo(B))], at: 11) == nil)
  }

  @Test func startingWorkOnItClearsIt() {
    let early = [step(0, start(A)), step(27, switchTo(B))]
    #expect(pending(early + [step(32, .back)], at: 33) == nil)
    #expect(
      pending([step(0, start(A)), step(26, switchTo(B)), step(27, .keepGoing)], at: 28) == nil)
    #expect(
      pending(
        [step(0, start(A)), step(10, .pause), step(12, switchTo(B)), step(20, .resume)], at: 21)
        == nil)
  }

  @Test func switchBackToCurrentTargetClearsIt() {
    #expect(
      pending([step(0, start(A)), step(27, switchTo(B)), step(28, switchTo(A))], at: 29) == nil)
  }

  @Test func stopClearsIt() {
    #expect(pending([step(0, start(A)), step(27, switchTo(B)), step(28, stopped)], at: 29) == nil)
  }

  @Test func overrunAutoEndClearsIt() {
    let steps = [step(0, start(A)), step(40, switchTo(B))]
    #expect(pending(steps, at: 50) == B)
    let ended = Scenario(steps: steps).snapshot(at: 70)
    #expect(ended.phase == .ended)
    #expect(ended.pendingTarget == nil)
  }
}
