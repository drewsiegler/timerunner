// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// Break-pay history indexed by job. A stretch is judged by the setting in effect when it started,
/// so a change never rewrites the past. It follows the same rules as `RateBook`.
public struct BreaksPaidBook: Sendable {
  private let byJob: [UUID: [BreaksPaidPeriod]]

  /// Tombstoned periods are ignored.
  public init(_ periods: [BreaksPaidPeriod]) {
    byJob = Dictionary(grouping: periods.filter { !$0.meta.isDeleted }, by: \.jobID)
  }

  /// Whether the job's breaks are paid at `instant`. No period in effect means they are not.
  public func paysForBreaks(jobID: UUID, at instant: Date) -> Bool {
    var winner: BreaksPaidPeriod?
    for p in byJob[jobID] ?? [] where (p.effectiveFrom ?? .distantPast) <= instant {
      if let w = winner, !Self.beats(p, w) { continue }
      winner = p
    }
    return winner?.breaksPaid ?? false
  }

  /// Latest `effectiveFrom` (nil sorts earliest); ties go to the later `modifiedAt`, then the
  /// greater `id.uuidString`. Every device picks the same winner, whatever order records arrive in.
  private static func beats(_ a: BreaksPaidPeriod, _ b: BreaksPaidPeriod) -> Bool {
    let (fa, fb) = (a.effectiveFrom ?? .distantPast, b.effectiveFrom ?? .distantPast)
    if fa != fb { return fa > fb }
    if a.meta.modifiedAt != b.meta.modifiedAt { return a.meta.modifiedAt > b.meta.modifiedAt }
    return a.id.uuidString > b.id.uuidString
  }
}
