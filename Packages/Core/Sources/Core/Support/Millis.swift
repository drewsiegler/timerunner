// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// Whole milliseconds. All durations and instants in Core are stored this way.
public typealias Millis = Int64

extension Date {
  /// Milliseconds since 1970, rounded to the nearest millisecond.
  public var millis: Millis { Millis((timeIntervalSince1970 * 1000).rounded()) }

  public init(millis: Millis) {
    self.init(timeIntervalSince1970: Double(millis) / 1000)
  }
}

extension Millis {
  /// The length of time from `start` to `end`, in milliseconds.
  public static func between(_ start: Date, _ end: Date) -> Millis { end.millis - start.millis }
}
