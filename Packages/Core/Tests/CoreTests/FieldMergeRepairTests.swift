// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

/// What a merge does when it builds a stretch whose end is not after its start: it takes the
/// linked set and the end from the side that wrote last, flags the stretch, and stamps the repaired
/// fields so no older copy can undo the repair. The linked-set rules themselves are in
/// `FieldMergeLinkedFieldsTests`.
@Suite struct FieldMergeRepairTests: MergeFixtures {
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
    // A merge of copies that don't cross never leaves one that does, and no device writes two jobs
    // under one stamp, so real data never gets here. It shows where the law "merging in a copy that
    // was already merged in changes nothing" stops: at a copy that already crosses. It pins what
    // the merge does now, and changes if its rule does.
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
}
