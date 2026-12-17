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
    return replay.snapshot(now: now)
  }
}

/// The state of one replay. One method per action kind, and one for the passage of time.
private struct Replay {
  struct PendingTarget: Equatable {
    var target: WorkTarget
    var targetPomodoro: Bool
  }

  /// What a pause keeps: where it came from, and the break time left if it came from a break.
  struct Paused {
    var from: Phase
    var target: WorkTarget
    var start: Date
    var breakRemaining: TimeInterval?
  }

  struct Open {
    var kind: Stretch.Kind
    var target: WorkTarget
    var start: Date
    var timeZoneID: String
  }

  var sessionID: UUID?
  var settings = PomodoroSettings.standard
  /// Whether the session uses Pomodoro, and whether the current target's job does. The rhythm runs only if both.
  var sessionPomodoro = false
  var targetPomodoro = false
  var rhythmOn: Bool { sessionPomodoro && targetPomodoro }
  /// A switch made during a break, an overrun or a pause. It applies when work next starts.
  var pending: PendingTarget?
  var paused: Paused?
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
  /// Zone of the latest applied action. A segment opened by a time transition takes it (D2).
  var latestZone = ""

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
    open = Open(kind: .breakTime, target: work.target, start: end, timeZoneID: latestZone)
    phase = .onBreak
  }

  private mutating func beginOverrun(at end: Date) {
    guard let current = open else { return }
    close(at: end)
    breakEnd = nil
    open = Open(kind: .breakOverrun, target: current.target, start: end, timeZoneID: latestZone)
    phase = .overrun
  }

  private mutating func autoEnd(at overrunStart: Date) {
    open = nil  // the overrun segment is removed
    breakKind = nil
    pending = nil
    paused = nil
    phase = .ended
    endedAt = overrunStart
  }

  // MARK: Actions

  mutating func apply(_ action: TimerAction) {
    guard phase != .ended else { return }
    let t = action.effectiveAt
    let zone = action.timeZoneID
    let applied: Bool
    switch action.kind {
    case .start(let target, let targetPomodoro, let sessionPomodoro, let settings):
      applied = start(
        at: t, session: action.sessionID, zone: zone, target: target,
        sessionRhythm: sessionPomodoro, targetRhythm: targetPomodoro, settings: settings)
    case .keepGoing:
      applied = keepGoing(at: t, zone: zone)
    case .back:
      applied = back(at: t, zone: zone)
    case .stop:
      applied = stop(at: t)
    case .switchTarget(let target, let targetPomodoro):
      applied = switchTarget(
        at: t, zone: zone, to: PendingTarget(target: target, targetPomodoro: targetPomodoro))
    case .takeBreak:
      applied = takeBreak(at: t, zone: zone)
    case .pause:
      applied = pause(at: t)
    case .resume:
      applied = resume(at: t, zone: zone)
    default:
      return  // later tasks add the other kinds
    }
    guard applied else { return }
    lastEffectiveAt = t
    latestZone = zone
  }

  /// R1.
  private mutating func start(
    at t: Date, session: UUID, zone: String, target: WorkTarget, sessionRhythm: Bool,
    targetRhythm: Bool, settings: PomodoroSettings
  ) -> Bool {
    guard phase == .idle else { return false }
    sessionID = session
    self.settings = settings
    sessionPomodoro = sessionRhythm
    targetPomodoro = targetRhythm
    open = Open(kind: .work, target: target, start: t, timeZoneID: zone)
    phase = .working
    if rhythmOn {
      workEnd = t.addingTimeInterval(settings.work)
    } else {
      suspendedRemaining = settings.work
    }
    return true
  }

  /// R5.
  private mutating func back(at t: Date, zone: String) -> Bool {
    guard phase == .onBreak || phase == .overrun, let current = open else { return false }
    close(at: t)
    startFreshWork(at: t, zone: zone, after: current.target)
    return true
  }

  /// R10: work after a break or an overrun, on the pending target if there is one, with a fresh interval.
  private mutating func startFreshWork(at t: Date, zone: String, after breakTarget: WorkTarget) {
    breakKind = nil
    breakEnd = nil
    var target = breakTarget
    if let next = pending {
      target = next.target
      targetPomodoro = next.targetPomodoro
      pending = nil
    }
    open = Open(kind: .work, target: target, start: t, timeZoneID: zone)
    phase = .working
    if rhythmOn {
      workEnd = t.addingTimeInterval(settings.work)
      suspendedRemaining = nil
    } else {
      workEnd = nil
      suspendedRemaining = settings.work
    }
  }

  /// R6.
  private mutating func keepGoing(at t: Date, zone: String) -> Bool {
    switch phase {
    case .working:
      guard rhythmOn, let end = workEnd, t < end else { return false }
      workEnd = end.addingTimeInterval(settings.keepGoingExtension)
      return true
    case .onBreak:
      guard (breakKind == .short || breakKind == .long), let end = breakEnd, t < end,
        let current = open
      else { return back(at: t, zone: zone) }
      pomodoros -= 1
      breakKind = nil
      breakEnd = nil
      open = Open(kind: .work, target: current.target, start: current.start, timeZoneID: zone)
      phase = .working
      workEnd = t.addingTimeInterval(settings.keepGoingExtension)
      if let next = pending {
        pending = nil
        switchWork(at: t, zone: zone, to: next)  // R10: a pending target takes over as a switch
      }
      return true
    case .overrun:
      return back(at: t, zone: zone)
    case .idle, .paused, .ended:
      return false
    }
  }

  /// R7.
  private mutating func stop(at t: Date) -> Bool {
    guard phase != .idle else { return false }
    close(at: t)
    breakKind = nil
    workEnd = nil
    breakEnd = nil
    paused = nil
    pending = nil
    phase = .ended
    endedAt = t
    return true
  }

  /// R8 and R9.
  private mutating func switchTarget(at t: Date, zone: String, to next: PendingTarget) -> Bool {
    switch phase {
    case .working:
      guard next.target != open?.target else { return false }
      switchWork(at: t, zone: zone, to: next)
      return true
    case .onBreak, .overrun, .paused:
      let current = open?.target ?? paused?.target
      let new: PendingTarget? = next.target == current ? nil : next
      guard new != pending else { return false }
      pending = new
      return true
    case .idle, .ended:
      return false
    }
  }

  /// Closes work at `t` and opens work for `next`, suspending or resuming the rhythm as the target's job needs.
  private mutating func switchWork(at t: Date, zone: String, to next: PendingTarget) {
    guard next.target != open?.target else { return }
    let wasOn = workEnd != nil
    close(at: t)
    targetPomodoro = next.targetPomodoro
    open = Open(kind: .work, target: next.target, start: t, timeZoneID: zone)
    if wasOn, !rhythmOn, let end = workEnd {
      suspendedRemaining = end.timeIntervalSince(t)
      workEnd = nil
    } else if !wasOn, rhythmOn {
      workEnd = t.addingTimeInterval(suspendedRemaining ?? settings.work)
      suspendedRemaining = nil
    }
  }

  /// R11.
  private mutating func takeBreak(at t: Date, zone: String) -> Bool {
    guard phase == .working, let current = open else { return false }
    close(at: t)
    workEnd = nil
    suspendedRemaining = nil
    breakKind = .manual
    breakEnd = t.addingTimeInterval(settings.shortBreak)
    open = Open(kind: .breakTime, target: current.target, start: t, timeZoneID: zone)
    phase = .onBreak
    return true
  }

  /// R12.
  private mutating func pause(at t: Date) -> Bool {
    guard phase == .working || phase == .onBreak || phase == .overrun, let current = open
    else { return false }
    var remaining: TimeInterval?
    if phase == .working, let end = workEnd {
      suspendedRemaining = end.timeIntervalSince(t)
      workEnd = nil
    } else if phase == .onBreak, let end = breakEnd {
      remaining = end.timeIntervalSince(t)
      breakEnd = nil
    }
    paused = Paused(from: phase, target: current.target, start: t, breakRemaining: remaining)
    close(at: t)
    phase = .paused
    return true
  }

  /// R13.
  private mutating func resume(at t: Date, zone: String) -> Bool {
    guard phase == .paused, let held = paused else { return false }
    paused = nil
    switch held.from {
    case .working:
      var target = held.target
      if let next = pending {
        target = next.target
        targetPomodoro = next.targetPomodoro
        pending = nil
      }
      open = Open(kind: .work, target: target, start: t, timeZoneID: zone)
      if rhythmOn {
        workEnd = t.addingTimeInterval(suspendedRemaining ?? settings.work)
        suspendedRemaining = nil
      }
      phase = .working
    case .onBreak:
      open = Open(kind: .breakTime, target: held.target, start: t, timeZoneID: zone)
      breakEnd = t.addingTimeInterval(held.breakRemaining ?? settings.shortBreak)
      phase = .onBreak
    default:
      startFreshWork(at: t, zone: zone, after: held.target)
    }
    return true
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

  /// R14 and R15: cuts every segment at local midnight in its own zone, then settles the pieces.
  private func pieces(now: Date) -> [Segment] {
    var result: [Segment] = []
    for segment in closed { result += split(segment, until: segment.end ?? now, last: false) }
    if let current = open {
      let whole = segment(current, end: nil)
      result += split(whole, until: now, last: true)
    }
    return result
  }

  /// `last` marks the open segment, whose final piece stays open.
  private func split(_ whole: Segment, until end: Date, last isOpen: Bool) -> [Segment] {
    let cal = LocalTime.calendar(whole.timeZoneID)
    let interval = DateInterval(start: whole.start, end: max(end, whole.start))
    var spans = LocalTime.splitAtDayBoundaries(interval, in: whole.timeZoneID)
    // An open segment sitting exactly on midnight has already entered the new day.
    if isOpen, let tail = spans.last, tail.end > tail.start,
      cal.dateInterval(of: .day, for: tail.start)?.end == tail.end
    {
      spans.append(DateInterval(start: tail.end, end: tail.end))
    }
    // R15: pieces of an open, non-pending work segment settle once a later piece exists.
    let settlesEarly = isOpen && whole.kind == .work && !whole.walkAwayPending
    return spans.enumerated().map { index, span in
      var piece = whole
      let isLast = index == spans.count - 1
      piece.start = span.start
      piece.end = isOpen && isLast ? nil : span.end
      piece.id = StableID.derive(from: whole.sessionID, purpose: .segment, index: span.start.millis)
      piece.isSettled = piece.end != nil && (whole.isSettled || settlesEarly)
      return piece
    }
  }

  /// R16: the earliest time the snapshot will change by itself.
  private func nextTransition(now: Date) -> Date? {
    guard let current = open, phase != .paused, phase != .ended else { return nil }
    var candidates: [Date] = []
    switch phase {
    case .working: if rhythmOn, let end = workEnd { candidates.append(end) }
    case .onBreak: if let end = breakEnd { candidates.append(end) }
    case .overrun: candidates.append(current.start.addingTimeInterval(settings.overrunAutoEnd))
    default: break
    }
    if let boundary = LocalTime.calendar(current.timeZoneID).dateInterval(of: .day, for: now)?.end,
      boundary > now
    {
      candidates.append(boundary)
    }
    return candidates.min()
  }

  func snapshot(now: Date) -> TimerSnapshot {
    guard let sessionID else { return .idle }
    let segments = pieces(now: now)
    let planned: Date? = phase == .working ? workEnd : phase == .onBreak ? breakEnd : nil
    let chime: Chime?
    switch phase {
    case .working: chime = rhythmOn ? workEnd.map { Chime(kind: .workEnd, at: $0) } : nil
    case .onBreak: chime = breakEnd.map { Chime(kind: .breakEnd, at: $0) }
    default: chime = nil
    }
    return TimerSnapshot(
      sessionID: sessionID, phase: phase, target: open?.target ?? paused?.target,
      pendingTarget: pending?.target,
      breakKind: breakKind,
      phaseStartedAt: open?.start ?? paused?.start, phaseEndsAt: planned, breakDue: nil,
      pomodorosCompleted: pomodoros, segments: segments,
      settledThrough: segments.filter(\.isSettled).compactMap(\.end).max(),
      pendingWalkAway: nil, walkAwayOpen: false, endedAt: endedAt, nextChime: chime,
      nextTransitionAt: nextTransition(now: now), lastEffectiveAt: lastEffectiveAt)
  }
}
