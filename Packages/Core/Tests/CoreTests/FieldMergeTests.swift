// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation
import Testing
import Core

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
    #expect(first.value.target.jobID == jobB)  // C's, which nobody else touched
    #expect(first.value.meta.deletedAt == at("10:03"))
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
    stamped.value.hourlyRate = 55
    stamped.stamps[.hourlyRate] = FieldStamp(at: at("00:00"), device: deviceA)  // however old
    var bare = base
    bare.value.hourlyRate = 70
    bare.stamps[.hourlyRate] = nil
    for (x, y) in [(stamped, bare), (bare, stamped)] {
      let result = FieldMerge.merge(x, y)
      #expect(result.merged.value.hourlyRate == 55)
      #expect(result.merged.stamps[.hourlyRate] == stamped.stamps[.hourlyRate])
      // An unstamped value was never written, so there is nothing to restore.
      #expect(result.lost.isEmpty)
    }
  }

  @Test func bothStampsMissingCountAsEqualAndStayMissing() throws {
    let base = try record(twoDevices().a)
    var yes = base
    yes.value.paid = true
    yes.stamps[.paid] = nil
    var no = base
    no.value.paid = false
    no.stamps[.paid] = nil
    for (x, y) in [(yes, no), (no, yes)] {
      let result = FieldMerge.merge(x, y)
      #expect(result.merged.value.paid)  // the greater text: "true" > "false"
      #expect(result.merged.stamps[.paid] == nil)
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
}
