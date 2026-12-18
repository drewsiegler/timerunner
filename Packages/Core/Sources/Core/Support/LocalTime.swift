// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// A calendar day with no time zone, such as 2026-12-16.
public struct LocalDate: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
  public let year: Int, month: Int, day: Int

  public init(year: Int, month: Int, day: Int) {
    self.year = year
    self.month = month
    self.day = day
  }

  /// Parses "2026-12-16". Returns nil for anything else, including dates that don't exist.
  public init?(_ iso: String) {
    let parts = iso.split(separator: "-", omittingEmptySubsequences: false)
    guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
      let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2])
    else { return nil }
    let candidate = LocalDate(year: y, month: m, day: d)
    guard let date = candidate.utcNoon else { return nil }
    let back = LocalDate.utcCalendar.dateComponents([.year, .month, .day], from: date)
    guard back.year == y, back.month == m, back.day == d else { return nil }
    self = candidate
  }

  public init(from decoder: Decoder) throws {
    let string = try decoder.singleValueContainer().decode(String.self)
    guard let value = LocalDate(string) else {
      throw DecodingError.dataCorrupted(
        .init(codingPath: decoder.codingPath, debugDescription: "Invalid local date: \(string)"))
    }
    self = value
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(description)
  }

  public var description: String {
    let y = String(year)
    let m = String(month)
    let d = String(day)
    return String(repeating: "0", count: max(0, 4 - y.count)) + y + "-"
      + String(repeating: "0", count: max(0, 2 - m.count)) + m + "-"
      + String(repeating: "0", count: max(0, 2 - d.count)) + d
  }

  public func adding(days: Int) -> LocalDate {
    guard let base = utcNoon,
      let moved = LocalDate.utcCalendar.date(byAdding: .day, value: days, to: base)
    else { return self }
    let c = LocalDate.utcCalendar.dateComponents([.year, .month, .day], from: moved)
    return LocalDate(year: c.year ?? year, month: c.month ?? month, day: c.day ?? day)
  }

  /// 1 = Sunday ... 7 = Saturday.
  public var weekday: Int {
    guard let base = utcNoon else { return 1 }
    return LocalDate.utcCalendar.component(.weekday, from: base)
  }

  public static func < (a: LocalDate, b: LocalDate) -> Bool {
    (a.year, a.month, a.day) < (b.year, b.month, b.day)
  }

  private static let utcCalendar: Calendar = LocalTime.calendar("UTC")

  private var utcNoon: Date? {
    LocalDate.utcCalendar.date(
      from: DateComponents(year: year, month: month, day: day, hour: 12))
  }
}

/// Time zone math: local dates, day boundaries, clock text and UTC offsets.
public enum LocalTime {
  /// A Gregorian calendar in the given zone. Unknown IDs fall back to GMT.
  public static func calendar(_ timeZoneID: String) -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: timeZoneID) ?? .gmt
    cal.locale = Locale(identifier: "en_US_POSIX")
    return cal
  }

  public static func date(of instant: Date, in timeZoneID: String) -> LocalDate {
    let c = calendar(timeZoneID).dateComponents([.year, .month, .day], from: instant)
    return LocalDate(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
  }

  /// The real span of one local day: 23 or 25 hours across daylight saving changes.
  public static func dayInterval(_ date: LocalDate, in timeZoneID: String) -> DateInterval {
    let cal = calendar(timeZoneID)
    // Noon exists on every day, even where midnight is skipped.
    let noon =
      cal.date(from: DateComponents(year: date.year, month: date.month, day: date.day, hour: 12))
      ?? Date(timeIntervalSince1970: 0)
    return cal.dateInterval(of: .day, for: noon) ?? DateInterval(start: noon, duration: 0)
  }

  /// Cuts an interval at each local midnight. Pieces cover the interval exactly, in order.
  public static func splitAtDayBoundaries(_ interval: DateInterval, in timeZoneID: String)
    -> [DateInterval]
  {
    let cal = calendar(timeZoneID)
    var pieces: [DateInterval] = []
    var cursor = interval.start
    while cursor < interval.end {
      let dayEnd = cal.dateInterval(of: .day, for: cursor)?.end ?? interval.end
      let pieceEnd = dayEnd > cursor ? min(dayEnd, interval.end) : interval.end
      pieces.append(DateInterval(start: cursor, end: pieceEnd))
      cursor = pieceEnd
    }
    return pieces.isEmpty ? [interval] : pieces
  }

  /// "13:00", 24-hour.
  public static func clock(_ instant: Date, in timeZoneID: String) -> String {
    let c = calendar(timeZoneID).dateComponents([.hour, .minute], from: instant)
    return twoDigits(c.hour ?? 0) + ":" + twoDigits(c.minute ?? 0)
  }

  /// "-08:00".
  public static func utcOffset(at instant: Date, in timeZoneID: String) -> String {
    let seconds = (TimeZone(identifier: timeZoneID) ?? .gmt).secondsFromGMT(for: instant)
    let minutes = abs(seconds) / 60
    return (seconds < 0 ? "-" : "+") + twoDigits(minutes / 60) + ":" + twoDigits(minutes % 60)
  }

  private static func twoDigits(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
}
