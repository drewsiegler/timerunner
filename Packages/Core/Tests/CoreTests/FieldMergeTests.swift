// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

@Suite struct FieldMergeTests {
  private let deviceC = DeviceID(rawValue: "device-C")

  /// A time of day on the test day, as "HH:mm" in UTC.
  private func at(_ time: String) -> Date { iso("2026-12-17T\(time):00Z") }

  /// A paid hour of work on job A, from 08:00 to 09:00.
  private var s1: Stretch {
    stretch(
      testID(1), A, .work, from: "2026-12-17T08:00:00Z", to: "2026-12-17T09:00:00Z", rate: 40,
      paid: true)
  }

  /// Devices A and B that both hold s1, which A created at 09:00.
  private func twoDevices() -> (a: SimulatedDevice, b: SimulatedDevice) {
    var a = SimulatedDevice(id: deviceA)
    var b = SimulatedDevice(id: deviceB)
    a.create(s1, at: at("09:00"))
    SimulatedDevice.sync(&a, &b)
    return (a, b)
  }

  /// Devices A, B and C that all hold s1, which A created at 09:00.
  private func threeDevices() -> (a: SimulatedDevice, b: SimulatedDevice, c: SimulatedDevice) {
    var (a, b) = twoDevices()
    var c = SimulatedDevice(id: deviceC)
    SimulatedDevice.sync(&b, &c)
    return (a, b, c)
  }

  /// The three devices after syncing A–B, B–C, then C–A, and after A–C, C–B, then B–A.
  private func syncedBothWays(
    _ a: SimulatedDevice, _ b: SimulatedDevice, _ c: SimulatedDevice
  ) -> (first: [SimulatedDevice], second: [SimulatedDevice]) {
    var (a1, b1, c1) = (a, b, c)
    SimulatedDevice.sync(&a1, &b1)
    SimulatedDevice.sync(&b1, &c1)
    SimulatedDevice.sync(&c1, &a1)
    var (a2, b2, c2) = (a, b, c)
    SimulatedDevice.sync(&a2, &c2)
    SimulatedDevice.sync(&c2, &b2)
    SimulatedDevice.sync(&b2, &a2)
    return ([a1, b1, c1], [a2, b2, c2])
  }

  private func record(_ device: SimulatedDevice) throws -> Versioned<Stretch> {
    try #require(device.records[s1.id])
  }

  // MARK: Two devices

  @Test func differentFieldsBothSurvive() throws {
    var (a, b) = twoDevices()
    a.edit(s1.id, at: at("10:00")) { $0.end = at("10:30") }
    b.edit(s1.id, at: at("10:01")) { $0.target.jobID = jobB }
    SimulatedDevice.sync(&a, &b)
    let merged = try record(a)
    #expect(b.records[s1.id] == merged)
    #expect(merged.value.end == at("10:30"))
    #expect(merged.value.target.jobID == jobB)
    #expect(merged.stamps[.end] == FieldStamp(at: at("10:00"), device: deviceA))
    #expect(merged.stamps[.jobID] == FieldStamp(at: at("10:01"), device: deviceB))
    #expect(merged.stamps[.start] == FieldStamp(at: at("09:00"), device: deviceA))
    #expect(a.lost.isEmpty && b.lost.isEmpty)
  }

  @Test func sameFieldLaterEditWins() throws {
    var (a, b) = twoDevices()
    a.edit(s1.id, at: at("10:00")) { $0.end = at("10:15") }
    b.edit(s1.id, at: at("10:05")) { $0.end = at("10:20") }
    SimulatedDevice.sync(&a, &b)
    let loss = LostValue<Stretch.Field>(
      field: .end, value: "2026-12-17T10:15:00.000Z",
      stamp: FieldStamp(at: at("10:00"), device: deviceA))
    for device in [a, b] {
      let merged = try record(device)
      #expect(merged.value.end == at("10:20"))
      #expect(merged.stamps[.end] == FieldStamp(at: at("10:05"), device: deviceB))
      #expect(device.lost == [loss])
    }
    #expect(a.records == b.records)
  }

  @Test func equalTimestampsGoByDevice() throws {
    var (a, b) = twoDevices()
    a.edit(s1.id, at: at("10:00")) { $0.end = at("10:15") }
    b.edit(s1.id, at: at("10:00")) { $0.end = at("10:20") }
    SimulatedDevice.sync(&a, &b)
    let merged = try record(a)
    #expect(merged.value.end == at("10:20"))  // "device-B" > "device-A"
    #expect(merged.stamps[.end] == FieldStamp(at: at("10:00"), device: deviceB))
    #expect(b.records[s1.id] == merged)
    #expect(a.lost.map(\.value) == ["2026-12-17T10:15:00.000Z"])
    #expect(a.lost.map(\.stamp) == [FieldStamp(at: at("10:00"), device: deviceA)])
  }

  // MARK: Delete and restore

  /// A deletes at 10:00 while B edits `end` at `editedAt`. The delete wins, the edit is kept,
  /// and a later restore brings the stretch back with that edit.
  private func checkDeleteBeatsAnEdit(editedAt: String) throws {
    var (a, b) = twoDevices()
    a.edit(s1.id, at: at("10:00")) { $0.meta.deletedAt = at("10:00") }
    b.edit(s1.id, at: at(editedAt)) { $0.end = at("10:20") }
    SimulatedDevice.sync(&a, &b)
    let merged = try record(a)
    #expect(merged.value.meta.deletedAt == at("10:00"))  // it stays deleted
    #expect(merged.value.end == at("10:20"))  // and keeps the other device's edit
    #expect(b.records[s1.id] == merged)
    #expect(a.lost.isEmpty && b.lost.isEmpty)

    a.edit(s1.id, at: at("10:10")) { $0.meta.deletedAt = nil }  // restore
    SimulatedDevice.sync(&a, &b)
    let restored = try record(b)
    #expect(restored.value.meta.deletedAt == nil)
    #expect(restored.value.end == at("10:20"))
    #expect(a.records == b.records)
  }

  @Test func deleteBeatsALaterEdit() throws { try checkDeleteBeatsAnEdit(editedAt: "10:05") }

  @Test func deleteBeatsAnEarlierEdit() throws { try checkDeleteBeatsAnEdit(editedAt: "09:55") }

  @Test func aRestoreOlderThanTheDeleteDoesNotBringItBack() throws {
    var (a, b) = twoDevices()
    a.edit(s1.id, at: at("10:00")) { $0.meta.deletedAt = at("10:00") }
    // B deleted and restored it, both before A's delete.
    b.edit(s1.id, at: at("09:50")) { $0.meta.deletedAt = at("09:50") }
    b.edit(s1.id, at: at("09:55")) { $0.meta.deletedAt = nil }
    var (a2, b2) = (a, b)
    SimulatedDevice.sync(&a, &b)  // A's copy on the left
    SimulatedDevice.sync(&b2, &a2)  // B's copy on the left
    for device in [a, b, a2, b2] {
      #expect(try record(device).value.meta.deletedAt == at("10:00"))
    }
    #expect(a.records == a2.records)
  }

  // MARK: Three devices

  @Test func threeDevicesConverge() throws {
    var a = SimulatedDevice(id: deviceA)
    var b = SimulatedDevice(id: deviceB)
    var c = SimulatedDevice(id: deviceC)
    a.create(s1, at: at("09:00"))
    SimulatedDevice.sync(&a, &b)
    SimulatedDevice.sync(&b, &c)
    a.edit(s1.id, at: at("10:00")) { $0.end = at("10:15") }
    b.edit(s1.id, at: at("10:05")) {
      $0.end = at("10:20")
      $0.kind = .breakTime
    }
    c.edit(s1.id, at: at("10:03")) {
      $0.target.jobID = jobB
      $0.meta.deletedAt = at("10:03")
    }

    var (a1, b1, c1) = (a, b, c)  // A–B, B–C, then C–A
    SimulatedDevice.sync(&a1, &b1)
    SimulatedDevice.sync(&b1, &c1)
    SimulatedDevice.sync(&c1, &a1)
    var (a2, b2, c2) = (a, b, c)  // A–C, C–B, then B–A
    SimulatedDevice.sync(&a2, &c2)
    SimulatedDevice.sync(&c2, &b2)
    SimulatedDevice.sync(&b2, &a2)

    let first = try record(a1)
    for device in [b1, c1, a2, b2, c2] { #expect(try record(device) == first) }
    #expect(first.value.end == at("10:20"))  // B's later write beats A's
    #expect(first.value.kind == .breakTime)
    // `kind` and `jobID` are linked, so B's later set wins both, and C's earlier job edit is lost.
    #expect(first.value.target.jobID == jobA)
    #expect(first.value.meta.deletedAt == at("10:03"))  // C's, which nobody else touched
  }

  // MARK: Merge rules

  @Test func mergeIsCommutative() throws {
    let base = try record(twoDevices().a)
    let tie = FieldStamp(at: at("10:00"), device: deviceA)

    var (a1, b1) = twoDevices()  // different fields
    a1.edit(s1.id, at: at("10:00")) { $0.end = at("10:15") }
    b1.edit(s1.id, at: at("10:01")) { $0.target.jobID = jobB }

    var (a2, b2) = twoDevices()  // the same field, and the bookkeeping differs too
    a2.edit(s1.id, at: at("10:00")) {
      $0.end = at("10:15")
      $0.meta.touch(at: at("10:00"), by: deviceA)
    }
    b2.edit(s1.id, at: at("10:05")) {
      $0.end = at("10:20")
      $0.meta.touch(at: at("10:05"), by: deviceB)
    }

    var tieA = base  // equal stamps, different values, and different bookkeeping
    tieA.value.end = at("10:15")
    tieA.stamps[.end] = tie
    tieA.value.meta.touch(at: at("10:00"), by: deviceA)
    var tieB = base
    tieB.value.end = at("10:20")
    tieB.stamps[.end] = tie
    tieB.value.meta.touch(at: at("10:02"), by: deviceC)

    var bareA = base  // fields that have no stamp on one side or on both
    bareA.value.hourlyRate = 55
    bareA.value.rateSetByHand = true
    bareA.stamps[.rateSetByHand] = nil
    var bareB = base
    bareB.value.hourlyRate = 70
    bareB.value.rateSetByHand = false
    bareB.stamps[.hourlyRate] = nil
    bareB.stamps[.rateSetByHand] = nil

    let pairs: [(name: String, a: Versioned<Stretch>, b: Versioned<Stretch>)] = try [
      ("different fields", record(a1), record(b1)),
      ("same field, different bookkeeping", record(a2), record(b2)),
      ("equal stamps, different values and bookkeeping", tieA, tieB),
      ("missing stamps", bareA, bareB),
    ]
    for pair in pairs {
      #expect(pair.a != pair.b, "\(pair.name) is a real conflict")
      let forward = FieldMerge.merge(pair.a, pair.b)
      let backward = FieldMerge.merge(pair.b, pair.a)
      #expect(forward.merged == backward.merged, "\(pair.name)")
      #expect(forward.lost == backward.lost, "\(pair.name)")
    }
  }

  @Test func mergingTwoEqualCopiesChangesNothing() throws {
    let base = try record(twoDevices().a)
    let result = FieldMerge.merge(base, base)
    #expect(result.merged == base)
    #expect(result.lost.isEmpty)
  }

  @Test func theMergedBookkeepingComesFromTheNewestWrite() throws {
    var (a, b) = twoDevices()
    a.edit(s1.id, at: at("10:00")) {
      $0.end = at("10:15")
      $0.meta.touch(at: at("10:00"), by: deviceA)
    }
    b.edit(s1.id, at: at("10:05")) {
      $0.target.jobID = jobB
      $0.meta.touch(at: at("10:05"), by: deviceB)
    }
    let fromA = try record(a)
    let fromB = try record(b)
    for (x, y) in [(fromA, fromB), (fromB, fromA)] {
      let merged = FieldMerge.merge(x, y).merged
      #expect(merged.value.meta.modifiedAt == at("10:05"))
      #expect(merged.value.meta.modifiedBy == deviceB)
    }
  }

  @Test func stampsOrderByTimeThenDevice() {
    let earlierOnB = FieldStamp(at: at("10:00"), device: deviceB)
    let laterOnA = FieldStamp(at: at("10:01"), device: deviceA)
    #expect(earlierOnB < laterOnA)  // time decides first, though "device-B" sorts after "device-A"
    #expect(FieldStamp(at: at("10:00"), device: deviceA) < earlierOnB)  // then the device
    #expect(earlierOnB == FieldStamp(at: at("10:00"), device: deviceB))
  }

  @Test func aMissingStampLosesToAnyStamp() throws {
    let base = try record(twoDevices().a)
    var stamped = base
    stamped.value.timeZoneID = ny
    stamped.stamps[.timeZoneID] = FieldStamp(at: at("00:00"), device: deviceA)  // however old
    var bare = base
    bare.value.timeZoneID = "Europe/Paris"
    bare.stamps[.timeZoneID] = nil
    for (x, y) in [(stamped, bare), (bare, stamped)] {
      let result = FieldMerge.merge(x, y)
      #expect(result.merged.value.timeZoneID == ny)
      #expect(result.merged.stamps[.timeZoneID] == stamped.stamps[.timeZoneID])
      // An unstamped value was never written, so there is nothing to restore.
      #expect(result.lost.isEmpty)
    }
  }

  @Test func bothStampsMissingCountAsEqualAndStayMissing() throws {
    let base = try record(twoDevices().a)
    var yes = base
    yes.value.edited = true
    yes.stamps[.edited] = nil
    var no = base
    no.value.edited = false
    no.stamps[.edited] = nil
    for (x, y) in [(yes, no), (no, yes)] {
      let result = FieldMerge.merge(x, y)
      #expect(result.merged.value.edited)  // the greater text: "true" > "false"
      #expect(result.merged.stamps[.edited] == nil)
      #expect(result.lost.isEmpty)
    }
  }

  @Test func equalStampsGoByTheGreaterText() throws {
    let base = try record(twoDevices().a)
    let endStamp = FieldStamp(at: at("10:00"), device: deviceA)
    let jobStamp = FieldStamp(at: at("10:01"), device: deviceA)
    // The stamps are equal wherever the sides differ. `late` has the greater `end` text and `early`
    // the greater `jobID` text, so each side wins one field.
    var early = base
    early.value.end = at("10:15")
    early.stamps[.end] = endStamp
    early.value.target.jobID = jobB
    early.stamps[.jobID] = jobStamp
    var late = base
    late.value.end = at("10:20")
    late.stamps[.end] = endStamp
    late.stamps[.jobID] = jobStamp
    let losses = [
      LostValue<Stretch.Field>(field: .end, value: "2026-12-17T10:15:00.000Z", stamp: endStamp),
      LostValue<Stretch.Field>(field: .jobID, value: jobA.uuidString, stamp: jobStamp),
    ]
    for (x, y) in [(early, late), (late, early)] {
      let result = FieldMerge.merge(x, y)
      #expect(result.merged.value.end == at("10:20"))
      #expect(result.merged.value.target.jobID == jobB)
      #expect(result.merged.stamps[.end] == endStamp)
      #expect(result.merged.stamps[.jobID] == jobStamp)
      #expect(result.lost == losses)
    }
  }

  @Test func anAbsentValueSortsBelowAnyText() throws {
    let base = try record(twoDevices().a)
    let tie = FieldStamp(at: at("10:00"), device: deviceA)
    var rated = base
    rated.value.hourlyRate = 40
    rated.stamps[.hourlyRate] = tie
    var unrated = base
    unrated.value.hourlyRate = nil
    unrated.stamps[.hourlyRate] = tie
    for (x, y) in [(rated, unrated), (unrated, rated)] {
      let result = FieldMerge.merge(x, y)
      #expect(result.merged.value.hourlyRate == 40)
      #expect(result.lost == [LostValue<Stretch.Field>(field: .hourlyRate, value: nil, stamp: tie)])
    }
  }

  @Test func lostValuesComeInFieldOrder() throws {
    var (a, b) = twoDevices()
    b.edit(s1.id, at: at("10:00")) { $0.target.jobID = jobB }  // B writes jobID first, then end
    b.edit(s1.id, at: at("10:01")) { $0.end = at("10:20") }
    a.edit(s1.id, at: at("10:05")) { $0.end = at("10:15") }
    a.edit(s1.id, at: at("10:06")) { $0.target.jobID = testID(0xC) }
    SimulatedDevice.sync(&a, &b)
    // `Field.allCases` order, not the order of writing.
    #expect(a.lost.map(\.field) == [.end, .jobID])
    #expect(
      a.lost.map(\.stamp) == [
        FieldStamp(at: at("10:01"), device: deviceB), FieldStamp(at: at("10:00"), device: deviceB),
      ])
  }

  @Test func aReplacedValueIsNotLostWhenItsEditStampedTwoFields() throws {
    var (a, b) = twoDevices()
    // A's first edit changes two fields under one stamp, and B receives it.
    a.edit(s1.id, at: at("10:00")) {
      $0.end = at("10:15")
      $0.kind = .breakTime
    }
    SimulatedDevice.sync(&a, &b)
    // A edits `end` again while B, which holds only the first edit, edits something else.
    a.edit(s1.id, at: at("10:20")) { $0.end = at("10:25") }
    b.edit(s1.id, at: at("10:30")) { $0.target.jobID = jobB }
    SimulatedDevice.sync(&a, &b)
    let merged = try record(a)
    #expect(merged.value.end == at("10:25"))
    #expect(merged.value.target.jobID == jobB)
    // B's `end` was A's own earlier edit. A still holds that edit's stamp on `kind`, so A knows
    // it had seen the write, and the replaced value is not listed.
    #expect(a.lost.isEmpty && b.lost.isEmpty)

    // A real conflict after those syncs is still listed.
    a.edit(s1.id, at: at("11:00")) { $0.end = at("11:10") }
    b.edit(s1.id, at: at("11:05")) { $0.end = at("11:15") }
    SimulatedDevice.sync(&a, &b)
    #expect(a.lost.map(\.value) == ["2026-12-17T11:10:00.000Z"])
    #expect(a.lost.map(\.stamp) == [FieldStamp(at: at("11:00"), device: deviceA)])
  }

  /// Known limit of `lost`: it can list a write the winner had seen and replaced, when no other
  /// field of the winner still carries that write's stamp. The entries are candidates for the
  /// edit history, which the phase 3 Store is to deduplicate. If `lost` ever becomes exact,
  /// change this test.
  @Test func knownLimitASeenSingleFieldEditIsStillListedWhenReplaced() throws {
    var (a, b) = twoDevices()
    // A edits `end` alone, so no other field carries that stamp, and B receives it.
    a.edit(s1.id, at: at("10:00")) { $0.end = at("10:15") }
    SimulatedDevice.sync(&a, &b)
    #expect(a.lost.isEmpty && b.lost.isEmpty)
    // B has seen A's 10:15 and replaces it.
    b.edit(s1.id, at: at("10:05")) { $0.end = at("10:20") }
    SimulatedDevice.sync(&a, &b)
    #expect(try record(a).value.end == at("10:20"))
    // Listed all the same, because nothing in B's copy says B had seen it.
    #expect(a.lost.map(\.value) == ["2026-12-17T10:15:00.000Z"])
    #expect(a.lost.map(\.stamp) == [FieldStamp(at: at("10:00"), device: deviceA)])
    #expect(a.lost == b.lost)

    // The same when the winner has since replaced every field the write changed.
    var (c, d) = twoDevices()
    c.edit(s1.id, at: at("11:00")) {
      $0.end = at("11:15")
      $0.kind = .breakTime
    }
    SimulatedDevice.sync(&c, &d)
    d.edit(s1.id, at: at("11:05")) {
      $0.end = at("11:20")
      $0.kind = .work
    }
    SimulatedDevice.sync(&c, &d)
    let written = FieldStamp(at: at("11:00"), device: deviceA)
    #expect(c.lost.map(\.field) == [.end, .kind])
    #expect(c.lost.map(\.stamp) == [written, written])
  }

  // MARK: Linked fields

  /// The linked fields, written out here so these tests don't take them from the code they test.
  private static let linkedFields: [Stretch.Field] = [
    .start, .jobID, .projectID, .subTaskID, .kind, .paid, .hourlyRate, .rateSetByHand,
  ]

  @Test func linkedFieldsSettleTogether() throws {
    var (a, b) = twoDevices()
    // A moves the stretch to job B, with that job's rate.
    a.edit(s1.id, at: at("10:00")) {
      $0.target.jobID = jobB
      $0.hourlyRate = 55
    }
    // B turns it into a break, which is unpaid and has no rate.
    b.edit(s1.id, at: at("10:05")) {
      $0.kind = .breakTime
      $0.paid = false
      $0.hourlyRate = nil
    }
    let fromB = try record(b)
    SimulatedDevice.sync(&a, &b)
    let merged = try record(a)
    #expect(b.records[s1.id] == merged)
    // The merge is B's set entirely, values and stamps, though A's job edit is the older one.
    for field in Self.linkedFields {
      #expect(merged.value.value(of: field) == fromB.value.value(of: field), "\(field)")
      #expect(merged.stamps[field] == fromB.stamps[field], "\(field)")
    }
    #expect(merged.value.target.jobID == jobA)
    #expect(merged.value.kind == .breakTime)
    // A's changed values are in the history, and the values it did not change are not.
    let written = FieldStamp(at: at("10:00"), device: deviceA)
    let losses = [
      LostValue<Stretch.Field>(field: .jobID, value: jobB.uuidString, stamp: written),
      LostValue<Stretch.Field>(field: .hourlyRate, value: "55", stamp: written),
    ]
    #expect(a.lost == losses)
    #expect(b.lost == losses)
  }

  @Test func aPaidBreakCannotBeBuilt() throws {
    // An unpaid work stretch with no rate, on both devices.
    let unpaid = stretch(
      testID(1), A, .work, from: "2026-12-17T08:00:00Z", to: "2026-12-17T09:00:00Z", rate: nil,
      paid: false)
    var a = SimulatedDevice(id: deviceA)
    var b = SimulatedDevice(id: deviceB)
    a.create(unpaid, at: at("09:00"))
    SimulatedDevice.sync(&a, &b)
    // A hand-sets a rate, which makes it paid. B turns it into a break.
    a.edit(unpaid.id, at: at("10:00")) {
      $0.hourlyRate = 55
      $0.rateSetByHand = true
      $0.paid = true
    }
    b.edit(unpaid.id, at: at("10:05")) { $0.kind = .breakTime }
    SimulatedDevice.sync(&a, &b)
    let merged = try #require(a.records[unpaid.id])
    #expect(b.records[unpaid.id] == merged)
    // B's set: a break, not paid, with no rate. It is not a paid break at 55.
    #expect(merged.value.kind == .breakTime)
    #expect(!merged.value.paid)
    #expect(merged.value.hourlyRate == nil)
    #expect(!merged.value.rateSetByHand)
    #expect(merged.value.amount == 0)
    // A's three values are in the history, in field order.
    let written = FieldStamp(at: at("10:00"), device: deviceA)
    let losses = [
      LostValue<Stretch.Field>(field: .paid, value: "true", stamp: written),
      LostValue<Stretch.Field>(field: .hourlyRate, value: "55", stamp: written),
      LostValue<Stretch.Field>(field: .rateSetByHand, value: "true", stamp: written),
    ]
    #expect(a.lost == losses)
    #expect(b.lost == losses)
  }

  @Test func aSubTaskNeverPairsWithAnotherJob() throws {
    let subTask = testID(0x5A)  // a sub-task of job A
    for (movedAt, pickedAt) in [("10:00", "10:05"), ("10:05", "10:00")] {
      var (a, b) = twoDevices()
      a.edit(s1.id, at: at(movedAt)) { $0.target.jobID = jobB }  // A moves it to another job
      b.edit(s1.id, at: at(pickedAt)) { $0.target.subTaskID = subTask }  // B picks one of job A's
      let fromA = try record(a)
      let fromB = try record(b)
      SimulatedDevice.sync(&a, &b)
      let merged = try record(a)
      // One side's job, project and sub-task, the later side's, and never a mix.
      let later = movedAt > pickedAt ? fromA : fromB
      #expect(
        merged.value.target == later.value.target, "moved at \(movedAt), picked at \(pickedAt)")
    }
  }

  @Test(arguments: Stretch.Field.allCases)
  func onlyTheLinkedFieldsWinTogether(_ field: Stretch.Field) throws {
    var (a, b) = twoDevices()
    let base = try record(a)
    // A edits `field` at 10:00. B edits another linked field later, at 10:05.
    let other: Stretch.Field = field == .jobID ? .kind : .jobID
    a.edit(s1.id, at: at("10:00")) { alter(field, in: &$0) }
    b.edit(s1.id, at: at("10:05")) { alter(other, in: &$0) }
    var edited = s1
    alter(field, in: &edited)
    SimulatedDevice.sync(&a, &b)
    let merged = try record(a)
    if Self.linkedFields.contains(field) {
      // B's set wins as a whole, so A's edit loses with it, and the history keeps it.
      #expect(merged.value.value(of: field) == base.value.value(of: field))
      #expect(merged.stamps[field] == base.stamps[field])
      #expect(a.lost.map(\.field) == [field])
      #expect(a.lost.map(\.value) == [edited.value(of: field)])
    } else {
      // Any other field merges on its own, so A's edit survives B's later one.
      #expect(merged.value.value(of: field) == edited.value(of: field))
      #expect(merged.stamps[field] == FieldStamp(at: at("10:00"), device: deviceA))
      #expect(a.lost.isEmpty)
    }
  }

  @Test func aSideWithNoStampsInTheSetLosesToAnyStamp() throws {
    let base = try record(twoDevices().a)
    // `stamped` has one stamp in the set, however old. `bare` has none, and its job has the greater
    // text, so a field-by-field merge would take that job from it.
    var stamped = base
    var bare = base
    for field in Self.linkedFields {
      stamped.stamps[field] = nil
      bare.stamps[field] = nil
    }
    stamped.stamps[.hourlyRate] = FieldStamp(at: at("00:00"), device: deviceA)
    bare.value.target.jobID = jobB
    bare.value.hourlyRate = 70
    for (x, y) in [(stamped, bare), (bare, stamped)] {
      let result = FieldMerge.merge(x, y)
      for field in Self.linkedFields {
        #expect(result.merged.value.value(of: field) == stamped.value.value(of: field), "\(field)")
        #expect(result.merged.stamps[field] == stamped.stamps[field], "\(field)")
      }
      #expect(result.lost.isEmpty)  // `bare`'s values were never written
    }
  }

  @Test func equalNewestStampsInTheSetGoByTheGreaterTexts() throws {
    let base = try record(twoDevices().a)
    let tie = FieldStamp(at: at("10:00"), device: deviceA)
    var job = base  // wrote `jobID` at the tie
    job.value.target.jobID = jobB
    job.stamps[.jobID] = tie
    var kind = base  // wrote `kind` at the same stamp
    kind.value.kind = .breakTime
    kind.stamps[.kind] = tie
    for (x, y) in [(job, kind), (kind, job)] {
      let merged = FieldMerge.merge(x, y).merged
      // `jobID` is the first field whose texts differ, and job B's is the greater, so `job` wins
      // every linked field, `kind` included.
      #expect(merged.value.target.jobID == jobB)
      #expect(merged.value.kind == .work)
      #expect(merged.stamps[.jobID] == tie)
      #expect(merged.stamps[.kind] == base.stamps[.kind])
    }
  }

  @Test func equalTextsAndNewestStampsGoByTheStampsInFieldOrder() throws {
    let base = try record(twoDevices().a)
    let early = FieldStamp(at: at("10:00"), device: deviceA)
    let late = FieldStamp(at: at("10:05"), device: deviceA)
    // The same values on both sides, but `jobID` and `kind` were written at the two stamps the
    // other way round.
    var x = base
    x.stamps[.jobID] = early
    x.stamps[.kind] = late
    var y = base
    y.stamps[.jobID] = late
    y.stamps[.kind] = early
    for (p, q) in [(x, y), (y, x)] {
      let merged = FieldMerge.merge(p, q).merged
      // `jobID` is the first field whose stamps differ, so `y` wins both with its own stamps.
      #expect(merged.stamps[.jobID] == late)
      #expect(merged.stamps[.kind] == early)
    }
  }

  // MARK: A crossing

  @Test func anEndBeforeTheStartIsRepaired() throws {
    var (a, b) = twoDevices()
    a.edit(s1.id, at: at("10:00")) { $0.end = at("08:20") }
    b.edit(s1.id, at: at("10:05")) { $0.start = at("08:40") }
    let fromA = try record(a)
    let fromB = try record(b)
    // The result doesn't depend on which side comes first.
    let forward = FieldMerge.merge(fromA, fromB)
    let backward = FieldMerge.merge(fromB, fromA)
    #expect(forward.merged == backward.merged)
    #expect(forward.lost == backward.lost)

    SimulatedDevice.sync(&a, &b)
    let merged = try record(a)
    #expect(merged == forward.merged)
    #expect(b.records[s1.id] == merged)
    // Field by field it would be 08:40 to 08:20. Instead B's set and end win together, flagged.
    #expect(merged.value.start == at("08:40"))
    #expect(merged.value.end == at("09:00"))
    #expect(merged.value.needsReview)
    // Every field the repair took is stamped with the newest stamp among them, B's start edit, so
    // the repaired stretch outranks what it replaced. The flag is as new. The rest is untouched.
    let newest = FieldStamp(at: at("10:05"), device: deviceB)
    for field in Self.linkedFields + [.end] { #expect(merged.stamps[field] == newest, "\(field)") }
    #expect(merged.stamps[.needsReview] == newest)
    #expect(merged.stamps[.timeZoneID] == FieldStamp(at: at("09:00"), device: deviceA))
    // A's end is in the history. A's start was the old value B had replaced, so it is not.
    let loss = LostValue<Stretch.Field>(
      field: .end, value: "2026-12-17T08:20:00.000Z",
      stamp: FieldStamp(at: at("10:00"), device: deviceA))
    #expect(forward.lost == [loss])
    #expect(a.lost == [loss])
    #expect(b.lost == [loss])
  }

  @Test func aCrossingMadeByALaterEndIsRepairedToo() throws {
    var (a, b) = twoDevices()
    a.edit(s1.id, at: at("10:00")) { $0.start = at("08:40") }
    b.edit(s1.id, at: at("10:05")) { $0.end = at("08:20") }
    SimulatedDevice.sync(&a, &b)
    let merged = try record(a)
    #expect(b.records[s1.id] == merged)
    // B wrote last this time, so its set and its end win: 08:00 to 08:20, flagged.
    #expect(merged.value.start == at("08:00"))
    #expect(merged.value.end == at("08:20"))
    #expect(merged.value.needsReview)
    #expect(merged.stamps[.needsReview] == FieldStamp(at: at("10:05"), device: deviceB))
    let loss = LostValue<Stretch.Field>(
      field: .start, value: "2026-12-17T08:40:00.000Z",
      stamp: FieldStamp(at: at("10:00"), device: deviceA))
    #expect(a.lost == [loss])
    #expect(b.lost == [loss])
  }

  @Test func anEndEqualToTheStartIsRepairedToo() throws {
    // The end is compared in whole milliseconds, so a gap under a millisecond is no gap.
    for gap in [0, 0.0004] {
      var (a, b) = twoDevices()
      a.edit(s1.id, at: at("10:00")) { $0.end = at("08:40").addingTimeInterval(gap) }
      b.edit(s1.id, at: at("10:05")) { $0.start = at("08:40") }
      SimulatedDevice.sync(&a, &b)
      let merged = try record(a)
      #expect(merged.value.start == at("08:40"), "gap \(gap)")
      #expect(merged.value.end == at("09:00"), "gap \(gap)")
      #expect(merged.value.needsReview, "gap \(gap)")
      #expect(a.lost.map(\.field) == [.end], "gap \(gap)")
    }
    // An end one millisecond after the start is a stretch, and nothing is repaired.
    var (a, b) = twoDevices()
    a.edit(s1.id, at: at("10:00")) { $0.end = at("08:40").addingTimeInterval(0.001) }
    b.edit(s1.id, at: at("10:05")) { $0.start = at("08:40") }
    SimulatedDevice.sync(&a, &b)
    let merged = try record(a)
    #expect(merged.value.end == at("08:40").addingTimeInterval(0.001))
    #expect(!merged.value.needsReview)
    #expect(a.lost.isEmpty)
  }

  @Test func theRepairLeavesFieldsOutsideTheSetAlone() throws {
    var (a, b) = twoDevices()
    a.edit(s1.id, at: at("10:00")) {
      $0.end = at("08:20")
      $0.timeZoneID = ny
    }
    b.edit(s1.id, at: at("10:05")) {
      $0.start = at("08:40")
      $0.source = .manual
    }
    SimulatedDevice.sync(&a, &b)
    let merged = try record(a)
    #expect(merged.value.start == at("08:40"))
    #expect(merged.value.end == at("09:00"))
    #expect(merged.value.needsReview)
    // Neither side's other edit was touched by the repair.
    #expect(merged.value.timeZoneID == ny)
    #expect(merged.value.source == .manual)
    #expect(a.lost.map(\.field) == [.end])
  }

  @Test func aRepairedStretchStaysRepaired() throws {
    var (a, b) = twoDevices()
    a.edit(s1.id, at: at("10:00")) { $0.end = at("08:20") }
    b.edit(s1.id, at: at("10:05")) { $0.start = at("08:40") }
    let fromA = try record(a)
    let fromB = try record(b)
    SimulatedDevice.sync(&a, &b)
    let merged = try record(a)
    #expect(merged.value.needsReview)
    #expect(merged.value.end > merged.value.start)
    // Meeting either old copy again changes nothing, and neither does the old copy's flag.
    for old in [fromA, fromB] {
      #expect(FieldMerge.merge(merged, old).merged == merged)
      #expect(FieldMerge.merge(old, merged).merged == merged)
    }
    // At an equal stamp "true" beats "false", so a copy that says "reviewed" can't clear the flag.
    var reviewed = merged
    reviewed.value.needsReview = false
    #expect(FieldMerge.merge(merged, reviewed).merged == merged)
    #expect(FieldMerge.merge(reviewed, merged).merged == merged)
  }

  @Test func aReviewMadeBeforeTheCrossingDoesNotClearTheFlag() throws {
    // The stretch was flagged when A created it, and C reviews it at 10:03, before anyone has
    // made a crossing.
    var flagged = s1
    flagged.needsReview = true
    var a = SimulatedDevice(id: deviceA)
    var b = SimulatedDevice(id: deviceB)
    var c = SimulatedDevice(id: deviceC)
    a.create(flagged, at: at("09:00"))
    SimulatedDevice.sync(&a, &b)
    SimulatedDevice.sync(&b, &c)
    a.edit(s1.id, at: at("10:00")) { $0.end = at("08:20") }
    c.edit(s1.id, at: at("10:03")) { $0.needsReview = false }
    b.edit(s1.id, at: at("10:05")) { $0.start = at("08:40") }
    // The crossing is newer than C's review, so the flag survives it, whichever way they meet.
    let (first, second) = syncedBothWays(a, b, c)
    for device in first + second {
      let merged = try record(device)
      #expect(merged.value.needsReview)
      #expect(merged.value.start == at("08:40"))
      #expect(merged.value.end == at("09:00"))
    }
  }

  @Test func theRaisedFlagIsAsNewAsAReviewTheMergeSaw() throws {
    // A flagged stretch. A shortens it at 10:00 and B moves its start at 10:05. C reviews it at
    // 10:07, and A reviews its own copy at 10:10, each before meeting anyone.
    var flagged = s1
    flagged.needsReview = true
    var a = SimulatedDevice(id: deviceA)
    var b = SimulatedDevice(id: deviceB)
    var c = SimulatedDevice(id: deviceC)
    a.create(flagged, at: at("09:00"))
    SimulatedDevice.sync(&a, &b)
    SimulatedDevice.sync(&b, &c)
    a.edit(s1.id, at: at("10:00")) { $0.end = at("08:20") }
    b.edit(s1.id, at: at("10:05")) { $0.start = at("08:40") }
    c.edit(s1.id, at: at("10:07")) { $0.needsReview = false }
    a.edit(s1.id, at: at("10:10")) { $0.needsReview = false }
    // A's and B's copies cross, and A reviewed its copy after both edits. The flag the repair
    // raises is as new as that review, so C's older review can't clear it, whichever way they meet.
    let (first, second) = syncedBothWays(a, b, c)
    let result = try record(first[0])
    for device in first + second { #expect(try record(device) == result) }
    #expect(result.value.needsReview)
    #expect(result.stamps[.needsReview] == FieldStamp(at: at("10:10"), device: deviceA))
    #expect(result.value.start == at("08:40"))
    #expect(result.value.end == at("09:00"))
  }

  @Test func aFlagValueBothSidesLoseIsListedOnce() throws {
    // A reviews the flagged stretch at 09:40, which changes only the flag, and B gets that write.
    var flagged = s1
    flagged.needsReview = true
    var a = SimulatedDevice(id: deviceA)
    var b = SimulatedDevice(id: deviceB)
    a.create(flagged, at: at("09:00"))
    SimulatedDevice.sync(&a, &b)
    a.edit(s1.id, at: at("09:40")) { $0.needsReview = false }
    SimulatedDevice.sync(&a, &b)
    a.edit(s1.id, at: at("10:00")) { $0.end = at("08:20") }
    b.edit(s1.id, at: at("10:05")) { $0.start = at("08:40") }
    let fromA = try record(a)
    let fromB = try record(b)
    // The crossing flags the stretch again, so both sides lose the same "reviewed", a single write.
    let end = LostValue<Stretch.Field>(
      field: .end, value: "2026-12-17T08:20:00.000Z",
      stamp: FieldStamp(at: at("10:00"), device: deviceA))
    let review = LostValue<Stretch.Field>(
      field: .needsReview, value: "false", stamp: FieldStamp(at: at("09:40"), device: deviceA))
    #expect(FieldMerge.merge(fromA, fromB).lost == [end, review])
    #expect(FieldMerge.merge(fromB, fromA).lost == [end, review])
  }

  @Test func severalLostValuesOfOneFieldComeOldestFirst() throws {
    // A reviews the flagged stretch at 09:40 and B at 09:50, each on its own copy.
    var flagged = s1
    flagged.needsReview = true
    var a = SimulatedDevice(id: deviceA)
    var b = SimulatedDevice(id: deviceB)
    a.create(flagged, at: at("09:00"))
    SimulatedDevice.sync(&a, &b)
    a.edit(s1.id, at: at("09:40")) { $0.needsReview = false }
    b.edit(s1.id, at: at("09:50")) { $0.needsReview = false }
    a.edit(s1.id, at: at("10:00")) { $0.end = at("08:20") }
    b.edit(s1.id, at: at("10:05")) { $0.start = at("08:40") }
    let fromA = try record(a)
    let fromB = try record(b)
    // The crossing flags the stretch again, so both reviews are replaced, and both are history.
    let end = LostValue<Stretch.Field>(
      field: .end, value: "2026-12-17T08:20:00.000Z",
      stamp: FieldStamp(at: at("10:00"), device: deviceA))
    let reviewByA = LostValue<Stretch.Field>(
      field: .needsReview, value: "false", stamp: FieldStamp(at: at("09:40"), device: deviceA))
    let reviewByB = LostValue<Stretch.Field>(
      field: .needsReview, value: "false", stamp: FieldStamp(at: at("09:50"), device: deviceB))
    #expect(FieldMerge.merge(fromA, fromB).lost == [end, reviewByA, reviewByB])
    #expect(FieldMerge.merge(fromB, fromA).lost == [end, reviewByA, reviewByB])
  }

  @Test func threeDevicesConvergeThroughACrossing() throws {
    var (a, b, c) = threeDevices()
    a.edit(s1.id, at: at("10:00")) { $0.end = at("08:20") }
    b.edit(s1.id, at: at("10:05")) { $0.start = at("08:40") }
    c.edit(s1.id, at: at("09:30")) {  // before either of them, and partly outside the set
      $0.target.jobID = jobB
      $0.timeZoneID = ny
    }
    let (first, second) = syncedBothWays(a, b, c)
    let result = try record(first[0])
    for device in first + second { #expect(try record(device) == result) }
    #expect(result.value.start == at("08:40"))  // B's set and end, flagged
    #expect(result.value.end == at("09:00"))
    #expect(result.value.needsReview)
    #expect(result.value.target.jobID == jobA)  // B's set beats C's earlier job edit
    #expect(result.value.timeZoneID == ny)  // C's edit outside the set stays
  }

  /// Known limit: the repair looks at two copies at a time, so three copies that meet in another
  /// order can end differently. Here the first order meets a crossing on the way and flags the
  /// stretch, and the second never does. If the merge ever becomes order-free, change this test.
  @Test func knownLimitThreeCopiesCanEndDifferentlyInDifferentOrders() throws {
    var (a, b, c) = threeDevices()
    a.edit(s1.id, at: at("10:00")) { $0.end = at("08:20") }
    b.edit(s1.id, at: at("10:05")) { $0.start = at("08:40") }
    c.edit(s1.id, at: at("10:07")) { $0.end = at("09:30") }
    let (first, second) = syncedBothWays(a, b, c)
    // Within each order the three devices agree.
    let one = try record(first[0])
    let two = try record(second[0])
    for device in first { #expect(try record(device) == one) }
    for device in second { #expect(try record(device) == two) }
    // Both orders end at 08:40 to 09:30, but only the first met a crossing, so only it is flagged.
    for result in [one, two] {
      #expect(result.value.start == at("08:40"))
      #expect(result.value.end == at("09:30"))
    }
    #expect(one.value.needsReview)
    #expect(!two.value.needsReview)
  }

  /// The same limit, with a different result: both orders meet a crossing and flag the stretch, but
  /// they keep different sets. If the merge ever becomes order-free, change this test too.
  @Test func knownLimitTheOrderCanChangeWhichSetSurvives() throws {
    var (a, b, c) = threeDevices()
    a.edit(s1.id, at: at("10:02")) {
      $0.start = at("08:10")
      $0.end = at("08:15")
    }
    c.edit(s1.id, at: at("10:01")) { $0.end = at("08:45") }
    c.edit(s1.id, at: at("10:07")) { $0.start = at("08:30") }
    b.edit(s1.id, at: at("10:08")) { $0.end = at("08:15") }
    let (first, second) = syncedBothWays(a, b, c)
    let one = try record(first[0])
    let two = try record(second[0])
    for device in first { #expect(try record(device) == one) }
    for device in second { #expect(try record(device) == two) }
    // A–B meets no crossing, then C's start crosses their end, and A's set (with B's end) wins. In
    // the other order A–C crosses first and C's set wins, then B's end crosses C's start, and B's
    // set, which is the original one, wins. A's edit is gone from the second result.
    for result in [one, two] {
      #expect(result.value.end == at("08:15"))
      #expect(result.value.needsReview)
    }
    #expect(one.value.start == at("08:10"))
    #expect(two.value.start == at("08:00"))
  }

  // MARK: A repaired stretch outranks what it replaced

  /// B moves the start to 08:40 at 10:05, and A, offline, ends the stretch at 08:20 at 10:07. A
  /// then pulls B's copy. The two cross, so the repair keeps A's set and end and sets B's start
  /// aside. B's own copy is returned too, as it stays until B syncs.
  private func repairedOnA() throws -> (a: SimulatedDevice, staleB: Versioned<Stretch>) {
    var (a, b) = twoDevices()
    b.edit(s1.id, at: at("10:05")) { $0.start = at("08:40") }
    a.edit(s1.id, at: at("10:07")) { $0.end = at("08:20") }
    let staleB = try record(b)
    SimulatedDevice.sync(&a, &b)  // A pulls B's copy. `staleB` is what B itself still holds.
    return (a, staleB)
  }

  private var setAside: LostValue<Stretch.Field> {
    LostValue(
      field: .start, value: "2026-12-17T08:40:00.000Z",
      stamp: FieldStamp(at: at("10:05"), device: deviceB))
  }

  @Test func aStaleCopyCannotBringBackAReplacedEdit() throws {
    let repaired = try repairedOnA()
    var a = repaired.a
    let staleB = repaired.staleB
    #expect(try record(a).value.start == at("08:00"))
    #expect(try record(a).value.end == at("08:20"))
    #expect(try record(a).value.needsReview)
    #expect(a.lost == [setAside])
    // At 10:30 the user sets the end to 08:50 and reviews it.
    a.edit(s1.id, at: at("10:30")) {
      $0.end = at("08:50")
      $0.needsReview = false
    }
    let fromA = try record(a)
    // B's stale copy still holds the start edit. It can't bring it back, whichever comes first.
    for (x, y) in [(fromA, staleB), (staleB, fromA)] {
      let result = FieldMerge.merge(x, y)
      #expect(result.merged == fromA)
      #expect(result.merged.value.start == at("08:00"))
      #expect(result.merged.value.end == at("08:50"))
      #expect(!result.merged.value.needsReview)
      #expect(result.lost == [setAside])
    }
  }

  @Test func aStaleCopyCannotUndoAReviewOfARepairedStretch() throws {
    var (a, b, c) = threeDevices()
    a.edit(s1.id, at: at("10:07")) { $0.end = at("08:20") }
    b.edit(s1.id, at: at("10:05")) { $0.start = at("08:40") }
    SimulatedDevice.sync(&b, &c)  // C gets B's copy and goes offline
    SimulatedDevice.sync(&a, &b)  // A's set and end win, flagged
    #expect(try record(a).value.needsReview)
    a.edit(s1.id, at: at("10:20")) { $0.needsReview = false }  // the user reviews
    let reviewed = try record(a)
    let stale = try record(c)
    // C's copy holds B's edit, which the repair set aside. It changes neither value nor review.
    for (x, y) in [(reviewed, stale), (stale, reviewed)] {
      #expect(FieldMerge.merge(x, y).merged == reviewed)
    }
  }

  @Test func theOtherDevicesCopyCannotUndoWhatTheUserDidToARepairedStretch() throws {
    // After the repair the user only reviews it, or also fixes the rate, a field of the set.
    let changes: [(name: String, change: (inout Stretch) -> Void)] = [
      ("a review", { $0.needsReview = false }),
      (
        "a new end, a rate and a review",
        {
          $0.end = at("08:50")
          $0.hourlyRate = 55
          $0.needsReview = false
        }
      ),
    ]
    for (name, change) in changes {
      let repaired = try repairedOnA()
      var a = repaired.a
      a.edit(s1.id, at: at("10:30"), change)
      let fromA = try record(a)
      for (x, y) in [(fromA, repaired.staleB), (repaired.staleB, fromA)] {
        let merged = FieldMerge.merge(x, y).merged
        #expect(merged == fromA, "\(name)")
        #expect(merged.value.start == at("08:00"), "\(name)")
      }
    }
  }

  @Test func aSetEditOlderThanTheRepairLosesToIt() throws {
    // This pins a cost of the rule: the repaired set is as new as the newest write it replaced,
    // 10:07, so a third device's job edit at 10:06 loses to it, and the history keeps it.
    var (a, b, c) = threeDevices()
    a.edit(s1.id, at: at("10:07")) { $0.end = at("08:20") }
    b.edit(s1.id, at: at("10:05")) { $0.start = at("08:40") }
    c.edit(s1.id, at: at("10:06")) { $0.target.jobID = jobB }
    SimulatedDevice.sync(&a, &b)
    let repaired = try record(a)
    let fromC = try record(c)
    let loss = LostValue<Stretch.Field>(
      field: .jobID, value: jobB.uuidString, stamp: FieldStamp(at: at("10:06"), device: deviceC))
    for (x, y) in [(repaired, fromC), (fromC, repaired)] {
      let result = FieldMerge.merge(x, y)
      #expect(result.merged == repaired)
      #expect(result.merged.value.target.jobID == jobA)
      #expect(result.lost == [loss])
    }
  }

  @Test func repairedFieldsAreStampedWithTheNewestWriteTheyReplace() throws {
    // Both devices write at 10:05, so the device decides which stamp is newer: B's.
    let newest = FieldStamp(at: at("10:05"), device: deviceB)
    let edits: [((inout Stretch) -> Void, (inout Stretch) -> Void)] = [
      ({ $0.start = at("08:40") }, { $0.end = at("08:20") }),
      ({ $0.end = at("08:20") }, { $0.start = at("08:40") }),
    ]
    for (editA, editB) in edits {
      var (a, b) = twoDevices()
      a.edit(s1.id, at: at("10:05"), editA)
      b.edit(s1.id, at: at("10:05"), editB)
      let fromA = try record(a)
      let fromB = try record(b)
      for (x, y) in [(fromA, fromB), (fromB, fromA)] {
        let merged = FieldMerge.merge(x, y).merged
        // B's stamp is the newest, so B's side wins the set and the end, and all get that stamp.
        #expect(merged.value.needsReview)
        for field in Self.linkedFields + [.end] {
          #expect(merged.stamps[field] == newest, "\(field)")
        }
        #expect(merged.stamps[.needsReview] == newest)
        #expect(merged.stamps[.timeZoneID] == FieldStamp(at: at("09:00"), device: deviceA))
      }
    }
  }

  @Test func knownLimitAnAlreadyCrossedCopyIsNotAbsorbed() {
    // A merge never leaves a copy that crosses, and no device writes two jobs under one stamp, so
    // real data never gets here. It shows where the law "merging in a copy that was already merged
    // in changes nothing" stops: at a copy that already crosses. It pins what the merge does now,
    // and changes if its rule does.
    let created = FieldStamp(at: at("09:00"), device: deviceA)
    let shared = FieldStamp(at: at("10:10"), device: deviceC)
    func copy(job: UUID, end: Date, endStamp: FieldStamp) -> Versioned<Stretch> {
      var value = s1
      value.target.jobID = job
      value.end = end
      var stamps = Dictionary(uniqueKeysWithValues: Stretch.Field.allCases.map { ($0, created) })
      stamps[.jobID] = shared
      stamps[.end] = endStamp
      return Versioned(value: value, stamps: stamps)
    }
    let crossed = copy(job: jobB, end: at("07:50"), endStamp: shared)  // ends before it starts
    let other = copy(job: jobA, end: at("09:00"), endStamp: created)
    #expect(!crossed.value.needsReview)

    // The merge is still symmetric, and it flags the copy even when merged with itself.
    let merged = FieldMerge.merge(crossed, other).merged
    #expect(FieldMerge.merge(other, crossed).merged == merged)
    #expect(merged.value.target.jobID == jobA)
    #expect(merged.value.end == at("09:00"))
    #expect(merged.value.needsReview)
    let twin = FieldMerge.merge(crossed, crossed).merged
    #expect(twin.value.needsReview)
    #expect(twin != crossed)

    // The repair took the other copy's values, but merging the crossed copy in again takes its
    // job back, because their stamps tie. So the merge does not absorb the copy it merged.
    let again = FieldMerge.merge(merged, crossed).merged
    #expect(again != merged)
    #expect(again.value.target.jobID == jobB)
    #expect(again.value.end == at("09:00"))
  }

  // MARK: Stamp precision

  @Test func stampsThatDifferBelowAMillisecondAreEqual() {
    let whole = FieldStamp(at: at("09:00"), device: deviceA)
    let below = FieldStamp(at: at("09:00").addingTimeInterval(0.0004), device: deviceA)
    #expect(below == whole)  // 0.4 ms rounds down
    #expect(!(below < whole) && !(whole < below))
    #expect(Set([whole, below]).count == 1)
    #expect(below.at == at("09:00"))
    let above = FieldStamp(at: at("09:00").addingTimeInterval(0.0006), device: deviceA)
    let nextMillisecond = FieldStamp(at: at("09:00").addingTimeInterval(0.001), device: deviceA)
    #expect(above == nextMillisecond)  // 0.6 ms rounds up
    #expect(whole < above)
  }

  @Test func aDecodedStampIsRoundedToTheMillisecond() throws {
    struct Raw: Codable {  // the same keys as `FieldStamp`, with the time left as it was
      var at: Date
      var device: DeviceID
    }
    let json = try JSONEncoder().encode(
      Raw(at: at("09:00").addingTimeInterval(0.0004), device: deviceA))
    let decoded = try JSONDecoder().decode(FieldStamp.self, from: json)
    #expect(decoded == FieldStamp(at: at("09:00"), device: deviceA))
    #expect(decoded.at == at("09:00"))
    let again = try JSONDecoder().decode(FieldStamp.self, from: JSONEncoder().encode(decoded))
    #expect(again == decoded)
  }

  @Test func aStampRoundedToTheMillisecondIsTheSameWriteAsTheOriginal() throws {
    // A creates the stretch at 09:00:00.0004. B holds the copy that a store keeping milliseconds
    // hands back, stamped 09:00:00.000. A stamp is rounded when it is made, so both are one write.
    var a = SimulatedDevice(id: deviceA)
    a.create(s1, at: at("09:00").addingTimeInterval(0.0004))
    let rounded = FieldStamp(at: at("09:00"), device: deviceA)
    var b = SimulatedDevice(id: deviceB)
    let stamps = Dictionary(uniqueKeysWithValues: Stretch.Field.allCases.map { ($0, rounded) })
    b.records[s1.id] = Versioned(value: s1, stamps: stamps)
    a.edit(s1.id, at: at("10:00")) { $0.end = at("10:30") }
    b.edit(s1.id, at: at("10:01")) { $0.target.jobID = jobB }
    SimulatedDevice.sync(&a, &b)
    let merged = try record(a)
    #expect(merged.value.end == at("10:30"))
    #expect(merged.value.target.jobID == jobB)
    // It is one creation stamp however each side holds it, so neither base value is listed.
    #expect(a.lost.map(\.field) == [])
    #expect(b.lost.map(\.field) == [])
  }

  // MARK: The Stretch conformance

  /// Gives `field` a value different from `s1`'s. The switch is exhaustive, so a new
  /// `Stretch.Field` stops this file compiling until it is covered here.
  private func alter(_ field: Stretch.Field, in stretch: inout Stretch) {
    switch field {
    case .start: stretch.start = stretch.start.addingTimeInterval(-60)
    case .end: stretch.end = stretch.end.addingTimeInterval(60)
    case .jobID: stretch.target.jobID = jobB
    case .projectID: stretch.target.projectID = projectX
    case .subTaskID: stretch.target.subTaskID = testID(0x5A)
    case .kind: stretch.kind = .breakTime
    case .paid: stretch.paid = false
    case .hourlyRate: stretch.hourlyRate = 55
    case .rateSetByHand: stretch.rateSetByHand = true
    case .timeZoneID: stretch.timeZoneID = "America/New_York"
    case .source: stretch.source = .manual
    case .sessionID: stretch.sessionID = testID(0x5E)
    case .edited: stretch.edited = true
    case .needsReview: stretch.needsReview = true
    case .deletedAt: stretch.meta.deletedAt = at("10:00")
    }
  }

  @Test(arguments: Stretch.Field.allCases)
  func copyMovesExactlyOneField(_ field: Stretch.Field) {
    let original = s1
    var source = original
    alter(field, in: &source)
    #expect(
      source.value(of: field) != original.value(of: field), "the test's change alters \(field)")
    var target = original
    Stretch.copy(field, from: source, into: &target)
    #expect(target.value(of: field) == source.value(of: field))
    for other in Stretch.Field.allCases where other != field {
      #expect(
        target.value(of: other) == original.value(of: other), "copying \(field) moved \(other)")
    }
    #expect(target.id == original.id)
    #expect(target.meta.modifiedAt == original.meta.modifiedAt)
    #expect(target.meta.modifiedBy == original.meta.modifiedBy)
  }

  @Test func theStretchLinksItsEightFieldsAndRepairsACrossing() throws {
    #expect(Stretch.linkedFields == Set(Self.linkedFields))
    #expect(s1.mergeRepair == nil)
    var crossing = s1
    crossing.end = crossing.start
    let repair = try #require(crossing.mergeRepair)
    #expect(repair.fields == Set(Self.linkedFields).union([.end]))
    #expect(repair.flag == .needsReview)
    var flagged = crossing
    repair.raiseFlag(&flagged)
    #expect(flagged.needsReview)
    #expect(!crossing.needsReview)
    // An end a millisecond after the start is not a crossing.
    var short = s1
    short.end = short.start.addingTimeInterval(0.001)
    #expect(short.mergeRepair == nil)
  }

  // MARK: Other record types

  @Test func aTypeWithNoLinksAndNoRuleMergesFieldByField() {
    let base = FieldStamp(at: at("09:00"), device: deviceA)
    let early = FieldStamp(at: at("10:00"), device: deviceA)
    let late = FieldStamp(at: at("10:05"), device: deviceB)
    let x = Versioned(value: Pair(left: "x", right: "r"), stamps: [.left: early, .right: base])
    let y = Versioned(value: Pair(left: "l", right: "y"), stamps: [.left: base, .right: late])
    for (p, q) in [(x, y), (y, x)] {
      let result = FieldMerge.merge(p, q)
      #expect(result.merged.value == Pair(left: "x", right: "y"))
      #expect(result.merged.stamps == [.left: early, .right: late])
      #expect(result.lost.isEmpty)
    }
  }

  @Test func aTypeCanLinkItsOwnFields() {
    let base = FieldStamp(at: at("09:00"), device: deviceA)
    let early = FieldStamp(at: at("10:00"), device: deviceA)
    let late = FieldStamp(at: at("10:05"), device: deviceB)
    // `low` and `label` are linked. One side wrote `low`, and the other wrote `label` later.
    let x = Versioned(
      value: Span(low: 3, high: 9, label: "a", checked: false),
      stamps: [.low: early, .high: base, .label: base, .checked: base])
    let y = Versioned(
      value: Span(low: 2, high: 9, label: "b", checked: false),
      stamps: [.low: base, .high: base, .label: late, .checked: base])
    for (p, q) in [(x, y), (y, x)] {
      let result = FieldMerge.merge(p, q)
      #expect(result.merged.value == y.value)
      #expect(result.merged.stamps == y.stamps)
      #expect(result.lost == [LostValue<Span.Field>(field: .low, value: "3", stamp: early)])
    }
  }

  @Test func aTypeCanRepairWithItsOwnRule() {
    let base = FieldStamp(at: at("09:00"), device: deviceA)
    let early = FieldStamp(at: at("10:00"), device: deviceA)
    let late = FieldStamp(at: at("10:05"), device: deviceB)
    // One side lowered `high` to 4 and the other raised `low` to 6, which crosses.
    let x = Versioned(
      value: Span(low: 2, high: 4, label: "a", checked: false),
      stamps: [.low: base, .high: early, .label: base, .checked: base])
    let y = Versioned(
      value: Span(low: 6, high: 9, label: "b", checked: false),
      stamps: [.low: late, .high: base, .label: late, .checked: base])
    for (p, q) in [(x, y), (y, x)] {
      let result = FieldMerge.merge(p, q)
      // The later side's `low` and `label` and its `high`, all stamped with the newest stamp among
      // them, and flagged as new.
      #expect(result.merged.value == Span(low: 6, high: 9, label: "b", checked: true))
      #expect(
        result.merged.stamps == [.low: late, .high: late, .label: late, .checked: late])
      #expect(result.lost == [LostValue<Span.Field>(field: .high, value: "4", stamp: early)])
    }
  }
}

/// A record with no links and no rule, so it conforms with the three original requirements only.
private struct Pair: FieldMergeable {
  enum Field: CaseIterable { case left, right }
  var left: String
  var right: String

  static func copy(_ field: Field, from source: Pair, into target: inout Pair) {
    switch field {
    case .left: target.left = source.left
    case .right: target.right = source.right
    }
  }

  func value(of field: Field) -> String? {
    switch field {
    case .left: left
    case .right: right
    }
  }
}

/// A record that links `low` and `label`, and repairs a `high` that is not above `low`.
private struct Span: FieldMergeable {
  enum Field: CaseIterable { case low, high, label, checked }
  var low: Int
  var high: Int
  var label: String
  var checked: Bool

  static func copy(_ field: Field, from source: Span, into target: inout Span) {
    switch field {
    case .low: target.low = source.low
    case .high: target.high = source.high
    case .label: target.label = source.label
    case .checked: target.checked = source.checked
    }
  }

  func value(of field: Field) -> String? {
    switch field {
    case .low: "\(low)"
    case .high: "\(high)"
    case .label: label
    case .checked: checked ? "true" : "false"
    }
  }

  static var linkedFields: Set<Field> { [.low, .label] }

  var mergeRepair: MergeRepair<Span>? {
    guard high <= low else { return nil }
    return MergeRepair(fields: [.low, .label, .high], flag: .checked) { $0.checked = true }
  }
}
