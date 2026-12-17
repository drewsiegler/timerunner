// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// When and where a field was last written. Stamps order by time, then by device.
public struct FieldStamp: Hashable, Comparable, Sendable, Codable {
  public var at: Date
  public var device: DeviceID

  public init(at: Date, device: DeviceID) {
    self.at = at
    self.device = device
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
  /// - A value that differs from the winner's goes in `lost`, with the stamp it was written under, in
  ///   `Field.allCases` order. Two kinds of loser are not listed. One had no stamp: it was never
  ///   written, so there is nothing to restore. The other was written under a stamp the winning side
  ///   holds on another field, as with the stamp a record is created with: the winner had seen that
  ///   write, so its value was superseded rather than overwritten, and an ordinary edit loses nothing.
  ///
  /// Whatever isn't a `Field`, such as `RecordMeta.modifiedAt` and `modifiedBy`, comes from the side
  /// with the newest write. The phase 3 Store re-stamps those after a merge.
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
