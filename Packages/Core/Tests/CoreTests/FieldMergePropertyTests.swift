// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation
import Testing
import Core

/// Seeded random runs over `FieldMerge.merge`, for what must hold whatever the copies hold. The
/// runs are fixed by their seeds, so a failure names the run and can be replayed.
///
/// Two kinds of copy are tried. Arbitrary ones give every field its own random value and stamp,
/// with stamps shared between fields and between copies often enough to force ties. Device copies
/// come from simulated devices that edit and sync at random, so they only hold what real edits and
/// merges can make.
@Suite struct FieldMergePropertyTests {
  @Test func pairsOfArbitraryCopies() {
    var rng = SplitMix64(seed: 0x71AE_5EED)
    var failures: [String] = []
    var repairs = 0
    for run in 0..<1_500 {
      let x = randomCopy(&rng)
      let y = randomCopy(&rng)
      let found = problems(x, y)
      if !found.isEmpty { failures.append(report("pair \(run)", found, x, y)) }
      if crosses(x, y) { repairs += 1 }
    }
    #expect(failures.isEmpty, Comment(rawValue: failures.prefix(3).joined(separator: "\n")))
    #expect(repairs >= 50, "the runs include crossings: \(repairs)")
  }

  @Test func pairsOfDeviceCopies() {
    var rng = SplitMix64(seed: 0xDE71_CE50)
    var failures: [String] = []
    var repairs = 0
    for run in 0..<500 {
      let copies = deviceCopies(&rng)
      for (x, y) in [(copies[0], copies[1]), (copies[1], copies[2]), (copies[0], copies[2])] {
        let found = problems(x, y)
        if !found.isEmpty { failures.append(report("device pair \(run)", found, x, y)) }
        if crosses(x, y) { repairs += 1 }
      }
    }
    #expect(failures.isEmpty, Comment(rawValue: failures.prefix(3).joined(separator: "\n")))
    #expect(repairs >= 15, "the runs include crossings: \(repairs)")
  }

  @Test func threeArbitraryCopies() {
    var rng = SplitMix64(seed: 0x3C0B_1E5)
    var failures: [String] = []
    var crossings = 0
    for run in 0..<1_500 {
      let copies = (0..<3).map { _ in randomCopy(&rng, flagged: false) }
      let (found, crossed) = tripleProblems(copies[0], copies[1], copies[2])
      if !found.isEmpty { failures.append(report("triple \(run)", found, copies)) }
      if crossed { crossings += 1 }
    }
    #expect(failures.isEmpty, Comment(rawValue: failures.prefix(3).joined(separator: "\n")))
    #expect(crossings >= 100, "the runs include crossings: \(crossings)")
  }

  @Test func threeDeviceCopies() {
    var rng = SplitMix64(seed: 0xDE71_3C0B)
    var failures: [String] = []
    var crossings = 0
    for run in 0..<1_500 {
      let copies = deviceCopies(&rng).map { unflagged($0) }
      let (found, crossed) = tripleProblems(copies[0], copies[1], copies[2])
      if !found.isEmpty { failures.append(report("device triple \(run)", found, copies)) }
      if crossed { crossings += 1 }
    }
    #expect(failures.isEmpty, Comment(rawValue: failures.prefix(3).joined(separator: "\n")))
    #expect(crossings >= 25, "the runs include crossings: \(crossings)")
  }

  @Test func aFurtherEditAfterAMergeIsAheadOfBothCopies() {
    var rng = SplitMix64(seed: 0x11AA_0003)
    var failures: [String] = []
    var repairs = 0
    var edits = 0
    for run in 0..<1_000 {
      let copies = deviceCopies(&rng)
      for (a, b) in [(copies[0], copies[1]), (copies[1], copies[2]), (copies[0], copies[2])] {
        let merged = FieldMerge.merge(a, b).merged
        // A device that holds the merge edits it, consistently and later than every write so far.
        var device = SimulatedDevice(id: deviceA)
        device.records[merged.value.id] = merged
        device.edit(merged.value.id, at: clock("12:00")) { mutate(&$0, &rng) }
        guard let edited = device.records[merged.value.id] else { continue }
        if crosses(a, b) { repairs += 1 }
        if edited != merged { edits += 1 }
        // Neither copy it came from can take anything back from the edited one, in either order.
        for copy in [a, b] {
          for (x, y) in [(edited, copy), (copy, edited)]
          where FieldMerge.merge(x, y).merged != edited {
            let found = ["a copy that the merge absorbed changed what was edited after it"]
            failures.append(report("history \(run)", found, a, b, merged, edited))
          }
        }
      }
    }
    #expect(failures.isEmpty, Comment(rawValue: failures.prefix(3).joined(separator: "\n")))
    #expect(repairs >= 30, "the runs include repaired merges: \(repairs)")
    #expect(edits >= 1_500, "the runs include edits that changed something: \(edits)")
  }

  @Test func fourCopiesInAChainEndEqualAfterOneMoreRound() {
    var rng = SplitMix64(seed: 0x4C0B_1E57)
    var failures: [String] = []
    var behind = 0
    for run in 0..<300 {
      var copies = (0..<4).map { _ in randomCopy(&rng, flagged: false) }
      let original = copies
      func sync(_ i: Int, _ j: Int) {
        let merged = FieldMerge.merge(copies[i], copies[j]).merged
        copies[i] = merged
        copies[j] = merged
      }
      func equal() -> Bool { copies.dropFirst().allSatisfy { $0 == copies[0] } }
      let chain = [(0, 1), (1, 2), (2, 3), (3, 0)]
      for (i, j) in chain { sync(i, j) }
      if !equal() { behind += 1 }
      for (i, j) in chain { sync(i, j) }
      if !equal() {
        failures.append(report("chain \(run)", ["still unequal after two rounds"], original))
      }
    }
    #expect(failures.isEmpty, Comment(rawValue: failures.prefix(3).joined(separator: "\n")))
    // One pass of the chain leaves the second copy behind, as it would for any merge.
    #expect(behind >= 100, "the first round leaves devices unequal: \(behind)")
  }
}

// MARK: The properties

/// The fields that win a merge together, written out here so these runs don't take them from the
/// code they test.
private let linked: [Stretch.Field] = [
  .start, .jobID, .projectID, .subTaskID, .kind, .paid, .hourlyRate, .rateSetByHand,
]

private func isConsistent(_ copy: Versioned<Stretch>) -> Bool {
  copy.value.end > copy.value.start
}

private func sameField(
  _ field: Stretch.Field, _ x: Versioned<Stretch>, _ y: Versioned<Stretch>
) -> Bool {
  x.value.value(of: field) == y.value.value(of: field) && x.stamps[field] == y.stamps[field]
}

/// The copy with the newer write to `field`: the greater stamp, then the greater text, with a
/// missing one below any other.
private func newerWrite(
  _ field: Stretch.Field, _ x: Versioned<Stretch>, _ y: Versioned<Stretch>
) -> Versioned<Stretch> {
  switch (x.stamps[field], y.stamps[field]) {
  case (let sx?, let sy?) where sx != sy: return sx > sy ? x : y
  case (_?, nil): return x
  case (nil, _?): return y
  default: break
  }
  switch (x.value.value(of: field), y.value.value(of: field)) {
  case (let tx?, let ty?): return tx >= ty ? x : y
  case (_?, nil): return x
  case (nil, _?): return y
  default: return x
  }
}

/// `p > q`, where nil is below everything.
private func isAbove<T: Comparable>(_ p: T?, _ q: T?) -> Bool {
  switch (p, q) {
  case (let p?, let q?): p > q
  case (_?, nil): true
  case (nil, _): false
  }
}

/// True when merging `x` and `y` without a repair would leave the end at or before the start: the
/// linked fields come from the copy that wrote one of them last, and the end from its newer write.
private func crosses(_ x: Versioned<Stretch>, _ y: Versioned<Stretch>) -> Bool {
  let newestX = linked.compactMap { x.stamps[$0] }.max()
  let newestY = linked.compactMap { y.stamps[$0] }.max()
  var setFromX = isAbove(newestX, newestY)
  if newestX == newestY {  // equal newest stamps: the first linked field whose texts differ decides
    let texts = linked.map { ($0, x.value.value(of: $0), y.value.value(of: $0)) }
    setFromX = texts.first { $0.1 != $0.2 }.map { isAbove($0.1, $0.2) } ?? true
  }
  let start = (setFromX ? x : y).value.start
  return newerWrite(.end, x, y).value.end.millis <= start.millis
}

/// Everything wrong with merging `x` and `y`, as sentences. Both copies must be consistent.
private func problems(_ x: Versioned<Stretch>, _ y: Versioned<Stretch>) -> [String] {
  var found: [String] = []
  let forward = FieldMerge.merge(x, y)
  let backward = FieldMerge.merge(y, x)
  let merged = forward.merged

  // The laws.
  if merged != backward.merged { found.append("merge(a, b) != merge(b, a)") }
  if forward.lost != backward.lost {
    found.append("lost differs between merge(a, b) and merge(b, a)")
  }
  let twin = FieldMerge.merge(x, x)
  if twin.merged != x || !twin.lost.isEmpty { found.append("merge(a, a) != a") }
  for (name, copy) in [("a", x), ("b", y)] {
    if FieldMerge.merge(merged, copy).merged != merged {
      found.append("merge(merge(a, b), \(name)) != merge(a, b)")
    }
    if FieldMerge.merge(copy, merged).merged != merged {
      found.append("merge(\(name), merge(a, b)) != merge(a, b)")
    }
  }

  // A merge of two stretches is a stretch.
  if !isConsistent(merged) { found.append("the merged end is not after the start") }

  // Every field but the linked ones, `end` and the flag goes to its newer write.
  for field in Stretch.Field.allCases
  where !linked.contains(field) && field != .end && field != .needsReview {
    if !sameField(field, merged, newerWrite(field, x, y)) {
      found.append("\(field) did not go to its newer write")
    }
  }

  if crosses(x, y) {
    // A repair takes the set and the end from a single side, stamps every one of them with the
    // newest stamp among them on either side, and flags the stretch, with a stamp as new.
    let repairFields = linked + [.end]
    let fromX = repairFields.allSatisfy { merged.value.value(of: $0) == x.value.value(of: $0) }
    let fromY = repairFields.allSatisfy { merged.value.value(of: $0) == y.value.value(of: $0) }
    if !fromX && !fromY { found.append("a repair mixes the two copies") }
    let newest = repairFields.flatMap { [x.stamps[$0], y.stamps[$0]] }.compactMap { $0 }.max()
    for field in repairFields where merged.stamps[field] != newest {
      found.append("\(field) was not stamped with the newest stamp among the repaired fields")
    }
    if !merged.value.needsReview { found.append("a repair did not flag the stretch") }
    if let newest, let flag = merged.stamps[.needsReview], flag < newest {
      found.append("the flag is older than a write it repaired")
    }
  } else {
    // Otherwise the linked fields, values and stamps, all come from one side, and `end` and the
    // flag go to their newer writes like the rest.
    let setFromX = linked.allSatisfy { sameField($0, merged, x) }
    let setFromY = linked.allSatisfy { sameField($0, merged, y) }
    if !setFromX && !setFromY { found.append("the linked fields mix the two copies") }
    for field in [Stretch.Field.end, .needsReview]
    where !sameField(field, merged, newerWrite(field, x, y)) {
      found.append("\(field) did not go to its newer write")
    }
  }

  // No stamp gets older through a merge. A linked field keeps the stamp of the side that wins the
  // set, which can be older than the other side's stamp on that one field, so for the set it is
  // the newest stamp that never gets older.
  for field in Stretch.Field.allCases where !linked.contains(field) {
    for copy in [x, y] where isAbove(copy.stamps[field], merged.stamps[field]) {
      found.append("the stamp of \(field) got older")
    }
  }
  let newestSet = linked.compactMap { merged.stamps[$0] }.max()
  for copy in [x, y] where isAbove(linked.compactMap { copy.stamps[$0] }.max(), newestSet) {
    found.append("the newest stamp among the linked fields got older")
  }

  // Everything in `lost` was written by one side and is not what the merge kept, in field order.
  for entry in forward.lost {
    let held = [x, y].contains {
      $0.value.value(of: entry.field) == entry.value && $0.stamps[entry.field] == entry.stamp
    }
    if !held { found.append("lost holds a \(entry.field) value that neither copy had") }
    if entry.value == merged.value.value(of: entry.field) {
      found.append("lost holds the \(entry.field) value that the merge kept")
    }
  }
  let order = forward.lost.map { Stretch.Field.allCases.firstIndex(of: $0.field) ?? -1 }
  if order != order.sorted() { found.append("lost is out of field order") }
  return found
}

/// Everything wrong with merging three copies in the two usual orders, and whether either order met
/// a crossing on the way. None of the copies may be flagged.
private func tripleProblems(
  _ x: Versioned<Stretch>, _ y: Versioned<Stretch>, _ z: Versioned<Stretch>
) -> (found: [String], crossed: Bool) {
  var found: [String] = []
  func meet(_ p: Versioned<Stretch>, _ q: Versioned<Stretch>) -> Versioned<Stretch> {
    FieldMerge.merge(p, q).merged
  }
  // x–y, y–z, then z–x
  let xy = meet(x, y)
  let xyz = meet(xy, z)
  if meet(xyz, xy) != xyz { found.append("x–y, y–z, z–x did not leave all three equal") }
  // x–z, z–y, then y–x
  let xz = meet(x, z)
  let xzy = meet(xz, y)
  if meet(xzy, xz) != xzy { found.append("x–z, z–y, y–x did not leave all three equal") }

  for result in [xyz, xzy] where !isConsistent(result) {
    found.append("a merged end is not after the start")
  }
  // A crossing can make the orders differ in the linked fields, the end and the flag. Every other
  // field merges on its own, so the order never matters to it.
  for field in Stretch.Field.allCases
  where !linked.contains(field) && field != .end && field != .needsReview {
    if !sameField(field, xyz, xzy) { found.append("the two orders differ in \(field)") }
  }
  // With no crossing met on the way, nothing was repaired and the order can't matter.
  let crossed = [xy, xyz, xz, xzy].contains { $0.value.needsReview }
  if !crossed && xyz != xzy { found.append("the two orders differ, though no crossing was met") }
  return (found, crossed)
}

private func unflagged(_ copy: Versioned<Stretch>) -> Versioned<Stretch> {
  var copy = copy
  copy.value.needsReview = false
  return copy
}

// MARK: Making copies

private enum Domain {
  static let starts = ["08:00", "08:10", "08:20", "08:30"].map(clock)
  static let ends = ["08:15", "08:25", "08:35", "08:45"].map(clock)
  static let jobs = [jobA, jobB]
  static let projects: [UUID?] = [nil, projectX]
  static let subTasks: [UUID?] = [nil, testID(0x51), testID(0x52)]
  static let rates: [Decimal?] = [nil, 40, 55]
  static let zones = [la, ny]
  static let sources: [Stretch.Source] = [.timer, .manual, .nudge]
  static let sessions: [UUID?] = [nil, testID(0x5E)]
  static let deletions: [Date?] = [nil, clock("10:00")]
  static let creation = FieldStamp(at: clock("09:00"), device: deviceA)
  static let stamps = ["10:00", "10:05", "10:10"].flatMap { time in
    [deviceA, deviceB, deviceC].map { FieldStamp(at: clock(time), device: $0) }
  }
}

private let deviceC = DeviceID(rawValue: "device-C")

private func clock(_ time: String) -> Date { iso("2026-12-17T\(time):00Z") }

/// A small seeded generator (SplitMix64), so every run is the same on every machine.
private struct SplitMix64: RandomNumberGenerator {
  var state: UInt64

  init(seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

private func pick<T>(_ items: [T], _ rng: inout SplitMix64) -> T {
  items[Int.random(in: 0..<items.count, using: &rng)]
}

private func oneIn(_ n: Int, _ rng: inout SplitMix64) -> Bool {
  Int.random(in: 0..<n, using: &rng) == 0
}

/// A copy in which every field has its own random value and stamp, and the end is after the start.
/// It is a short stretch, so that one copy's start often falls after another's end. The stamps come
/// from a short palette, so copies often share one, on one field or on several.
private func randomCopy(_ rng: inout SplitMix64, flagged: Bool? = nil) -> Versioned<Stretch> {
  let begin = pick(Domain.starts, &rng)
  let finish = begin.addingTimeInterval(Double(pick([5, 15, 25], &rng)) * 60)
  var stretch = Stretch(
    id: testID(1), sessionID: pick(Domain.sessions, &rng),
    target: WorkTarget(
      jobID: pick(Domain.jobs, &rng), projectID: pick(Domain.projects, &rng),
      subTaskID: pick(Domain.subTasks, &rng)),
    kind: pick(Stretch.Kind.allCases, &rng), start: begin, end: finish,
    timeZoneID: pick(Domain.zones, &rng), paid: Bool.random(using: &rng),
    hourlyRate: pick(Domain.rates, &rng), source: pick(Domain.sources, &rng),
    edited: Bool.random(using: &rng), needsReview: flagged ?? Bool.random(using: &rng),
    meta: .new(at: clock("09:00"), by: deviceA), rateSetByHand: Bool.random(using: &rng))
  stretch.meta.deletedAt = pick(Domain.deletions, &rng)
  let palette = [Domain.creation, pick(Domain.stamps, &rng), pick(Domain.stamps, &rng)]
  var stamps: [Stretch.Field: FieldStamp] = [:]
  for field in Stretch.Field.allCases where !oneIn(10, &rng) {  // one in ten was never written
    stamps[field] = pick(palette, &rng)
  }
  // The bookkeeping follows the newest write, as the Store keeps it.
  if let newest = stamps.values.max() { stretch.meta.touch(at: newest.at, by: newest.device) }
  return Versioned(value: stretch, stamps: stamps)
}

/// Three devices' copies of one stretch, after a random run of edits and syncs.
private func deviceCopies(_ rng: inout SplitMix64) -> [Versioned<Stretch>] {
  let original = stretch(
    testID(1), A, .work, from: "2026-12-17T08:00:00Z", to: "2026-12-17T09:00:00Z", rate: 40,
    paid: true)
  var devices = [
    SimulatedDevice(id: deviceA), SimulatedDevice(id: deviceB), SimulatedDevice(id: deviceC),
  ]
  func meet(_ i: Int, _ j: Int) {
    var left = devices[i]
    var right = devices[j]
    SimulatedDevice.sync(&left, &right)
    devices[i] = left
    devices[j] = right
  }
  devices[0].create(original, at: clock("09:00"))
  meet(0, 1)
  meet(1, 2)

  var minute = 0
  var last = -1
  for _ in 0..<Int.random(in: 3...9, using: &rng) {
    if oneIn(3, &rng) {
      let i = Int.random(in: 0..<3, using: &rng)
      meet(i, (i + Int.random(in: 1..<3, using: &rng)) % 3)
      continue
    }
    // Devices don't edit twice at one instant, but two devices may edit at the same one.
    let who = Int.random(in: 0..<3, using: &rng)
    if who == last || !oneIn(4, &rng) { minute += 1 }
    last = who
    let when = clock("10:00").addingTimeInterval(Double(minute) * 60)
    devices[who].edit(original.id, at: when) { mutate(&$0, &rng) }
  }
  return devices.compactMap { $0.records[original.id] }
}

/// Changes one to three fields at random, unless that would put the end before the start.
private func mutate(_ stretch: inout Stretch, _ rng: inout SplitMix64) {
  let before = stretch
  for _ in 0..<Int.random(in: 1...3, using: &rng) {
    let field = oneIn(2, &rng) ? pick([.start, .end], &rng) : pick(Stretch.Field.allCases, &rng)
    switch field {
    case .start: stretch.start = pick(Domain.starts, &rng)
    case .end: stretch.end = pick(Domain.ends, &rng)
    case .jobID: stretch.target.jobID = pick(Domain.jobs, &rng)
    case .projectID: stretch.target.projectID = pick(Domain.projects, &rng)
    case .subTaskID: stretch.target.subTaskID = pick(Domain.subTasks, &rng)
    case .kind: stretch.kind = pick(Stretch.Kind.allCases, &rng)
    case .paid: stretch.paid = Bool.random(using: &rng)
    case .hourlyRate: stretch.hourlyRate = pick(Domain.rates, &rng)
    case .rateSetByHand: stretch.rateSetByHand = Bool.random(using: &rng)
    case .timeZoneID: stretch.timeZoneID = pick(Domain.zones, &rng)
    case .source: stretch.source = pick(Domain.sources, &rng)
    case .sessionID: stretch.sessionID = pick(Domain.sessions, &rng)
    case .edited: stretch.edited = Bool.random(using: &rng)
    case .needsReview: stretch.needsReview = Bool.random(using: &rng)
    case .deletedAt: stretch.meta.deletedAt = pick(Domain.deletions, &rng)
    }
  }
  if stretch.end <= stretch.start { stretch = before }
}

// MARK: Reporting

private func describe(_ copy: Versioned<Stretch>) -> String {
  Stretch.Field.allCases.map { field in
    let stamp = copy.stamps[field].map { "\($0.at.formatted(.iso8601))/\($0.device.rawValue)" }
    return "\(field)=\(copy.value.value(of: field) ?? "nil")@\(stamp ?? "-")"
  }.joined(separator: " ")
}

private func report(_ name: String, _ found: [String], _ copies: Versioned<Stretch>...) -> String {
  report(name, found, copies)
}

private func report(_ name: String, _ found: [String], _ copies: [Versioned<Stretch>]) -> String {
  let inputs = copies.map { "  " + describe($0) }.joined(separator: "\n")
  return "\(name): \(found.joined(separator: "; "))\n\(inputs)"
}
