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
  /// Prices a stretch by the rate in effect at `start`. The rate is returned even when unpaid. A
  /// break is paid only if it has a rate and the job paid for breaks at `start`.
  public static func price(
    kind: Stretch.Kind, target: WorkTarget, start: Date, rates: RateBook,
    breaksPaid: BreaksPaidBook
  ) -> Price {
    let rate = rates.rate(for: target, at: start)
    let hasRate = rate != nil
    switch kind {
    case .work: return Price(hourlyRate: rate, paid: hasRate)
    case .breakTime:
      let paysForBreaks = breaksPaid.paysForBreaks(jobID: target.jobID, at: start)
      return Price(hourlyRate: rate, paid: hasRate && paysForBreaks)
    case .breakOverrun: return Price(hourlyRate: rate, paid: false)
    }
  }
}
