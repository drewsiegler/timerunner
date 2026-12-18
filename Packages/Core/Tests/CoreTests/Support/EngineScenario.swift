// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

/// A small DSL for timer-engine tests: steps at minutes after `t0`, checked against expected segments.

struct Step: Sendable {
  var at: Double
  var kind: TimerAction.Kind
  var recordedAt: Double?
  var zone: String
}

func step(_ at: Double, _ kind: TimerAction.Kind, recordedAt: Double? = nil, zone: String = la)
  -> Step
{
  Step(at: at, kind: kind, recordedAt: recordedAt, zone: zone)
}

func start(_ t: WorkTarget, session: Bool = true) -> TimerAction.Kind {
  .start(target: t, targetPomodoro: t.jobID == jobA, sessionPomodoro: session, settings: .standard)
}

func switchTo(_ t: WorkTarget) -> TimerAction.Kind {
  .switchTarget(target: t, targetPomodoro: t.jobID == jobA)
}

let w = Stretch.Kind.work
let b = Stretch.Kind.breakTime
let o = Stretch.Kind.breakOverrun
let stopped = TimerAction.Kind.stop(reason: .user)

struct Seg: Equatable, Sendable, CustomStringConvertible {
  var from: Double
  var to: Double?
  var kind: Stretch.Kind
  var target: String  // "A", "AX" or "B"

  init(_ from: Double, _ to: Double?, _ kind: Stretch.Kind, _ target: String) {
    self.from = from
    self.to = to
    self.kind = kind
    self.target = target
  }

  var description: String { "Seg(\(from), \(to.map { "\($0)" } ?? "nil"), \(kind), \(target))" }
}

struct Scenario: Sendable {
  static let sessionID = testID(900)
  var t0 = iso("2026-12-16T17:00:00Z")  // 09:00 in Los Angeles
  var steps: [Step]

  func date(_ minute: Double) -> Date { t0.addingTimeInterval(minute * 60) }

  func actions() -> [(action: TimerAction, recordedMinute: Double)] {
    steps.enumerated().map { index, s in
      let recorded = s.recordedAt ?? s.at
      let action = TimerAction(
        id: testID(index + 1), sessionID: Scenario.sessionID, effectiveAt: date(s.at),
        recordedAt: date(recorded), deviceID: deviceA, timeZoneID: s.zone, kind: s.kind)
      return (action, recorded)
    }
  }

  /// Passes only the actions recorded by that minute.
  func snapshot(at minute: Double) -> TimerSnapshot {
    let known = actions().filter { $0.recordedMinute <= minute }.map(\.action)
    return TimerEngine.snapshot(actions: known, now: date(minute))
  }

  func segs(_ s: TimerSnapshot) -> [Seg] {
    s.segments.map { seg in
      let name: String
      switch seg.target {
      case A: name = "A"
      case AX: name = "AX"
      case B: name = "B"
      default: name = "?"
      }
      return Seg(minute(seg.start) ?? -1, minute(seg.end), seg.kind, name)
    }
  }

  func minute(_ d: Date?) -> Double? {
    guard let d else { return nil }
    return (d.timeIntervalSince(t0) / 60 * 1000).rounded() / 1000
  }
}

struct EngineCase: Sendable, CustomTestStringConvertible {
  var name: String
  var steps: [Step]
  var now: Double
  var phase: Phase
  var segs: [Seg]
  var endsAt: Double?
  var pomodoros: Int
  var testDescription: String { name }
}

func check(_ c: EngineCase) {
  let scenario = Scenario(steps: c.steps)
  let s = scenario.snapshot(at: c.now)
  #expect(s.phase == c.phase)
  #expect(scenario.segs(s) == c.segs)
  #expect(scenario.minute(s.phaseEndsAt) == c.endsAt)
  #expect(s.pomodorosCompleted == c.pomodoros)
}
