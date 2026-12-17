// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// Rate history indexed by owner. A stretch earns the rate in effect when it started,
/// so a rate change never rewrites the past.
public struct RateBook: Sendable {
  private let byOwner: [RatePeriod.Owner: [RatePeriod]]

  /// Tombstoned periods are ignored.
  public init(_ periods: [RatePeriod]) {
    byOwner = Dictionary(grouping: periods.filter { !$0.meta.isDeleted }, by: \.owner)
  }

  /// The project's rate if it has an override in effect, otherwise the job's rate; nil means unpaid.
  public func rate(for target: WorkTarget, at instant: Date) -> Decimal? {
    if let projectID = target.projectID,
      let override = winningRate(.project(projectID), at: instant)
    {
      return override
    }
    return winningRate(.job(target.jobID), at: instant)
  }

  /// Latest `effectiveFrom <= instant` (nil sorts earliest); ties go to the later
  /// `modifiedAt`, then the greater `id.uuidString`.
  private func winningRate(_ owner: RatePeriod.Owner, at instant: Date) -> Decimal? {
    var winner: RatePeriod?
    for p in byOwner[owner] ?? [] where (p.effectiveFrom ?? .distantPast) <= instant {
      if let w = winner, !Self.beats(p, w) { continue }
      winner = p
    }
    return winner?.hourlyRate
  }

  private static func beats(_ a: RatePeriod, _ b: RatePeriod) -> Bool {
    let (fa, fb) = (a.effectiveFrom ?? .distantPast, b.effectiveFrom ?? .distantPast)
    if fa != fb { return fa > fb }
    if a.meta.modifiedAt != b.meta.modifiedAt { return a.meta.modifiedAt > b.meta.modifiedAt }
    return a.id.uuidString > b.id.uuidString
  }
}
