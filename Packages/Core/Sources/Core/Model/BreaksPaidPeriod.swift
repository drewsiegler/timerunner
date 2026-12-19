// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// Whether a job's breaks are paid, from `effectiveFrom` until the next period for the same job.
/// A job's history is its list of these, as its rate history is a list of `RatePeriod`s.
public struct BreaksPaidPeriod: Identifiable, Hashable, Sendable, Codable {
  public var id: UUID
  public var jobID: UUID
  /// nil = from the beginning.
  public var effectiveFrom: Date?
  public var breaksPaid: Bool
  public var meta: RecordMeta

  public init(id: UUID, jobID: UUID, effectiveFrom: Date?, breaksPaid: Bool, meta: RecordMeta) {
    self.id = id
    self.jobID = jobID
    self.effectiveFrom = effectiveFrom
    self.breaksPaid = breaksPaid
    self.meta = meta
  }

  // The names are part of the stored format, so a later refactor of the properties can't change them.
  private enum CodingKeys: String, CodingKey {
    case id, jobID, effectiveFrom, breaksPaid, meta
  }
}
