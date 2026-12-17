// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

public struct PomodoroSettings: Hashable, Sendable, Codable {
  public var work: TimeInterval
  public var shortBreak: TimeInterval
  public var longBreak: TimeInterval
  public var longBreakEvery: Int
  public var keepGoingExtension: TimeInterval
  public var overrunAutoEnd: TimeInterval

  public init(
    work: TimeInterval = 1500, shortBreak: TimeInterval = 300, longBreak: TimeInterval = 900,
    longBreakEvery: Int = 4, keepGoingExtension: TimeInterval = 300,
    overrunAutoEnd: TimeInterval = 1800
  ) {
    self.work = work
    self.shortBreak = shortBreak
    self.longBreak = longBreak
    self.longBreakEvery = longBreakEvery
    self.keepGoingExtension = keepGoingExtension
    self.overrunAutoEnd = overrunAutoEnd
  }

  public static let standard = PomodoroSettings()
}

public struct ActivitySettings: Hashable, Sendable, Codable {
  public var activeAtChimeWindow: TimeInterval
  public var breakAfterPause: TimeInterval
  public var walkAwayAfter: TimeInterval
  public var chimeDecisionGrace: TimeInterval

  public init(
    activeAtChimeWindow: TimeInterval = 30, breakAfterPause: TimeInterval = 60,
    walkAwayAfter: TimeInterval = 600, chimeDecisionGrace: TimeInterval = 5
  ) {
    self.activeAtChimeWindow = activeAtChimeWindow
    self.breakAfterPause = breakAfterPause
    self.walkAwayAfter = walkAwayAfter
    self.chimeDecisionGrace = chimeDecisionGrace
  }

  public static let standard = ActivitySettings()
}
