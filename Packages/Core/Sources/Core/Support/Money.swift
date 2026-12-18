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
  /// The value is first rounded to 30 decimal places. A `Decimal` keeps only 38 digits, so a
  /// repeating amount, or a sum of them, can end a hair under an exact half cent (10.00499...9 for
  /// exactly 10.005), and that last digit must not decide the cent. Thirty places is safe the other
  /// way too: a pay amount is a whole number over 3,600,000 times a power of ten, so it is either
  /// exactly on a half cent or many orders of magnitude further from one than that.
  public static func rounded(_ value: Decimal, scale: Int = 2) -> Decimal {
    var input = value
    var guarded = Decimal()
    NSDecimalRound(&guarded, &input, max(30, scale), .plain)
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
