// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// Whole milliseconds. All durations and instants in Core are stored this way.
public typealias Millis = Int64

extension Date {
  /// Milliseconds since 1970, rounded to the nearest millisecond. A date too far out for `Millis`
  /// gives `Millis.max` or `Millis.min`, and a NaN date gives 0, so a corrupt date from a synced
  /// record can't crash the conversion.
  public var millis: Millis {
    let scaled = (timeIntervalSince1970 * 1000).rounded()
    if scaled.isNaN { return 0 }
    if scaled >= Double(Millis.max) { return Millis.max }  // Double(Millis.max) is 2^63
    if scaled <= Double(Millis.min) { return Millis.min }
    return Millis(scaled)
  }

  public init(millis: Millis) {
    self.init(timeIntervalSince1970: Double(millis) / 1000)
  }
}

extension Millis {
  /// The length of time from `start` to `end`, in milliseconds. A length that doesn't fit in `Millis`
  /// gives `Millis.max` or `Millis.min`, whichever way it overflows.
  public static func between(_ start: Date, _ end: Date) -> Millis {
    let from = start.millis
    let to = end.millis
    let (length, overflowed) = to.subtractingReportingOverflow(from)
    return overflowed ? (to > from ? Millis.max : Millis.min) : length
  }
}
