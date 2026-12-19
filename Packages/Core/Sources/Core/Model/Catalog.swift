// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

public struct Job: Identifiable, Hashable, Sendable, Codable {
  public var id: UUID
  public var name: String
  public var colorName: String
  public var symbolName: String
  public var pomodoroByDefault: Bool
  public var archivedAt: Date?
  public var meta: RecordMeta

  /// Whether a job's breaks are paid is not stored here: it has a dated history, `BreaksPaidPeriod`,
  /// so that a break is judged by the setting in effect when it started.
  public init(
    id: UUID, name: String, colorName: String, symbolName: String,
    pomodoroByDefault: Bool, archivedAt: Date?, meta: RecordMeta
  ) {
    self.id = id
    self.name = name
    self.colorName = colorName
    self.symbolName = symbolName
    self.pomodoroByDefault = pomodoroByDefault
    self.archivedAt = archivedAt
    self.meta = meta
  }
}

public struct Project: Identifiable, Hashable, Sendable, Codable {
  public var id: UUID
  public var jobID: UUID
  public var name: String
  public var archivedAt: Date?
  public var meta: RecordMeta

  public init(id: UUID, jobID: UUID, name: String, archivedAt: Date?, meta: RecordMeta) {
    self.id = id
    self.jobID = jobID
    self.name = name
    self.archivedAt = archivedAt
    self.meta = meta
  }
}

public struct SubTask: Identifiable, Hashable, Sendable, Codable {
  public var id: UUID
  public var jobID: UUID
  public var projectID: UUID?
  public var name: String
  public var todoistTaskID: String?
  public var archivedAt: Date?
  public var lastUsedAt: Date?
  public var meta: RecordMeta

  public init(
    id: UUID, jobID: UUID, projectID: UUID?, name: String, todoistTaskID: String?,
    archivedAt: Date?, lastUsedAt: Date?, meta: RecordMeta
  ) {
    self.id = id
    self.jobID = jobID
    self.projectID = projectID
    self.name = name
    self.todoistTaskID = todoistTaskID
    self.archivedAt = archivedAt
    self.lastUsedAt = lastUsedAt
    self.meta = meta
  }
}
