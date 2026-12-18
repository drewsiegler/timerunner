// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

/// One device's copy of the stretches, for the sync tests.
/// Every field carries the stamp of its last write.
struct SimulatedDevice {
  let id: DeviceID
  var records: [UUID: Versioned<Stretch>] = [:]
  /// Every value that lost a merge on this device, with the stamp it was written under.
  var lost: [LostValue<Stretch.Field>] = []

  /// Adds a stretch and stamps every field at `at`.
  mutating func create(_ stretch: Stretch, at: Date) {
    let stamp = FieldStamp(at: at, device: id)
    let stamps = Dictionary(uniqueKeysWithValues: Stretch.Field.allCases.map { ($0, stamp) })
    records[stretch.id] = Versioned(value: stretch, stamps: stamps)
  }

  /// Applies `change`, then stamps at `at` exactly the fields whose canonical text changed.
  /// It never touches `meta` bookkeeping: the Store re-stamps `modifiedAt` and `modifiedBy` itself.
  mutating func edit(_ stretchID: UUID, at: Date, _ change: (inout Stretch) -> Void) {
    guard var record = records[stretchID] else {
      Issue.record("\(id.rawValue) has no stretch \(stretchID)")
      return
    }
    let before = record.value
    change(&record.value)
    let stamp = FieldStamp(at: at, device: id)
    for field in Stretch.Field.allCases
    where record.value.value(of: field) != before.value(of: field) {
      record.stamps[field] = stamp
    }
    records[stretchID] = record
  }

  /// Merges every record both ways. A record only one device has goes to the other.
  /// Both devices end with equal records, and both log what each merge lost.
  static func sync(_ a: inout SimulatedDevice, _ b: inout SimulatedDevice) {
    let ids = Set(a.records.keys).union(b.records.keys).sorted { $0.uuidString < $1.uuidString }
    for stretchID in ids {
      switch (a.records[stretchID], b.records[stretchID]) {
      case (let left?, let right?):
        let result = FieldMerge.merge(left, right)
        a.records[stretchID] = result.merged
        b.records[stretchID] = result.merged
        a.lost += result.lost
        b.lost += result.lost
      case (let only?, nil):
        b.records[stretchID] = only
      case (nil, let only?):
        a.records[stretchID] = only
      case (nil, nil):
        break
      }
    }
  }
}
