// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

/// Fields that merge as one set, such as a job and its sub-task, and the hooks that let a record
/// type link its own fields or repair its own crossing. The rules that work field by field are in
/// `FieldMergeTests`.
@Suite struct FieldMergeLinkedFieldsTests: MergeFixtures {
  // MARK: Linked fields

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

  @Test func aSetWithNoStampsOnEitherSideGoesByTheGreaterTexts() throws {
    let base = try record(twoDevices().a)
    // Neither side has a stamp in the set, so they tie, and the greater texts decide, as for one
    // field with no stamps. `bigJob` holds job B, the greater job text. `newerEnd` wrote the end
    // later than anything else, so it is the side the merge starts from, and that must not make it
    // win the set.
    var bigJob = base
    var newerEnd = base
    for field in Self.linkedFields {
      bigJob.stamps[field] = nil
      newerEnd.stamps[field] = nil
    }
    bigJob.value.target.jobID = jobB
    newerEnd.value.end = at("10:30")
    newerEnd.stamps[.end] = FieldStamp(at: at("10:00"), device: deviceA)
    for (x, y) in [(bigJob, newerEnd), (newerEnd, bigJob)] {
      let result = FieldMerge.merge(x, y)
      for field in Self.linkedFields {
        #expect(result.merged.value.value(of: field) == bigJob.value.value(of: field), "\(field)")
        #expect(result.merged.stamps[field] == nil, "\(field)")
      }
      // The end is not in the set, so its newer stamp wins it on its own.
      #expect(result.merged.value.end == at("10:30"))
      #expect(result.merged.stamps[.end] == newerEnd.stamps[.end])
      #expect(result.lost.isEmpty)  // the set was never written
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
