// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

extension Stretch {
  /// The fields sync merges: the linked ones (`Stretch.linkedFields`) together, and each of the
  /// others on its own. `meta.createdAt`, `modifiedAt` and `modifiedBy` are bookkeeping, not
  /// content, so they are not here; `deletedAt` is, because deletion is a field.
  public enum Field: String, CaseIterable, Hashable, Sendable, Codable {
    case start, end, jobID, projectID, subTaskID, kind, paid, hourlyRate, rateSetByHand, timeZoneID,
      source,
      sessionID, edited, needsReview, deletedAt
  }

  /// Canonical text: instants ISO 8601 UTC with milliseconds; decimals `description`;
  /// Bools "true"/"false"; UUIDs uppercase; nil becomes nil.
  public func value(of field: Field) -> String? {
    switch field {
    case .start: return Self.canonical(start)
    case .end: return Self.canonical(end)
    case .jobID: return target.jobID.uuidString
    case .projectID: return target.projectID?.uuidString
    case .subTaskID: return target.subTaskID?.uuidString
    case .kind: return kind.rawValue
    case .paid: return paid ? "true" : "false"
    case .hourlyRate: return hourlyRate?.description
    case .rateSetByHand: return rateSetByHand ? "true" : "false"
    case .timeZoneID: return timeZoneID
    case .source: return source.rawValue
    case .sessionID: return sessionID?.uuidString
    case .edited: return edited ? "true" : "false"
    case .needsReview: return needsReview ? "true" : "false"
    case .deletedAt: return meta.deletedAt.map(Self.canonical)
    }
  }

  /// True when every `Field` is equal. Meta timestamps and the device are ignored.
  public func hasSameContent(as other: Stretch) -> Bool {
    Field.allCases.allSatisfy { value(of: $0) == other.value(of: $0) }
  }

  private static func canonical(_ date: Date) -> String {
    date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
  }
}

public struct FieldDiff: Hashable, Sendable {
  public var field: Stretch.Field
  public var old: String?
  public var new: String?

  public init(field: Stretch.Field, old: String?, new: String?) {
    self.field = field
    self.old = old
    self.new = new
  }
}

/// One stretch's before and after. `before` is nil when the edit created the stretch.
public struct StretchChange: Hashable, Sendable {
  public var before: Stretch?
  public var after: Stretch

  public init(before: Stretch?, after: Stretch) {
    self.before = before
    self.after = after
  }

  /// The fields that differ, in `Field.allCases` order.
  public var diffs: [FieldDiff] {
    Stretch.Field.allCases.compactMap { field in
      let old = before?.value(of: field)
      let new = after.value(of: field)
      return old == new ? nil : FieldDiff(field: field, old: old, new: new)
    }
  }
}
