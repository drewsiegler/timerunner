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
  ///
  /// The value is first rounded to 24 decimal places (or `scale`, if more), so a total that is
  /// exactly on a half cent still rounds up. A `Decimal` keeps only 38 digits, so a repeating
  /// amount, or a sum of them, can end a hair under it (10.00499...9 for exactly 10.005), and the
  /// gap grows with every addition: over a few hundred stretches it can pass the 5e-31 that 30
  /// places hide, yet at 20,000 it stayed inside the 5e-25 that 24 hide. A pay amount at a rate
  /// with up to four decimals is at least 2.8e-11 dollars from a half cent unless it is on one.
  public static func rounded(_ value: Decimal, scale: Int = 2) -> Decimal {
    var input = value
    var guarded = Decimal()
    NSDecimalRound(&guarded, &input, max(24, scale), .plain)
    var output = Decimal()
    NSDecimalRound(&output, &guarded, scale, .plain)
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
