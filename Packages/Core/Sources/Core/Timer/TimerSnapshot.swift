// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

public enum Phase: String, Hashable, Sendable {
  case idle, working, onBreak, overrun, paused, ended
}

public enum BreakKind: String, Hashable, Sendable, Codable { case short, long, manual }

/// A sound the app should play at `at`.
public struct Chime: Hashable, Sendable {
  public enum Kind: String, Hashable, Sendable { case workEnd, breakEnd }

  public var kind: Kind
  public var at: Date

  public init(kind: Kind, at: Date) {
    self.kind = kind
    self.at = at
  }
}

/// One run of work or break derived from the action log. `end` is nil while it is open.
public struct Segment: Identifiable, Hashable, Sendable {
  public var id: UUID
  public var sessionID: UUID
  public var target: WorkTarget
  public var kind: Stretch.Kind
  public var start: Date
  public var end: Date?
  public var timeZoneID: String
  public var isSettled: Bool
  public var needsReview: Bool
  public var walkAwayPending: Bool

  public init(
    id: UUID, sessionID: UUID, target: WorkTarget, kind: Stretch.Kind, start: Date, end: Date?,
    timeZoneID: String, isSettled: Bool, needsReview: Bool, walkAwayPending: Bool
  ) {
    self.id = id
    self.sessionID = sessionID
    self.target = target
    self.kind = kind
    self.start = start
    self.end = end
    self.timeZoneID = timeZoneID
    self.isSettled = isSettled
    self.needsReview = needsReview
    self.walkAwayPending = walkAwayPending
  }
}

/// Where one session's timer stands at a moment, derived from its action log.
public struct TimerSnapshot: Hashable, Sendable {
  public var sessionID: UUID?
  public var phase: Phase
  /// The active target; during a break, the break's target.
  public var target: WorkTarget?
  /// A switch made during a break or a pause.
  public var pendingTarget: WorkTarget?
  /// While on break, in overrun, or paused from them.
  public var breakKind: BreakKind?
  /// Start of the open segment, or of the pause.
  public var phaseStartedAt: Date?
  /// Planned work end or scheduled break end; nil if open-ended.
  public var phaseEndsAt: Date?
  /// Mac: a chime break deferred until the next pause.
  public var breakDue: BreakKind?
  public var pomodorosCompleted: Int
  /// Ordered by start.
  public var segments: [Segment]
  /// End of the latest settled segment.
  public var settledThrough: Date?
  public var pendingWalkAway: DateInterval?
  public var walkAwayOpen: Bool
  public var endedAt: Date?
  public var nextChime: Chime?
  public var nextTransitionAt: Date?
  /// Latest applied action.
  public var lastEffectiveAt: Date?

  public init(
    sessionID: UUID?, phase: Phase, target: WorkTarget?, pendingTarget: WorkTarget?,
    breakKind: BreakKind?, phaseStartedAt: Date?, phaseEndsAt: Date?, breakDue: BreakKind?,
    pomodorosCompleted: Int, segments: [Segment], settledThrough: Date?,
    pendingWalkAway: DateInterval?, walkAwayOpen: Bool, endedAt: Date?, nextChime: Chime?,
    nextTransitionAt: Date?, lastEffectiveAt: Date?
  ) {
    self.sessionID = sessionID
    self.phase = phase
    self.target = target
    self.pendingTarget = pendingTarget
    self.breakKind = breakKind
    self.phaseStartedAt = phaseStartedAt
    self.phaseEndsAt = phaseEndsAt
    self.breakDue = breakDue
    self.pomodorosCompleted = pomodorosCompleted
    self.segments = segments
    self.settledThrough = settledThrough
    self.pendingWalkAway = pendingWalkAway
    self.walkAwayOpen = walkAwayOpen
    self.endedAt = endedAt
    self.nextChime = nextChime
    self.nextTransitionAt = nextTransitionAt
    self.lastEffectiveAt = lastEffectiveAt
  }

  /// The phase is working, onBreak, overrun or paused.
  public var isRunning: Bool {
    switch phase {
    case .working, .onBreak, .overrun, .paused: true
    case .idle, .ended: false
    }
  }

  /// Start of the earliest unsettled segment. Edits must end by then.
  public var lockedFrom: Date? { segments.first { !$0.isSettled }?.start }

  public static let idle = TimerSnapshot(
    sessionID: nil, phase: .idle, target: nil, pendingTarget: nil, breakKind: nil,
    phaseStartedAt: nil, phaseEndsAt: nil, breakDue: nil, pomodorosCompleted: 0, segments: [],
    settledThrough: nil, pendingWalkAway: nil, walkAwayOpen: false, endedAt: nil, nextChime: nil,
    nextTransitionAt: nil, lastEffectiveAt: nil)
}
