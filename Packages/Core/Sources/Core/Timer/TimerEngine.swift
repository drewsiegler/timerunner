// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

public enum TimerEngine {
  /// The instants the engine accepts, in seconds since 1970: from 1970-01-01 up to, but not
  /// including, 10000-01-01 UTC. A NaN is in neither.
  private static let supportedSeconds: Range<TimeInterval> = 0..<253_402_300_800

  /// Replays one session's actions up to `now`. A pure function: the same log gives the same snapshot.
  /// An action whose `effectiveAt` is outside 1970 up to year 10000 is ignored. It can only be a
  /// corrupt record, and every device replays the whole log on every snapshot, so one such record
  /// must not be able to crash them all.
  public static func snapshot(actions: [TimerAction], now: Date) -> TimerSnapshot {
    let ordered =
      actions
      .filter { supportedSeconds.contains($0.effectiveAt.timeIntervalSince1970) }
      .filter { $0.effectiveAt <= now }
      .sorted {
        ($0.effectiveAt, $0.replayRank, $0.recordedAt, $0.id.uuidString)
          < ($1.effectiveAt, $1.replayRank, $1.recordedAt, $1.id.uuidString)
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

extension TimerAction {
  /// Orders actions that share an instant: a flag goes after every other kind. A flag marks the
  /// segment open at its instant, so when two devices' clocks disagree and its `recordedAt` is
  /// earlier than the start's, it must still land on the segment that start opens.
  fileprivate var replayRank: Int { kind == .flagNeedsReview ? 1 : 0 }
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
    /// Mac idle time waiting for the user's answer (D8). Only work segments are ever pending.
    var walkAwayPending = false
    /// Set by a `flagNeedsReview` action while the segment is open (R24). The closed segment keeps it.
    var needsReview = false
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
  /// Mac: the chime's break, deferred while the user keeps typing. Work runs with no planned end until then.
  var breakDue: BreakKind?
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
    // The settings come from the synced start action, so a value below 1 can arrive: it counts as 1.
    let isLong = pomodoros % max(1, settings.longBreakEvery) == 0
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
    flagUnansweredRanges()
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
    case .stop(let reason):
      applied = stop(at: t, reason: reason)
    case .switchTarget(let target, let targetPomodoro):
      applied = switchTarget(
        at: t, zone: zone, to: PendingTarget(target: target, targetPomodoro: targetPomodoro))
    case .takeBreak:
      applied = takeBreak(at: t, zone: zone)
    case .pause:
      applied = pause(at: t)
    case .resume:
      applied = resume(at: t, zone: zone)
    case .deferBreakWhileActive:
      applied = deferBreakWhileActive(at: t, zone: zone)
    case .startBreak:
      applied = startBreak(at: t, zone: zone)
    case .markIdle:
      applied = markIdle(at: t, zone: zone)
    case .markReturned:
      applied = markReturned(at: t, zone: zone)
    case .resolveWalkAway(let choice):
      applied = resolveWalkAway(choice)
    case .flagNeedsReview:
      // An annotation, not a change to the timer: it sets neither the zone nor the effective time.
      flagNeedsReview()
      return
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
      guard breakKind == .short || breakKind == .long, let end = breakEnd, t < end,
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

  /// R7, and R23 when a sync conflict cut the session short. A stop that arrives during an overrun
  /// drops the overrun and ends the session where the break was scheduled to end, exactly as the
  /// auto-end does (R4, Q5). An overrun that something else already closed keeps its stretch.
  private mutating func stop(at t: Date, reason: TimerAction.StopReason) -> Bool {
    guard phase != .idle else { return false }
    if phase == .overrun, let overrun = open {
      autoEnd(at: overrun.start)
      // R23: the cut timer's last stretch is now the break the overrun followed, which ends where
      // the overrun began, so that is the one flagged, whether the cut fell there or later inside
      // the overrun (spec section 6 flags both timers' stretches).
      if reason == .superseded { flagSegmentEnding(at: overrun.start) }
      return true
    }
    close(at: t)
    if reason == .superseded { flagSegmentEnding(at: t) }  // R23
    breakKind = nil
    breakDue = nil
    workEnd = nil
    breakEnd = nil
    paused = nil
    pending = nil
    phase = .ended
    endedAt = t
    flagUnansweredRanges()  // R22
    return true
  }

  /// R23: the segment a superseded stop just closed needs review. If it had no length and was dropped,
  /// the latest segment that ends exactly at `t` stands in for it.
  private mutating func flagSegmentEnding(at t: Date) {
    guard let last = closed.indices.last, closed[last].end?.millis == t.millis else { return }
    closed[last].needsReview = true
  }

  /// R24: flags the segment that contains the action's time, or starts at it. The replay has just advanced
  /// to that time, so it is the open segment, and it keeps the flag when it closes. Nothing is split.
  /// A resolution flags a session at its start, which is always work. A flag on a break that Keep going
  /// (R6) or typing at the chime (R17) takes back later goes with the break.
  private mutating func flagNeedsReview() {
    open?.needsReview = true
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
    if breakDue != nil {
      suspendIfRhythmOff()  // R18: a Pomodoro-off target drops the due break
    } else if wasOn, !rhythmOn, let end = workEnd {
      suspendedRemaining = end.timeIntervalSince(t)
      workEnd = nil
    } else if !wasOn, rhythmOn {
      workEnd = t.addingTimeInterval(suspendedRemaining ?? settings.work)
      suspendedRemaining = nil
    }
  }

  /// R18: a Pomodoro-off target clears a due break and suspends the rhythm with nothing left,
  /// so switching back to a Pomodoro job chimes at once.
  private mutating func suspendIfRhythmOff() {
    guard !rhythmOn else { return }
    breakDue = nil
    suspendedRemaining = 0
  }

  /// R11, or R18 when a break is due.
  private mutating func takeBreak(at t: Date, zone: String) -> Bool {
    guard phase == .working, let current = open else { return false }
    if breakDue != nil { return startBreak(at: t, zone: zone) }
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
      if breakDue != nil {
        // R18: a due break survives a pause unless the target turned the rhythm off
        suspendIfRhythmOff()
      } else if rhythmOn {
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

  // MARK: Mac activity

  /// R17: typing at the chime. The break that just began is removed and its work interval carries on, with the
  /// break due at the next pause. The work piece that closed at the chime stays final (D7).
  private mutating func deferBreakWhileActive(at t: Date, zone: String) -> Bool {
    guard phase == .onBreak, let kind = breakKind, kind == .short || kind == .long,
      let current = open, current.kind == .breakTime, current.start.millis == t.millis,
      let before = closed.last, before.kind == .work, before.end?.millis == t.millis
    else { return false }
    pomodoros -= 1
    breakKind = nil
    breakEnd = nil
    breakDue = kind
    open = Open(kind: .work, target: current.target, start: t, timeZoneID: zone)
    phase = .working
    workEnd = nil
    suspendedRemaining = nil
    if let next = pending {
      pending = nil
      switchWork(at: t, zone: zone, to: next)  // R10
    }
    return true
  }

  /// R18: the deferred break starts.
  private mutating func startBreak(at t: Date, zone: String) -> Bool {
    guard phase == .working, let due = breakDue, let current = open, t >= current.start
    else { return false }
    pomodoros += 1
    close(at: t)
    breakDue = nil
    breakKind = due
    breakEnd = t.addingTimeInterval(due == .long ? settings.longBreak : settings.shortBreak)
    open = Open(kind: .breakTime, target: current.target, start: t, timeZoneID: zone)
    phase = .onBreak
    return true
  }

  /// R19.
  private mutating func markIdle(at t: Date, zone: String) -> Bool {
    guard phase == .working, breakDue == nil, let current = open, !current.walkAwayPending,
      t >= current.start
    else { return false }
    flagUnansweredRanges()
    close(at: t)
    open = Open(kind: .work, target: current.target, start: t, timeZoneID: zone)
    open?.walkAwayPending = true
    return true
  }

  /// R20: the idle range closes, still unanswered, and normal work starts.
  private mutating func markReturned(at t: Date, zone: String) -> Bool {
    guard phase == .working, let current = open, current.walkAwayPending, t >= current.start
    else { return false }
    close(at: t)
    open = Open(kind: .work, target: current.target, start: t, timeZoneID: zone)
    return true
  }

  /// R21: answers the latest closed, unanswered range. Ignored while that range is still open.
  private mutating func resolveWalkAway(_ choice: TimerAction.WalkAwayChoice) -> Bool {
    guard open?.walkAwayPending != true,
      let index = closed.lastIndex(where: \.walkAwayPending), let end = closed[index].end
    else { return false }
    var range = closed[index]
    range.walkAwayPending = false
    switch choice {
    case .keepAsWork:
      closed[index] = range
    case .makeBreak:
      let split = min(range.start.addingTimeInterval(settings.shortBreak), end)
      var rest: [Segment] = []
      if split.millis < end.millis {
        var overrun = range
        overrun.kind = .breakOverrun
        overrun.start = split
        overrun.id = StableID.derive(from: range.sessionID, purpose: .segment, index: split.millis)
        rest.append(overrun)
      }
      range.kind = .breakTime
      range.end = split
      closed.replaceSubrange(index...index, with: [range] + rest)
    case .drop:
      closed.remove(at: index)
    }
    return true
  }

  /// R22 (and R19): an unanswered range becomes work, flagged for review.
  private mutating func flagUnansweredRanges() {
    for index in closed.indices where closed[index].walkAwayPending {
      closed[index].walkAwayPending = false
      closed[index].needsReview = true
    }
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
    // a segment only exists after a start
    let session = sessionID ?? UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
    return Segment(
      id: StableID.derive(from: session, purpose: .segment, index: s.start.millis),
      sessionID: session,
      target: s.target, kind: s.kind, start: s.start, end: end, timeZoneID: s.timeZoneID,
      isSettled: false, needsReview: s.needsReview, walkAwayPending: s.walkAwayPending)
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
    // A closed segment settles only once answered: an unanswered walk-away range is still open to change (D3, D8).
    let closedAndAnswered = whole.end != nil && !whole.walkAwayPending
    let settlesEarly = isOpen && whole.kind == .work && !whole.walkAwayPending
    return spans.enumerated().map { index, span in
      var piece = whole
      let isLast = index == spans.count - 1
      piece.start = span.start
      piece.end = isOpen && isLast ? nil : span.end
      piece.id = StableID.derive(from: whole.sessionID, purpose: .segment, index: span.start.millis)
      piece.isSettled = piece.end != nil && (closedAndAnswered || settlesEarly)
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
      phaseStartedAt: open?.start ?? paused?.start, phaseEndsAt: planned, breakDue: breakDue,
      pomodorosCompleted: pomodoros, segments: segments,
      settledThrough: segments.filter(\.isSettled).compactMap(\.end).max(),
      pendingWalkAway: closed.last(where: \.walkAwayPending).flatMap { range in
        range.end.map { DateInterval(start: range.start, end: $0) }
      },
      walkAwayOpen: open?.walkAwayPending == true, endedAt: endedAt, nextChime: chime,
      nextTransitionAt: nextTransition(now: now), lastEffectiveAt: lastEffectiveAt)
  }
}
