// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

extension TimerEngine {
  /// The effective time to record for a new action: min(now, max(proposed, settledThrough, lastEffectiveAt)).
  /// Never earlier than a settled piece or an applied action, so settled pieces never change (D3).
  public static func clamp(_ proposed: Date, snapshot: TimerSnapshot, now: Date) -> Date {
    let floor = max(
      snapshot.settledThrough ?? .distantPast, snapshot.lastEffectiveAt ?? .distantPast)
    return min(now, max(proposed, floor))
  }
}

extension Stretch {
  /// A settled segment saved as a stretch: source .timer, not edited, meta created at `now` by `device`.
  /// The stretch keeps the segment's ID, so saving it twice never duplicates it. Nil unless settled and closed.
  /// An overrun is never paid (spec 5.3), so it is saved unpaid whatever the price says. It keeps the
  /// price's rate, as every unpaid stretch does.
  public init?(settled segment: Segment, price: Price, now: Date, device: DeviceID) {
    guard segment.isSettled, let end = segment.end else { return nil }
    self.init(
      id: segment.id, sessionID: segment.sessionID, target: segment.target, kind: segment.kind,
      start: segment.start, end: end, timeZoneID: segment.timeZoneID,
      paid: segment.kind != .breakOverrun && price.paid, hourlyRate: price.hourlyRate,
      source: .timer, edited: false, needsReview: segment.needsReview,
      meta: .new(at: now, by: device), rateSetByHand: false)
  }
}
