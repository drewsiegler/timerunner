// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// What time is being logged against: a job, optionally narrowed to a project and sub-task.
public struct WorkTarget: Hashable, Sendable, Codable {
  public var jobID: UUID
  public var projectID: UUID?
  public var subTaskID: UUID?

  public init(jobID: UUID, projectID: UUID? = nil, subTaskID: UUID? = nil) {
    self.jobID = jobID
    self.projectID = projectID
    self.subTaskID = subTaskID
  }
}
