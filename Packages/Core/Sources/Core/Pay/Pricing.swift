// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

public struct Price: Hashable, Sendable {
  public var hourlyRate: Decimal?
  public var paid: Bool

  public init(hourlyRate: Decimal?, paid: Bool) {
    self.hourlyRate = hourlyRate
    self.paid = paid
  }
}

public enum Pricing {
  /// Prices a stretch by the rate in effect at `start`. The rate is returned even when unpaid.
  public static func price(
    kind: Stretch.Kind, target: WorkTarget, start: Date, rates: RateBook, breaksPaid: Bool
  ) -> Price {
    let rate = rates.rate(for: target, at: start)
    let hasRate = rate != nil
    switch kind {
    case .work: return Price(hourlyRate: rate, paid: hasRate)
    case .breakTime: return Price(hourlyRate: rate, paid: hasRate && breaksPaid)
    case .breakOverrun: return Price(hourlyRate: rate, paid: false)
    }
  }
}
