// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

public enum TimerEngine {
  /// Replays one session's actions up to `now`. A pure function: the same log gives the same snapshot.
  public static func snapshot(actions: [TimerAction], now: Date) -> TimerSnapshot {
    let ordered = actions
      .filter { $0.effectiveAt <= now }
      .sorted {
        ($0.effectiveAt, $0.recordedAt, $0.id.uuidString)
          < ($1.effectiveAt, $1.recordedAt, $1.id.uuidString)
      }
    var replay = Replay()
    for action in ordered {
      replay.advance(to: action.effectiveAt)
      replay.apply(action)
    }
    replay.advance(to: now)
    return replay.snapshot()
  }
}

/// The state of one replay. One method per action kind, and one for the passage of time.
private struct Replay {
  struct Open {
    var kind: Stretch.Kind
    var target: WorkTarget
    var start: Date
    var timeZoneID: String
  }

  var sessionID: UUID?
  var settings = PomodoroSettings.standard
  var rhythmOn = false
  var phase = Phase.idle
  var open: Open?
  var closed: [Segment] = []
  var breakKind: BreakKind?
  var workEnd: Date?  // planned work end; nil while the rhythm is suspended
  var suspendedRemaining: TimeInterval?
  var breakEnd: Date?
  var pomodoros = 0
  var endedAt: Date?
  var lastEffectiveAt: Date?

  // MARK: Time

  /// Applies every time-based transition due at or before `time`, in order.
  mutating func advance(to time: Date) {
    while advanceOnce(to: time) {}
  }

  private mutating func advanceOnce(to time: Date) -> Bool {
    switch phase {
    case .working:
      guard rhythmOn, let end = workEnd, end <= time else { return false }
      completeWork(at: end)  // R2
    case .onBreak:
      guard let end = breakEnd, end <= time else { return false }
      beginOverrun(at: end)  // R3
    case .overrun:
      guard let started = open?.start, time >= started.addingTimeInterval(settings.overrunAutoEnd)
      else { return false }
      autoEnd(at: started)  // R4
    case .idle, .paused, .ended:
      return false
    }
    return true
  }

  private mutating func completeWork(at end: Date) {
    guard let work = open else { return }
    pomodoros += 1
    close(at: end)
    let isLong = pomodoros % settings.longBreakEvery == 0
    breakKind = isLong ? .long : .short
    let length = isLong ? settings.longBreak : settings.shortBreak
    breakEnd = end.addingTimeInterval(length)
    workEnd = nil
    open = Open(kind: .breakTime, target: work.target, start: end, timeZoneID: work.timeZoneID)
    phase = .onBreak
  }

  private mutating func beginOverrun(at end: Date) {
    guard let current = open else { return }
    close(at: end)
    breakEnd = nil
    open = Open(kind: .breakOverrun, target: current.target, start: end, timeZoneID: current.timeZoneID)
    phase = .overrun
  }

  private mutating func autoEnd(at overrunStart: Date) {
    open = nil  // the overrun segment is removed
    breakKind = nil
    phase = .ended
    endedAt = overrunStart
  }

  // MARK: Actions

  mutating func apply(_ action: TimerAction) {
    guard phase != .ended else { return }
    let t = action.effectiveAt
    switch action.kind {
    case .start(let target, let targetPomodoro, let sessionPomodoro, let settings):
      start(
        at: t, session: action.sessionID, zone: action.timeZoneID, target: target,
        rhythmOn: targetPomodoro && sessionPomodoro, settings: settings)
    case .keepGoing:
      keepGoing(at: t)
    case .back:
      back(at: t)
    case .stop:
      stop(at: t)
    default:
      return  // later tasks add the other kinds
    }
    if phase != .idle { lastEffectiveAt = t }
  }

  /// R1.
  private mutating func start(
    at t: Date, session: UUID, zone: String, target: WorkTarget, rhythmOn: Bool,
    settings: PomodoroSettings
  ) {
    guard phase == .idle else { return }
    sessionID = session
    self.settings = settings
    self.rhythmOn = rhythmOn
    open = Open(kind: .work, target: target, start: t, timeZoneID: zone)
    phase = .working
    if rhythmOn {
      workEnd = t.addingTimeInterval(settings.work)
    } else {
      suspendedRemaining = settings.work
    }
  }

  /// R5.
  private mutating func back(at t: Date) {
    guard phase == .onBreak || phase == .overrun, let current = open else { return }
    close(at: t)
    breakKind = nil
    breakEnd = nil
    open = Open(kind: .work, target: current.target, start: t, timeZoneID: current.timeZoneID)
    phase = .working
    if rhythmOn {
      workEnd = t.addingTimeInterval(settings.work)
    } else {
      suspendedRemaining = settings.work
    }
  }

  /// R6.
  private mutating func keepGoing(at t: Date) {
    switch phase {
    case .working:
      guard rhythmOn, let end = workEnd, t < end else { return }
      workEnd = end.addingTimeInterval(settings.keepGoingExtension)
    case .onBreak:
      guard (breakKind == .short || breakKind == .long), let end = breakEnd, t < end,
        let current = open
      else {
        back(at: t)
        return
      }
      pomodoros -= 1
      breakKind = nil
      breakEnd = nil
      open = Open(
        kind: .work, target: current.target, start: current.start, timeZoneID: current.timeZoneID)
      phase = .working
      workEnd = t.addingTimeInterval(settings.keepGoingExtension)
    case .overrun:
      back(at: t)
    case .idle, .paused, .ended:
      return
    }
  }

  /// R7.
  private mutating func stop(at t: Date) {
    guard phase != .idle else { return }
    close(at: t)
    breakKind = nil
    workEnd = nil
    breakEnd = nil
    phase = .ended
    endedAt = t
  }

  // MARK: Segments

  /// Closes the open segment at `end`, dropping it if it has no length.
  private mutating func close(at end: Date) {
    guard let current = open else { return }
    open = nil
    guard end.millis > current.start.millis else { return }
    closed.append(segment(current, end: end))
  }

  private func segment(_ s: Open, end: Date?) -> Segment {
    let session = sessionID ?? UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))  // a segment only exists after a start
    return Segment(
      id: StableID.derive(from: session, purpose: .segment, index: s.start.millis),
      sessionID: session,
      target: s.target, kind: s.kind, start: s.start, end: end, timeZoneID: s.timeZoneID,
      isSettled: end != nil, needsReview: false, walkAwayPending: false)
  }

  // MARK: Result

  func snapshot() -> TimerSnapshot {
    guard let sessionID else { return .idle }
    var segments = closed
    if let current = open { segments.append(segment(current, end: nil)) }
    let planned: Date? = phase == .working ? workEnd : phase == .onBreak ? breakEnd : nil
    let chime: Chime?
    switch phase {
    case .working: chime = rhythmOn ? workEnd.map { Chime(kind: .workEnd, at: $0) } : nil
    case .onBreak: chime = breakEnd.map { Chime(kind: .breakEnd, at: $0) }
    default: chime = nil
    }
    return TimerSnapshot(
      sessionID: sessionID, phase: phase, target: open?.target,
      pendingTarget: nil,
      breakKind: (phase == .onBreak || phase == .overrun) ? breakKind : nil,
      phaseStartedAt: open?.start, phaseEndsAt: planned, breakDue: nil,
      pomodorosCompleted: pomodoros, segments: segments,
      settledThrough: segments.filter(\.isSettled).compactMap(\.end).max(),
      pendingWalkAway: nil, walkAwayOpen: false, endedAt: endedAt, nextChime: chime,
      nextTransitionAt: nil, lastEffectiveAt: lastEffectiveAt)
  }
}
