// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// Pay math. Amounts stay unrounded until they are shown or exported.
public enum Money {
  /// `hourlyRate * millis / 3_600_000`, unrounded.
  public static func amount(hourlyRate: Decimal, millis: Millis) -> Decimal {
    hourlyRate * Decimal(millis) / 3_600_000
  }

  /// Rounds half away from zero.
  public static func rounded(_ value: Decimal, scale: Int = 2) -> Decimal {
    var input = value
    var output = Decimal()
    NSDecimalRound(&output, &input, scale, .plain)
    return output
  }

  /// Rounds half away from zero, then formats with exactly two decimals, no grouping, POSIX locale.
  /// The format style's own rounding is to-nearest-even, so it must never be the one that rounds.
  public static func csvString(_ value: Decimal) -> String {
    rounded(value).formatted(
      .number.precision(.fractionLength(2)).grouping(.never).locale(
        Locale(identifier: "en_US_POSIX"))
    )
  }
}
