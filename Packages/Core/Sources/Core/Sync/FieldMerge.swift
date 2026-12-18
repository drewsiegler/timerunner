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

/// A record that sync merges field by field. Some fields can be linked, and a rule between fields
/// can be repaired.
public protocol FieldMergeable: Hashable, Sendable {
  associatedtype Field: Hashable, CaseIterable, Sendable

  /// Copies one field from `source` into `target`. Write it as an exhaustive `switch` with no `default`,
  /// so a field added later fails the build instead of silently not syncing.
  static func copy(_ field: Field, from source: Self, into target: inout Self)

  /// The field's canonical text, the same for equal values. It breaks ties between equal stamps.
  func value(of field: Field) -> String?

  /// Fields that only make sense together, such as a job and the sub-task that belongs to it. A
  /// merge gives all of them to the side that wrote any of them last, so it never builds a mix that
  /// no single edit made. The default is none, and then every field merges on its own.
  static var linkedFields: Set<Field> { get }

  /// What a merge must do to this value, which it just built from two copies, so that no rule
  /// between its fields is broken. It is nil when none is, which is the default for every value.
  /// Each copy can keep a rule that the merge of the two breaks, because the merge takes some
  /// fields from one copy and some from the other.
  var mergeRepair: MergeRepair<Self>? { get }
}

extension FieldMergeable {
  public static var linkedFields: Set<Field> { [] }
  public var mergeRepair: MergeRepair<Self>? { nil }
}

/// How a merge repairs a value that breaks a rule between its fields.
public struct MergeRepair<Value: FieldMergeable>: Sendable {
  /// The fields to take together from one side: the one that wrote any of them last, as for linked
  /// fields. Their values come from that side, but every one of them is stamped with the newest
  /// stamp among them on either side, so the repaired value is newer than every write it replaced.
  public var fields: Set<Value.Field>
  /// The field that tells people the value was repaired, so they can look at it. It must not be one
  /// of `fields`. Nothing checks that, so it is up to whoever writes the repair.
  public var flag: Value.Field
  /// Raises the flag in a value. The raised flag's canonical text (`value(of:)`) must sort above
  /// the unraised one's. At an equal stamp the greater text wins, and that is what keeps the flag
  /// when a copy that lacks it is merged in later.
  public var raiseFlag: @Sendable (inout Value) -> Void

  public init(
    fields: Set<Value.Field>, flag: Value.Field,
    raiseFlag: @escaping @Sendable (inout Value) -> Void
  ) {
    self.fields = fields
    self.flag = flag
    self.raiseFlag = raiseFlag
  }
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

  /// Job, project, sub-task, work or break, rate, hand-set flag, paid flag and start time. Merged
  /// one by one they could make stretches no single edit made: a paid break at a rate, or a
  /// sub-task that belongs to another job. The end stays on its own.
  public static var linkedFields: Set<Field> {
    [.jobID, .projectID, .subTaskID, .kind, .paid, .hourlyRate, .rateSetByHand, .start]
  }

  /// A stretch whose end is not after its start, compared in whole milliseconds, is repaired by
  /// taking the linked set and the end together from the side that wrote last, stamping them all
  /// with the newest stamp among them, and flagging it `needsReview`.
  public var mergeRepair: MergeRepair<Stretch>? {
    guard end.millis <= start.millis else { return nil }
    return MergeRepair(fields: Self.linkedFields.union([.end]), flag: .needsReview) {
      $0.needsReview = true
    }
  }
}

/// A record plus the stamp of each field's last write. A field with no stamp has never been written,
/// and loses to any stamp.
///
/// The stamps must be kept like this: an edit stamps exactly the fields whose canonical text
/// (`value(of:)`) it changed, with its own time and device, and leaves every other stamp alone. The
/// tests' `SimulatedDevice.edit` is a working example. A store that stamped the whole record on
/// every edit would break three things. A later edit of any field would also carry a newer
/// `deletedAt` stamp, so it would undo another device's delete. It would also win the linked
/// fields, and undo another device's earlier edit to one of them. And `FieldMerge.merge` would list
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
  /// Merges two copies of a record, so that `merge(a, b)` and `merge(b, a)` agree.
  ///
  /// A field merges on its own unless it is linked (`FieldMergeable.linkedFields`):
  /// - The greater stamp wins a field, and a missing stamp loses to any stamp. Two missing stamps
  ///   are equal, and the merged stamp is then missing too.
  /// - Equal stamps with different values go to the greater canonical text. A missing text sorts
  ///   below any text.
  /// - The merged stamp is the winner's.
  ///
  /// The linked fields merge as one set, so a merge never mixes them: no paid break, and no
  /// sub-task of another job. The side whose newest stamp among them is greater wins every one of
  /// them, each with its own stamp. A side with no stamps among them loses to any stamp. Equal
  /// newest stamps go to the side whose canonical texts compare greater, taking the fields in
  /// `Field.allCases` order, and if the texts match too, to the side whose stamps compare greater
  /// in the same way.
  ///
  /// If the merged value breaks a rule between its fields (`FieldMergeable.mergeRepair`), the merge
  /// repairs it. For a `Stretch` that is an end that is not after the start, which happens when
  /// one device moved the start and another moved the end. The repair takes the values of every
  /// field it names, here the linked set and `end`, together from the side whose newest stamp among
  /// them is greater, with ties going as above. It stamps all of them with the newest stamp among
  /// them on either side, so the repaired value is newer than every write it replaced. A copy that
  /// still holds a replaced write can then neither bring it back nor undo a review made since.
  /// Then it raises the flag, `needsReview`. The flag's stamp is the newest of its merged stamp and
  /// every stamp among the repaired fields on both sides. So it is never older than a write the
  /// repair replaced, and at an equal stamp "true" beats "false", so merging with a copy that
  /// lacks the flag keeps it. A copy that already crosses is flagged too, so `merge(a, a) == a`
  /// holds for copies that don't.
  ///
  /// The cost: a write to a repaired field loses to the repair if it is older than the repair's
  /// stamp, even when it is newer than the stamp the winning side held on that field. One example
  /// is a third device's job edit made between the two edits that crossed. Its value is in `lost`.
  ///
  /// Whatever isn't a `Field`, such as `RecordMeta.modifiedAt` and `modifiedBy`, comes from the
  /// side with the newest write. Copies that tie on every field text and stamp give the first
  /// one's, so `merge(x, y)` and `merge(y, x)` can differ in these alone, and the laws below can
  /// fail in these alone. That is harmless while the phase 3 Store re-stamps them after a merge.
  ///
  /// The stamps must follow the contract on `Versioned`: an edit stamps exactly the fields it
  /// changed. A store that stamps whole records lets a later edit un-delete a stretch or win the
  /// linked fields, and makes `lost` list every value that differs.
  ///
  /// `lost` holds candidates for the edit history, in `Field.allCases` order. Each is a value that
  /// differs from the one the merge kept, with the stamp it was written under. Two kinds are left
  /// out: a value with no stamp, which was never written, so there is nothing to restore, and a
  /// value whose stamp the other side holds on another field, because that side had seen the write.
  /// A field can be listed more than once, oldest stamp first, when the merge itself set it, as it
  /// sets the flag of a repair: neither side's value is the one kept, so each side's can be listed.
  /// Equal entries are listed once.
  /// - It never leaves out a write the other side has not seen: leaving one out needs that side to
  ///   hold the write's stamp.
  /// - It can list a write the other side had seen and replaced, when no other field of that side
  ///   still carries the write's stamp. That is so when the write changed only that one field,
  ///   when the side has since replaced every other field the write changed, when a store stamps
  ///   whole records, and when the two sides hold the same stamp at different precision
  ///   (`FieldStamp` rounds to whole milliseconds so that they don't).
  /// - So the phase 3 Store should treat the entries as candidates, and deduplicate them by
  ///   (field, stamp, value) against the history it already holds.
  ///
  /// Known limit: the repair looks at two copies at a time, so three copies merged in different
  /// orders can end differently when a crossing is involved. One order can meet a crossing on the
  /// way and flag the stretch where another never does, keep a different set, or keep a different
  /// end. With no crossing on the way, the order never matters.
  ///
  /// Merging in a copy that was already merged in changes nothing, also after the value has been
  /// edited or reviewed since. So three devices that sync in a ring end equal, though not always
  /// equal to what the other ring order leaves. With four or more devices a chain of syncs can
  /// leave some devices unequal until one more round. The law holds for copies that don't cross,
  /// and a merge of copies that don't cross never leaves one that does. A copy that already crosses
  /// can break it, and there a merge can change what an earlier merge of the same copy left.
  public static func merge<V: FieldMergeable>(
    _ a: Versioned<V>, _ b: Versioned<V>
  ) -> (merged: Versioned<V>, lost: [LostValue<V.Field>]) {
    let fields = Array(V.Field.allCases)
    let base = baseSide(a, b)

    // Who supplies each field: the linked fields as one set, and every other field on its own.
    let linkedFields = V.linkedFields
    let linked = fields.filter { linkedFields.contains($0) }
    let linkedSide = winningSide(of: linked, a, b, whenEqual: base)
    var suppliers: [V.Field: Side] = [:]
    for field in fields {
      suppliers[field] =
        linkedFields.contains(field)
        ? linkedSide : winningSide(of: [field], a, b, whenEqual: base)
    }
    var merged = assemble(a, b, base: base, suppliers: suppliers)

    // Put right a value that no single edit could have made.
    if let repair = merged.value.mergeRepair {
      let repaired = fields.filter { repair.fields.contains($0) }
      let repairedSide = winningSide(of: repaired, a, b, whenEqual: base)
      let written = repaired.flatMap { [a.stamps[$0], b.stamps[$0]] }.compactMap { $0 }
      let flagStamp = (written + [merged.stamps[repair.flag]].compactMap { $0 }).max()
      for field in repaired { suppliers[field] = repairedSide }
      merged = assemble(a, b, base: base, suppliers: suppliers)
      // The values are the winner's, but every one of them is stamped with the newest stamp among
      // them on either side, so the repaired value outranks every write it replaced.
      for field in repaired { merged.stamps[field] = written.max() }
      repair.raiseFlag(&merged.value)
      merged.stamps[repair.flag] = flagStamp
    }
    return (merged, lostValues(merged, a, b))
  }
}

private enum Side { case a, b }

/// The merged value: the base side's, with each field taken from its supplier.
private func assemble<V: FieldMergeable>(
  _ a: Versioned<V>, _ b: Versioned<V>, base: Side, suppliers: [V.Field: Side]
) -> Versioned<V> {
  var merged = Versioned(value: base == .a ? a.value : b.value, stamps: [:])
  for field in V.Field.allCases {
    let side = suppliers[field] ?? base
    let source = side == .a ? a : b
    merged.stamps[field] = source.stamps[field]
    if side != base { V.copy(field, from: source.value, into: &merged.value) }
  }
  return merged
}

/// The values the merge did not keep, for `FieldMerge.merge`'s `lost`. A value is listed when it
/// differs from the merged one, has a stamp, and the other side doesn't hold that stamp on another
/// field. When the merge itself set the field, as with a repair's flag, both sides can lose it.
private func lostValues<V: FieldMergeable>(
  _ merged: Versioned<V>, _ a: Versioned<V>, _ b: Versioned<V>
) -> [LostValue<V.Field>] {
  var lost: [LostValue<V.Field>] = []
  for field in V.Field.allCases {
    let kept = merged.value.value(of: field)
    var losing: [LostValue<V.Field>] = []
    for (side, other) in [(a, b), (b, a)] {
      let text = side.value.value(of: field)
      if text != kept, let stamp = side.stamps[field],
        !other.stamps.contains(where: { $0.key != field && $0.value == stamp })
      {
        let entry = LostValue(field: field, value: text, stamp: stamp)
        if !losing.contains(entry) { losing.append(entry) }
      }
    }
    lost += losing.sorted {
      $0.stamp != $1.stamp ? $0.stamp < $1.stamp : isGreater($1.value, than: $0.value)
    }
  }
  return lost
}

/// The side that supplies everything that isn't a field: the side that wins all the fields taken
/// as one group. If the sides match in every text and stamp, either will do for the fields, and the
/// first is taken for the rest.
private func baseSide<V: FieldMergeable>(_ a: Versioned<V>, _ b: Versioned<V>) -> Side {
  winningSide(of: Array(V.Field.allCases), a, b, whenEqual: .a)
}

/// The side that wins `group` as a set. It has the greater newest stamp among the fields, and a
/// side with no stamps among them loses. Equal newest stamps go to the side whose texts compare
/// greater, then to the side whose stamps do, taking the fields in the order given. A group of one
/// field is that field's own rule. Sides that match in all of it hold the same texts and stamps for
/// the group, so `whenEqual` is as good as either.
private func winningSide<V: FieldMergeable>(
  of group: [V.Field], _ a: Versioned<V>, _ b: Versioned<V>, whenEqual: Side
) -> Side {
  let newestA = group.compactMap { a.stamps[$0] }.max()
  let newestB = group.compactMap { b.stamps[$0] }.max()
  if newestA != newestB { return isGreater(newestA, than: newestB) ? .a : .b }
  for field in group {
    let textA = a.value.value(of: field)
    let textB = b.value.value(of: field)
    if textA != textB { return isGreater(textA, than: textB) ? .a : .b }
  }
  for field in group {
    let stampA = a.stamps[field]
    let stampB = b.stamps[field]
    if stampA != stampB { return isGreater(stampA, than: stampB) ? .a : .b }
  }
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
