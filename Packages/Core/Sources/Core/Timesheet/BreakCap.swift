// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// How a break made by hand is divided (spec 5.4; Drew, 2026-12-18, corrected 2026-12-19). The break
/// itself lasts at most the short-break length, and only that part can be paid. The rest, up to 60
/// minutes in total from its start, is unpaid overrun. Time past 60 minutes is cut and not recorded.
enum BreakCap {
  /// The longest a break made by hand lasts, counted from its start.
  static let limit: TimeInterval = 3600

  /// The break's paid length: the short-break setting, or the Pomodoro default when the setting is
  /// zero or less, and never more than `limit`.
  static func paidLength(shortBreak: TimeInterval) -> TimeInterval {
    let length = shortBreak > 0 ? shortBreak : PomodoroSettings.standard.shortBreak
    return min(length, limit)
  }

  struct Division: Equatable {
    /// Where the break itself ends.
    var breakEnd: Date
    /// The unpaid overrun after the break, when the break ran past the paid length.
    var overrun: DateInterval?
    /// Where the break was cut, when it ran past `limit`. The time after it is not recorded.
    var cutAt: Date?
  }

  /// Divides the break from `start` to `end`. Everything stays inside that range, so a division
  /// never creates an overlap: the break and the overrun touch, and a cut only shortens.
  static func divide(start: Date, end: Date, paidLength: TimeInterval) -> Division {
    let paidEnd = start.addingTimeInterval(paidLength)
    guard end.millis > paidEnd.millis else {
      return Division(breakEnd: end, overrun: nil, cutAt: nil)
    }
    let limitEnd = start.addingTimeInterval(limit)
    let isCut = end.millis > limitEnd.millis
    let keptEnd = isCut ? limitEnd : end
    let overrun =
      paidEnd.millis < keptEnd.millis ? DateInterval(start: paidEnd, end: keptEnd) : nil
    return Division(
      breakEnd: overrun == nil ? keptEnd : paidEnd, overrun: overrun, cutAt: isCut ? limitEnd : nil)
  }
}
