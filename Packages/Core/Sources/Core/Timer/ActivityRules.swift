// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// What the Mac should record, given the timer and when the user last touched the keyboard or mouse.
/// Pure: the caller polls about once a second and records the decision, if any, as a `TimerAction`.
public enum ActivityRules {
  public struct Decision: Hashable, Sendable {
    public var kind: TimerAction.Kind
    public var effectiveAt: Date

    public init(kind: TimerAction.Kind, effectiveAt: Date) {
      self.kind = kind
      self.effectiveAt = effectiveAt
    }
  }

  /// Takes the first matching rule (A1 to A5), comparing in whole milliseconds (D1).
  public static func decide(
    snapshot: TimerSnapshot, lastInput: Date?, now: Date, settings: ActivitySettings
  ) -> Decision? {
    guard let started = snapshot.phaseStartedAt else { return nil }
    func ms(_ seconds: TimeInterval) -> Int64 { Int64((seconds * 1000).rounded()) }
    let sinceInput = lastInput.map { now.millis - $0.millis }

    switch snapshot.phase {
    case .onBreak:
      // A1: typing in the 30 s before the chime means the user is still working.
      if let kind = snapshot.breakKind, kind == .short || kind == .long, startedByChime(snapshot),
        let lastInput,
        now.millis - started.millis <= ms(settings.chimeDecisionGrace),
        lastInput.millis >= started.millis - ms(settings.activeAtChimeWindow)
      {
        return Decision(kind: .deferBreakWhileActive, effectiveAt: started)
      }
    case .working:
      if snapshot.breakDue != nil {
        // A2: a deferred break starts after a 60 s pause, backdated to the last input.
        if sinceInput.map({ $0 >= ms(settings.breakAfterPause) }) ?? true {
          let at = lastInput.map { max($0, started) } ?? started
          return Decision(kind: .startBreak, effectiveAt: at)
        }
      } else if snapshot.walkAwayOpen {
        // A5: any input after the idle range began ends it.
        if let lastInput, lastInput.millis > started.millis {
          return Decision(kind: .markReturned, effectiveAt: lastInput)
        }
      } else if let lastInput, let sinceInput, sinceInput >= ms(settings.walkAwayAfter) {
        // A4: 10 minutes without input, on any job.
        return Decision(kind: .markIdle, effectiveAt: max(lastInput, started))
      }
    case .overrun:
      // A3: the first input after the break ran out ends the overrun.
      if let lastInput, lastInput.millis > started.millis {
        return Decision(kind: .back, effectiveAt: lastInput)
      }
    case .idle, .paused, .ended:
      break
    }
    return nil
  }

  /// A break the chime began follows the work it closed. One resumed after a pause follows its own earlier piece.
  private static func startedByChime(_ snapshot: TimerSnapshot) -> Bool {
    guard let started = snapshot.phaseStartedAt,
      let before = snapshot.segments.last(where: { ($0.end?.millis ?? .max) <= started.millis })
    else { return false }
    return before.kind == .work && before.end?.millis == started.millis
  }
}
