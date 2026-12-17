// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// Sync bookkeeping carried by every record: who changed it last, and a soft-delete mark.
public struct RecordMeta: Hashable, Sendable, Codable {
  public var createdAt: Date
  public var modifiedAt: Date
  public var modifiedBy: DeviceID
  public var deletedAt: Date?

  public init(createdAt: Date, modifiedAt: Date, modifiedBy: DeviceID, deletedAt: Date? = nil) {
    self.createdAt = createdAt
    self.modifiedAt = modifiedAt
    self.modifiedBy = modifiedBy
    self.deletedAt = deletedAt
  }

  public static func new(at: Date, by: DeviceID) -> RecordMeta {
    RecordMeta(createdAt: at, modifiedAt: at, modifiedBy: by, deletedAt: nil)
  }

  public var isDeleted: Bool { deletedAt != nil }

  /// Sets `modifiedAt` and `modifiedBy`.
  public mutating func touch(at: Date, by: DeviceID) {
    modifiedAt = at
    modifiedBy = by
  }
}
