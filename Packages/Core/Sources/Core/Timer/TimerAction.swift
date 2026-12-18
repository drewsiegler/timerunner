// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// One thing the user (or the engine) did to the timer. Stored as JSON, so never rename a case or label.
public struct TimerAction: Identifiable, Hashable, Sendable, Codable {
  public var id: UUID
  public var sessionID: UUID
  public var effectiveAt: Date
  public var recordedAt: Date
  public var deviceID: DeviceID
  public var timeZoneID: String
  public var kind: Kind

  public init(
    id: UUID, sessionID: UUID, effectiveAt: Date, recordedAt: Date, deviceID: DeviceID,
    timeZoneID: String, kind: Kind
  ) {
    self.id = id
    self.sessionID = sessionID
    self.effectiveAt = effectiveAt
    self.recordedAt = recordedAt
    self.deviceID = deviceID
    self.timeZoneID = timeZoneID
    self.kind = kind
  }

  public enum Kind: Hashable, Sendable, Codable {
    case start(
      target: WorkTarget, targetPomodoro: Bool, sessionPomodoro: Bool, settings: PomodoroSettings)
    case switchTarget(target: WorkTarget, targetPomodoro: Bool)
    case keepGoing, deferBreakWhileActive, startBreak, takeBreak, back, pause, resume
    case stop(reason: StopReason)
    case markIdle, markReturned
    case resolveWalkAway(choice: WalkAwayChoice)
    case flagNeedsReview
  }

  public enum StopReason: String, Hashable, Sendable, Codable {
    case user, overrunTimeout, superseded
  }

  public enum WalkAwayChoice: String, Hashable, Sendable, Codable {
    case keepAsWork, makeBreak, drop
  }
}
