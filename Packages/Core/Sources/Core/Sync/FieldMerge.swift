// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// When and where a field was last written. Stamps order by time, then by device.
///
/// The time is rounded to whole milliseconds (D1), both when a stamp is made and when one is
/// decoded. So the same write compares equal wherever it was kept, even in a store that keeps only
/// milliseconds.
public struct FieldStamp: Hashable, Comparable, Sendable, Codable {
  public var at: Date
  public var device: DeviceID

  public init(at: Date, device: DeviceID) {
    self.at = Date(millis: at.millis)
    self.device = device
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      at: try container.decode(Date.self, forKey: .at),
      device: try container.decode(DeviceID.self, forKey: .device))
  }

  public static func < (a: FieldStamp, b: FieldStamp) -> Bool {
    (a.at, a.device) < (b.at, b.device)
  }
}

/// A record that sync merges one field at a time.
public protocol FieldMergeable: Hashable, Sendable {
  associatedtype Field: Hashable, CaseIterable, Sendable

  /// Copies one field from `source` into `target`. Write it as an exhaustive `switch` with no `default`,
  /// so a field added later fails the build instead of silently not syncing.
  static func copy(_ field: Field, from source: Self, into target: inout Self)

  /// The field's canonical text, the same for equal values. It breaks ties between equal stamps.
  func value(of field: Field) -> String?
}

extension Stretch: FieldMergeable {
  public static func copy(_ field: Field, from source: Stretch, into target: inout Stretch) {
    switch field {
    case .start: target.start = source.start
    case .end: target.end = source.end
    case .jobID: target.target.jobID = source.target.jobID
    case .projectID: target.target.projectID = source.target.projectID
    case .subTaskID: target.target.subTaskID = source.target.subTaskID
    case .kind: target.kind = source.kind
    case .paid: target.paid = source.paid
    case .hourlyRate: target.hourlyRate = source.hourlyRate
    case .rateSetByHand: target.rateSetByHand = source.rateSetByHand
    case .timeZoneID: target.timeZoneID = source.timeZoneID
    case .source: target.source = source.source
    case .sessionID: target.sessionID = source.sessionID
    case .edited: target.edited = source.edited
    case .needsReview: target.needsReview = source.needsReview
    case .deletedAt: target.meta.deletedAt = source.meta.deletedAt
    }
  }
}

/// A record plus the stamp of each field's last write. A field with no stamp has never been written,
/// and loses to any stamp.
///
/// The stamps must be kept like this: an edit stamps exactly the fields whose canonical text
/// (`value(of:)`) it changed, with its own time and device, and leaves every other stamp alone. The
/// tests' `SimulatedDevice.edit` is a working example. A store that stamped the whole record on
/// every edit would break two things. A later edit of any field would also carry a newer
/// `deletedAt` stamp, so it would undo another device's delete. And `FieldMerge.merge` would list
/// every value that differs in `lost`.
public struct Versioned<Value: FieldMergeable>: Hashable, Sendable {
  public var value: Value
  public var stamps: [Value.Field: FieldStamp]

  public init(value: Value, stamps: [Value.Field: FieldStamp]) {
    self.value = value
    self.stamps = stamps
  }
}

/// A value that lost a merge, kept so the edit history can offer it back.
public struct LostValue<Field: Hashable & Sendable>: Hashable, Sendable {
  public var field: Field
  /// The field's canonical text.
  public var value: String?
  /// The stamp the losing value was written under.
  public var stamp: FieldStamp

  public init(field: Field, value: String?, stamp: FieldStamp) {
    self.field = field
    self.value = value
    self.stamp = stamp
  }
}

public enum FieldMerge {
  /// Merges two copies of a record one field at a time, so `merge(a, b)` and `merge(b, a)` agree.
  ///
  /// - The greater stamp wins a field, and a missing stamp loses to any stamp. Two missing stamps are
  ///   equal, and the merged stamp is then missing too.
  /// - Equal stamps with different values go to the greater canonical text. A missing text sorts
  ///   below any text.
  /// - The merged stamp is the winner's.
  /// - Whatever isn't a `Field`, such as `RecordMeta.modifiedAt` and `modifiedBy`, comes from the
  ///   side with the newest write. The phase 3 Store re-stamps those after a merge.
  ///
  /// The stamps must follow the contract on `Versioned`: an edit stamps exactly the fields it
  /// changed. A store that stamps whole records lets a later edit un-delete a stretch, and makes
  /// `lost` list every value that differs.
  ///
  /// `lost` holds candidates for the edit history, in `Field.allCases` order. Each is a value that
  /// differs from the winner's, with the stamp it was written under. Two kinds are left out: a
  /// value with no stamp, which was never written, so there is nothing to restore, and a value
  /// whose stamp the winning side holds on another field, because the winner had seen that write.
  /// - It never leaves out a write the winner has not seen: leaving one out needs the winner to
  ///   hold that write's stamp.
  /// - It can list a write the winner had seen and replaced, when no other field of the winner
  ///   still carries that write's stamp. That is so when the write changed only that one field,
  ///   when the winner has since replaced every other field the write changed, when a store stamps
  ///   whole records, and when the two sides hold the same stamp at different precision
  ///   (`FieldStamp` rounds to whole milliseconds so that they don't).
  /// - So the phase 3 Store should treat the entries as candidates, and deduplicate them by
  ///   (field, stamp, value) against the history it already holds.
  ///
  /// Known limit: merging field by field can combine fields that one device edited together with
  /// another device's edits, into a state no single edit made. Examples are a paid break (one
  /// device hand-sets a rate while the other turns the stretch into a break), an `end` before the
  /// `start` (one device moved the start and the other the end), and a sub-task that belongs to a
  /// different job than the merged `jobID`. That is how the spec reads today (section 6: "the last
  /// edit wins for each field"), and whether it should change is an open design question for the
  /// owner. Until it is settled, callers must treat a merged stretch as unvalidated.
  public static func merge<V: FieldMergeable>(
    _ a: Versioned<V>, _ b: Versioned<V>
  ) -> (merged: Versioned<V>, lost: [LostValue<V.Field>]) {
    let base = baseSide(a, b)
    var merged = Versioned(value: base == .a ? a.value : b.value, stamps: [:])
    var lost: [LostValue<V.Field>] = []
    for field in V.Field.allCases {
      let winner = winningSide(of: field, a, b, whenEqual: base)
      let (won, beaten) = winner == .a ? (a, b) : (b, a)
      merged.stamps[field] = won.stamps[field]
      if winner != base { V.copy(field, from: won.value, into: &merged.value) }
      let lostText = beaten.value.value(of: field)
      if lostText != won.value.value(of: field), let stamp = beaten.stamps[field],
        !won.stamps.contains(where: { $0.key != field && $0.value == stamp })
      {
        lost.append(LostValue(field: field, value: lostText, stamp: stamp))
      }
    }
    return (merged, lost)
  }
}

private enum Side { case a, b }

/// The side that supplies everything that isn't a field. It has the greater newest stamp, and a side
/// with no stamps loses. Equal newest stamps go to the side whose field texts compare greater in
/// `Field.allCases` order. If those are equal too, the sides are field-equal and either will do.
private func baseSide<V: FieldMergeable>(_ a: Versioned<V>, _ b: Versioned<V>) -> Side {
  let newestA = a.stamps.values.max()
  let newestB = b.stamps.values.max()
  if newestA != newestB { return isGreater(newestA, than: newestB) ? .a : .b }
  for field in V.Field.allCases {
    let textA = a.value.value(of: field)
    let textB = b.value.value(of: field)
    if textA != textB { return isGreater(textA, than: textB) ? .a : .b }
  }
  return .a
}

/// The side that wins `field`. Identical stamps and text return `whenEqual`, so the merged value
/// keeps its own.
private func winningSide<V: FieldMergeable>(
  of field: V.Field, _ a: Versioned<V>, _ b: Versioned<V>, whenEqual: Side
) -> Side {
  let stampA = a.stamps[field]
  let stampB = b.stamps[field]
  if stampA != stampB { return isGreater(stampA, than: stampB) ? .a : .b }
  let textA = a.value.value(of: field)
  let textB = b.value.value(of: field)
  if textA != textB { return isGreater(textA, than: textB) ? .a : .b }
  return whenEqual
}

/// `x > y`, where nil is below everything.
private func isGreater<T: Comparable>(_ x: T?, than y: T?) -> Bool {
  switch (x, y) {
  case (let x?, let y?): x > y
  case (_?, nil): true
  case (nil, _): false
  }
}
