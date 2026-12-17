// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// A stretch of working time from the first start to the final stop.
public struct Session: Identifiable, Hashable, Sendable, Codable {
  public var id: UUID
  public var startedAt: Date
  public var endedAt: Date?
  public var timeZoneID: String
  public var pomodorosCompleted: Int
  public var meta: RecordMeta

  public init(
    id: UUID, startedAt: Date, endedAt: Date?, timeZoneID: String, pomodorosCompleted: Int,
    meta: RecordMeta
  ) {
    self.id = id
    self.startedAt = startedAt
    self.endedAt = endedAt
    self.timeZoneID = timeZoneID
    self.pomodorosCompleted = pomodorosCompleted
    self.meta = meta
  }
}
