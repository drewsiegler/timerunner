// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// The days a report covers, from `first` to `last`, both included. These are local dates with no
/// time zone: each stretch and session brings its own zone and counts on the date it started.
public struct ReportRange: Hashable, Sendable {
  public var first: LocalDate
  public var last: LocalDate

  /// A range whose `last` comes before its `first` is empty. The ends are never swapped.
  public init(first: LocalDate, last: LocalDate) {
    self.first = first
    self.last = last
  }

  public static func day(_ d: LocalDate) -> ReportRange {
    ReportRange(first: d, last: d)
  }

  /// The seven days that start on the last `firstWeekday` on or before `d`. The weekday counts
  /// as `LocalDate.weekday` does (1 = Sunday ... 7 = Saturday). Any other number wraps round
  /// instead of failing: 0 is Saturday and 8 is Sunday.
  public static func week(containing d: LocalDate, firstWeekday: Int) -> ReportRange {
    // The same as ((firstWeekday - 1) mod 7) + 1, arranged so that Int.min cannot overflow.
    let start = (firstWeekday % 7 + 6) % 7 + 1
    let first = d.adding(days: -((d.weekday - start + 7) % 7))
    return ReportRange(first: first, last: first.adding(days: 6))
  }

  /// From the 1st to the last day of the month `d` is in.
  public static func month(containing d: LocalDate) -> ReportRange {
    let nextMonth =
      d.month == 12
      ? LocalDate(year: d.year + 1, month: 1, day: 1)
      : LocalDate(year: d.year, month: d.month + 1, day: 1)
    return ReportRange(
      first: LocalDate(year: d.year, month: d.month, day: 1), last: nextMonth.adding(days: -1))
  }

  public func contains(_ d: LocalDate) -> Bool {
    first <= d && d <= last
  }
}
