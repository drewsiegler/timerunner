// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

@Suite struct ReportBuilderTests {
  let dec14 = LocalDate(year: 2026, month: 12, day: 14)
  let dec15 = LocalDate(year: 2026, month: 12, day: 15)
  let dec16 = LocalDate(year: 2026, month: 12, day: 16)
  let dec17 = LocalDate(year: 2026, month: 12, day: 17)
  let dec18 = LocalDate(year: 2026, month: 12, day: 18)
  let projectY = testID(0xF2)
  let subTask1 = testID(0x51)
  let subTask2 = testID(0x52)
  let subTask3 = testID(0x53)

  // MARK: Helpers

  func date(_ year: Int, _ month: Int, _ day: Int) -> LocalDate {
    LocalDate(year: year, month: month, day: day)
  }

  func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

  /// The instant, as ISO text, of a Los Angeles clock time ("HH:mm") on a day in December 2026.
  /// "24:00" is the next midnight. December has no daylight saving, so Los Angeles is UTC-8.
  func pst(_ day: Int, _ time: String) -> String {
    let parts = time.split(separator: ":").compactMap { Int($0) }
    let hours = (parts.first ?? 0) + 8
    let minutes = parts.count > 1 ? parts[1] : 0
    return "2026-12-\(two(day + hours / 24))T\(two(hours % 24)):\(two(minutes)):00Z"
  }

  /// A Los Angeles stretch on a day in December 2026. Paid work at $40 an hour unless told otherwise.
  func piece(
    _ n: Int, _ target: WorkTarget, _ kind: Stretch.Kind = .work, day: Int = 16, from: String,
    to: String, rate: Decimal? = 40, paid: Bool = true, deleted: Bool = false
  ) -> Stretch {
    var s = stretch(
      testID(0x100 + n), target, kind, from: pst(day, from), to: pst(day, to), rate: rate,
      paid: paid)
    if deleted { s.meta.deletedAt = iso("2026-12-17T12:00:00Z") }
    return s
  }

  func build(
    _ range: ReportRange, _ stretches: [Stretch], sessions: [Session] = [],
    names: NameBook = NameBook()
  ) -> Report {
    ReportBuilder.build(range: range, stretches: stretches, sessions: sessions, names: names)
  }

  func node(_ id: ReportKey, in nodes: [ReportNode]) throws -> ReportNode {
    try #require(nodes.first(where: { $0.id == id }))
  }

  /// One line per node, children indented under their parent: its name ("-" when it has none)
  /// and its minutes of work.
  func outline(_ nodes: [ReportNode], depth: Int = 0) -> [String] {
    nodes.flatMap { node in
      let line = (node.name ?? "-") + " " + String(node.totals.workMillis / 60_000)
      let indented = String(repeating: "  ", count: depth) + line
      return [indented] + outline(node.children, depth: depth + 1)
    }
  }

  /// The nodes' totals added left to right, starting from zero.
  func sum(_ nodes: [ReportNode]) -> Totals {
    nodes.reduce(Totals.zero) { total, node in
      Totals(
        workMillis: total.workMillis + node.totals.workMillis,
        paidBreakMillis: total.paidBreakMillis + node.totals.paidBreakMillis,
        unpaidBreakMillis: total.unpaidBreakMillis + node.totals.unpaidBreakMillis,
        earnings: total.earnings + node.totals.earnings)
    }
  }

  func permutations<T>(_ items: [T]) -> [[T]] {
    if items.count <= 1 { return [items] }
    return items.indices.flatMap { i in
      var rest = items
      let picked = rest.remove(at: i)
      return permutations(rest).map { [picked] + $0 }
    }
  }

  // MARK: Totals and kinds

  @Test func specSampleTotals() throws {
    // Job A: four work stretches of 60, 25, 100 and 60 minutes (245) at $40, an unpaid break of
    // 20 minutes and an overrun of 15. Job B: 125 minutes of work at $24.
    let stretches = [
      piece(1, A, from: "08:00", to: "09:00"),
      piece(2, A, from: "09:00", to: "09:25"),
      piece(3, A, .breakTime, from: "09:25", to: "09:45", paid: false),
      piece(4, A, .breakOverrun, from: "09:45", to: "10:00", paid: false),
      piece(5, A, from: "10:00", to: "11:40"),
      piece(6, A, from: "13:00", to: "14:00"),
      piece(7, B, from: "14:00", to: "15:00", rate: 24),
      piece(8, B, from: "15:00", to: "16:05", rate: 24),
    ]
    let report = build(
      .day(dec16), stretches, names: NameBook(jobs: [jobA: "Job A", jobB: "Job B"]))
    #expect(report.range == .day(dec16))
    #expect(report.jobs.map(\.id) == [.job(jobA), .job(jobB)])
    #expect(report.jobs.map(\.name) == ["Job A", "Job B"])

    #expect(report.totals.workMillis == 22_200_000)  // 6 h 10 min
    #expect(report.totals.paidBreakMillis == 0)
    #expect(report.totals.unpaidBreakMillis == 2_100_000)  // the 20-minute break and the overrun
    #expect(Money.csvString(report.totals.earnings) == "213.33")

    let nodeA = try node(.job(jobA), in: report.jobs)
    #expect(nodeA.totals.workMillis == 14_700_000)
    #expect(nodeA.totals.paidBreakMillis == 0)
    #expect(nodeA.totals.unpaidBreakMillis == 2_100_000)
    #expect(Money.csvString(nodeA.totals.earnings) == "163.33")

    let nodeB = try node(.job(jobB), in: report.jobs)
    #expect(nodeB.totals.workMillis == 7_500_000)
    #expect(nodeB.totals.unpaidBreakMillis == 0)
    #expect(Money.csvString(nodeB.totals.earnings) == "50.00")

    // Earnings stay exact. Adding up each stretch's rounded cents would make job A $163.34.
    #expect(nodeA.totals.earnings != Money.rounded(nodeA.totals.earnings))
  }

  /// A 60-minute stretch of one kind, and what the report must make of it.
  struct KindCase: Sendable, CustomTestStringConvertible {
    var label: String
    var kind: Stretch.Kind
    var paid: Bool
    var rate: Decimal?
    var work: Millis = 0
    var paidBreak: Millis = 0
    var unpaidBreak: Millis = 0
    var earnings: Decimal = 0
    var testDescription: String { label }
  }

  @Test(arguments: [
    KindCase(label: "paid work", kind: .work, paid: true, rate: 60, work: 3_600_000, earnings: 60),
    KindCase(
      label: "unpaid work still counts as work", kind: .work, paid: false, rate: nil,
      work: 3_600_000),
    KindCase(
      label: "work paid but with no rate", kind: .work, paid: true, rate: nil, work: 3_600_000),
    KindCase(
      label: "paid break", kind: .breakTime, paid: true, rate: 60, paidBreak: 3_600_000,
      earnings: 60),
    KindCase(
      label: "unpaid break", kind: .breakTime, paid: false, rate: 60, unpaidBreak: 3_600_000),
    KindCase(
      label: "overrun", kind: .breakOverrun, paid: false, rate: 60, unpaidBreak: 3_600_000),
    // The report never recomputes pay: whatever the stretch's own amount is goes into earnings.
    // Spec 5.3: an overrun is never paid, so the amount is 0 even when the stretch says paid.
    KindCase(
      label: "an overrun marked paid is still an unpaid break, and earns nothing",
      kind: .breakOverrun, paid: true, rate: 60, unpaidBreak: 3_600_000, earnings: 0),
  ])
  func kindsAreCountedWithoutPayRulesOfTheirOwn(_ c: KindCase) throws {
    let report = build(
      .day(dec16), [piece(1, A, c.kind, from: "08:00", to: "09:00", rate: c.rate, paid: c.paid)])
    let expected = Totals(
      workMillis: c.work, paidBreakMillis: c.paidBreak, unpaidBreakMillis: c.unpaidBreak,
      earnings: c.earnings)
    #expect(report.totals == expected)
    // The same stretch is counted once at every level.
    let jobNode = try #require(report.jobs.first)
    #expect(jobNode.totals == expected)
    #expect(jobNode.children.first?.totals == expected)
    #expect(jobNode.children.first?.children.first?.totals == expected)
  }

  @Test func paidBreaksEarn() {
    // 30 minutes of work and a paid break of 15 at $40 an hour: $20 and $10.
    let paidBreak = piece(2, A, .breakTime, from: "08:30", to: "08:45")
    let work = piece(1, A, from: "08:00", to: "08:30")
    let report = build(.day(dec16), [work, paidBreak])
    #expect(report.totals.workMillis == 1_800_000)
    #expect(report.totals.paidBreakMillis == 900_000)
    #expect(report.totals.unpaidBreakMillis == 0)
    #expect(Money.csvString(report.totals.earnings) == "30.00")

    // An unpaid break of the same length counts as a break and earns nothing.
    let unpaidBreak = piece(3, A, .breakTime, from: "08:45", to: "09:00", paid: false)
    let both = build(.day(dec16), [work, paidBreak, unpaidBreak])
    #expect(both.totals.paidBreakMillis == 900_000)
    #expect(both.totals.unpaidBreakMillis == 900_000)
    #expect(Money.csvString(both.totals.earnings) == "30.00")
  }

  @Test func earningsAreNeverRoundedBetweenLevels() throws {
    // Three sub-tasks of 5 minutes each at $40: $3.33 and a third of a cent apiece. Added
    // unrounded they make $10.00. Rounding each sub-task first would give $9.99.
    let stretches = [subTask1, subTask2, subTask3].enumerated().map { i, id in
      piece(
        i + 1, WorkTarget(jobID: jobA, projectID: projectX, subTaskID: id),
        from: "08:\(two(i * 5))", to: "08:\(two(i * 5 + 5))")
    }
    let report = build(.day(dec16), stretches)
    let jobNode = try #require(report.jobs.first)
    let projectNode = try #require(jobNode.children.first)
    let shown = projectNode.children.map { Money.csvString($0.totals.earnings) }
    #expect(shown == ["3.33", "3.33", "3.33"])
    #expect(Money.csvString(projectNode.totals.earnings) == "10.00")
    #expect(Money.csvString(jobNode.totals.earnings) == "10.00")
    #expect(Money.csvString(report.totals.earnings) == "10.00")
  }

  @Test func aTotalJustUnderAHalfCentRoundsUp() throws {
    // 480,239 + 480,240 + 480,241 ms at $25 an hour is exactly $10.005. The first and last amounts
    // repeat for ever and a Decimal keeps 38 digits, so Core's sum is a hair under that:
    // 10.00499...9. Losing that last digit must not lose the cent: half away from zero is $10.01.
    let times = [
      ("2026-12-16T17:00:00.000Z", "2026-12-16T17:08:00.239Z"),
      ("2026-12-16T17:10:00.000Z", "2026-12-16T17:18:00.240Z"),
      ("2026-12-16T17:20:00.000Z", "2026-12-16T17:28:00.241Z"),
    ]
    let stretches = times.enumerated().map { i, t in
      stretch(testID(0x300 + i), A, .work, from: t.0, to: t.1, rate: 25, paid: true)
    }
    #expect(stretches.map(\.millis) == [480_239, 480_240, 480_241])
    let report = build(.day(dec16), stretches)
    let exact = try #require(Decimal(string: "10.005"))
    #expect(report.totals.earnings < exact)  // the premise: the sum really is a hair under
    #expect(Money.rounded(report.totals.earnings) == Decimal(string: "10.01"))
    #expect(Money.csvString(report.totals.earnings) == "10.01")

    // Each CSV row is rounded on its own.
    let rows = stretches.map {
      CSVRow(
        stretch: $0, jobName: "Job A", projectName: nil, subTaskName: nil, todoistTaskID: nil)
    }
    let amount = try #require(CSVWriter.header.split(separator: ",").firstIndex(of: "amount"))
    let lines = CSVWriter.render(rows).split(separator: "\r\n").dropFirst()
    let cells = lines.map { $0.split(separator: ",", omittingEmptySubsequences: false)[amount] }
    #expect(cells == ["3.33", "3.34", "3.34"])
  }

  @Test(arguments: [200, 500])
  func aLongReportOnAHalfCentRoundsUp(stretchCount: Int) {
    // A long run of repeating amounts, built so that the exact total is on a half cent. At $100 an
    // hour one millisecond is 1/36,000 dollar, so a total of T ms is on a half cent exactly when T
    // is 180 times an odd number (T mod 360 = 180). A length that is not a multiple of 9 ms gives
    // an amount that repeats for ever, and a Decimal keeps only 38 digits, so each addition drops
    // what does not fit and the sum ends a hair under the tie. After this many additions that
    // shortfall is more than the 5e-31 that a rounding to 30 places can tell from the tie, and a
    // first rounding that narrow puts the cent one low. The lengths come from a formula, not from
    // chance, so every run builds the same report, and the last stretch is padded by 0 to 359 ms
    // to put the total on the tie. They run back to back from Monday midnight, so none overlap.
    let fiveMinutes: Millis = 300_000
    let others = (0..<stretchCount - 1).map { fiveMinutes + Millis($0) * 7_919 % 60_013 }
    let beforePadding = others.reduce(0, +) + fiveMinutes
    let padding = ((180 - beforePadding) % 360 + 360) % 360
    let lengths = others + [fiveMinutes + padding]
    let totalMillis = lengths.reduce(0, +)
    #expect(totalMillis % 360 == 180)  // the premise: the exact total is on a half cent

    var cursor = iso("2026-12-14T08:00:00Z").millis  // Monday 00:00 in Los Angeles (UTC-8)
    var stretches: [Stretch] = []
    for (i, length) in lengths.enumerated() {
      let start = Date(millis: cursor)
      cursor += length
      stretches.append(
        Stretch(
          id: testID(0x400 + i), sessionID: nil, target: A, kind: .work, start: start,
          end: Date(millis: cursor), timeZoneID: la, paid: true, hourlyRate: 100, source: .timer,
          edited: false, needsReview: false, meta: meta(start), rateSetByHand: false))
    }
    let report = build(.week(containing: dec14, firstWeekday: 2), stretches)
    #expect(report.totals.workMillis == totalMillis)  // every stretch is in the week

    let cents = (totalMillis / 180 + 1) / 2  // the cents a tie rounds up to
    let tie = Decimal(2 * cents - 1) / 200  // the exact total, in dollars
    let whatThirtyPlacesHide = Decimal(sign: .plus, exponent: -31, significand: 5)
    // The premise: the sum is under the tie by more than a rounding to 30 places can hide.
    #expect(tie - report.totals.earnings > whatThirtyPlacesHide)

    #expect(Money.rounded(report.totals.earnings) == Decimal(cents) / 100)
    let remainder = cents % 100
    let text = "\(cents / 100)." + (remainder < 10 ? "0" : "") + "\(remainder)"
    #expect(Money.csvString(report.totals.earnings) == text)
  }

  // MARK: Which records count

  @Test func rangeUsesLocalDate() {
    // Dec 15, 23:30 PST is already Dec 16 in UTC.
    let lateEvening = piece(1, A, day: 15, from: "23:30", to: "24:00")
    // Dec 16, 17:00 PST is already Dec 17 in UTC.
    let afternoon = piece(2, A, day: 16, from: "17:00", to: "17:30")
    // Each stretch brings its own zone: Dec 16, 01:30 in Tokyo is still Dec 15 in UTC.
    let tokyo = stretch(
      testID(0x103), B, .work, from: "2026-12-15T16:30:00Z", to: "2026-12-15T17:00:00Z", rate: 24,
      paid: true, zone: "Asia/Tokyo")
    let all = [lateEvening, afternoon, tokyo]
    #expect(lateEvening.localDate == dec15)
    #expect(afternoon.localDate == dec16)
    #expect(tokyo.localDate == dec16)

    let sixteenth = build(.day(dec16), all)
    #expect(sixteenth.totals.workMillis == 3_600_000)  // the afternoon and Tokyo, not the evening
    #expect(sixteenth.jobs.map(\.id) == [.job(jobA), .job(jobB)])
    let fifteenth = build(.day(dec15), all)
    #expect(fifteenth.totals.workMillis == 1_800_000)  // the evening only
    #expect(fifteenth.jobs.map(\.id) == [.job(jobA)])
    #expect(build(.day(dec17), all).totals == .zero)
  }

  @Test func tombstonesExcluded() {
    let live = piece(1, AX, from: "08:00", to: "08:30")
    let gone = piece(2, AX, from: "08:30", to: "09:30", deleted: true)
    // Job B has only a deleted stretch, so it leaves no node and no zero row.
    let goneAlone = piece(3, B, from: "09:30", to: "10:00", deleted: true)
    let sessions = [
      session(testID(0x201), start: pst(16, "08:00"), pomodoros: 1),
      session(testID(0x202), start: pst(16, "09:00"), pomodoros: 5, deleted: true),
    ]
    let report = build(.day(dec16), [live, gone, goneAlone], sessions: sessions)
    #expect(report.totals.workMillis == 1_800_000)
    #expect(Money.csvString(report.totals.earnings) == "20.00")
    #expect(report.jobs.map(\.id) == [.job(jobA)])
    #expect(report.jobs.first?.children.map(\.id) == [.project(projectX)])
    #expect(report.pomodoros == 1)

    // Nothing but tombstones is the same as nothing at all.
    let onlyDeleted = build(
      .day(dec16), [gone, goneAlone],
      sessions: [session(testID(0x203), start: pst(16, "09:00"), pomodoros: 5, deleted: true)])
    #expect(onlyDeleted == build(.day(dec16), []))
  }

  @Test func endsAtMidnightCountsOnItsStartDay() {
    let lastOfTheDay = piece(1, A, from: "23:30", to: "24:00")  // 23:30 to 00:00
    let firstOfTheNext = piece(2, A, day: 17, from: "00:00", to: "00:30")
    let stretches = [lastOfTheDay, firstOfTheNext]
    let half = Totals(workMillis: 1_800_000, paidBreakMillis: 0, unpaidBreakMillis: 0, earnings: 20)
    #expect(build(.day(dec16), stretches).totals == half)
    #expect(build(.day(dec17), stretches).totals == half)
    #expect(build(ReportRange(first: dec16, last: dec17), stretches).totals.workMillis == 3_600_000)
    #expect(build(.day(dec16), [lastOfTheDay]).totals == half)
    #expect(build(.day(dec17), [lastOfTheDay]).totals == .zero)
  }

  @Test func emptyRangeIsZero() {
    let empty = build(.day(dec16), [])
    #expect(empty == Report(range: .day(dec16), totals: .zero, jobs: [], pomodoros: 0))
    #expect(
      Totals.zero
        == Totals(workMillis: 0, paidBreakMillis: 0, unpaidBreakMillis: 0, earnings: 0))

    // Records that all fall outside the range leave it just as empty.
    let elsewhere = build(
      .day(dec16),
      [
        piece(1, A, day: 15, from: "08:00", to: "09:00"),
        piece(2, B, day: 17, from: "08:00", to: "09:00"),
      ],
      sessions: [
        session(testID(0x201), start: pst(15, "09:00"), pomodoros: 3),
        session(testID(0x202), start: pst(17, "09:00"), pomodoros: 2),
      ])
    #expect(elsewhere == empty)
  }

  // MARK: Pomodoros

  @Test func pomodorosFromSessions() {
    // 4 + 2 on Dec 16 and 2 on Dec 17. Stretches have nothing to do with it.
    let sessions = [
      session(testID(0x201), start: pst(16, "08:00"), pomodoros: 4),
      session(testID(0x202), start: pst(16, "13:00"), pomodoros: 2),
      session(testID(0x203), start: pst(17, "09:00"), pomodoros: 2),
    ]
    let sixteenth = build(.day(dec16), [], sessions: sessions)
    #expect(sixteenth.pomodoros == 6)
    #expect(sixteenth.totals == .zero)
    #expect(build(.day(dec17), [], sessions: sessions).pomodoros == 2)
    #expect(build(ReportRange(first: dec16, last: dec17), [], sessions: sessions).pomodoros == 8)
    #expect(build(.day(dec15), [], sessions: sessions).pomodoros == 0)
  }

  @Test func pomodorosUseTheSessionsOwnZone() {
    // Started Dec 15, 23:30 in Los Angeles, which is Dec 16 in UTC.
    let evening = session(testID(0x201), start: "2026-12-16T07:30:00Z", pomodoros: 3)
    // Started Dec 16, 05:00 in Tokyo, which is Dec 15 in UTC and Dec 15 in Los Angeles.
    let morning = session(
      testID(0x202), start: "2026-12-15T20:00:00Z", pomodoros: 5, zone: "Asia/Tokyo")
    #expect(build(.day(dec16), [], sessions: [evening, morning]).pomodoros == 5)
    #expect(build(.day(dec15), [], sessions: [evening, morning]).pomodoros == 3)
  }

  // MARK: Grouping, names and order

  @Test func groupsByProjectThenSubTask() throws {
    let budget = WorkTarget(jobID: jobA, projectID: projectX, subTaskID: subTask1)
    let appendix = WorkTarget(jobID: jobA, projectID: projectX, subTaskID: subTask2)
    let admin = WorkTarget(jobID: jobA, projectID: projectY)
    let email = WorkTarget(jobID: jobA, subTaskID: subTask3)  // a sub-task of the job itself
    // Job B is not in the name book. The stretches come in no particular order.
    let stretches = [
      piece(1, budget, from: "08:00", to: "08:25"),
      piece(2, A, from: "08:25", to: "08:40"),
      piece(3, appendix, from: "08:40", to: "09:05"),
      piece(4, admin, from: "09:05", to: "10:05"),
      piece(5, email, from: "10:05", to: "10:35"),
      piece(6, AX, from: "10:35", to: "10:45"),
      piece(7, B, from: "10:45", to: "11:05"),
    ]
    let names = NameBook(
      jobs: [jobA: "Job A"], projects: [projectX: "Grant writing", projectY: "Admin"],
      subTasks: [subTask1: "Budget narrative", subTask2: "Appendix", subTask3: "Email"])
    let report = build(.day(dec16), stretches, names: names)
    #expect(
      outline(report.jobs) == [
        "Job A 165",
        "  Admin 60",
        "    - 60",
        "  Grant writing 60",
        "    Appendix 25",
        "    Budget narrative 25",
        "    - 10",
        "  - 45",
        "    Email 30",
        "    - 15",
        "- 20",
        "  - 20",
        "    - 20",
      ])

    #expect(report.jobs.map(\.id) == [.job(jobA), .job(jobB)])
    let projects = try #require(report.jobs.first).children
    #expect(projects.map(\.id) == [.project(projectY), .project(projectX), .project(nil)])
    #expect(
      projects[1].children.map(\.id) == [.subTask(subTask2), .subTask(subTask1), .subTask(nil)])
    #expect(projects[2].children.map(\.id) == [.subTask(subTask3), .subTask(nil)])
  }

  @Test func aMissingNameGivesNilAndKeepsItsOwnNode() throws {
    // The book knows job A and project X, and nothing else.
    let names = NameBook(jobs: [jobA: "Job A"], projects: [projectX: "Grant writing"])
    let report = build(
      .day(dec16),
      [
        piece(
          1, WorkTarget(jobID: jobA, projectID: projectX, subTaskID: subTask1), from: "08:00",
          to: "08:10"),
        piece(2, AX, from: "08:10", to: "08:20"),
        piece(3, WorkTarget(jobID: jobA, projectID: projectY), from: "08:20", to: "08:30"),
        piece(4, A, from: "08:30", to: "08:40"),
        piece(5, B, from: "08:40", to: "08:50"),
      ], names: names)

    #expect(report.jobs.map(\.id) == [.job(jobA), .job(jobB)])
    #expect(report.jobs.map(\.name) == ["Job A", nil])
    let projects = try #require(report.jobs.first).children
    // "No project" and a project the book has never heard of are two nodes, both without a name.
    // The nil ID counts as empty text, so it sorts ahead of the other.
    #expect(projects.map(\.id) == [.project(projectX), .project(nil), .project(projectY)])
    #expect(projects.map(\.name) == ["Grant writing", nil, nil])
    #expect(projects.map { $0.totals.workMillis } == [1_200_000, 600_000, 600_000])
    let subTasks = projects[0].children
    #expect(subTasks.map(\.id) == [.subTask(nil), .subTask(subTask1)])
    #expect(subTasks.map(\.name) == [nil, nil])
  }

  @Test func namesSortCaseInsensitivelyAndNumerically() {
    let ids = (1...4).map { testID(0x60 + $0) }
    let names = ["beta", "Alpha", "Job 10", "Job 2"]
    let book = NameBook(jobs: Dictionary(uniqueKeysWithValues: zip(ids, names)))
    let stretches = ids.enumerated().map { i, id in
      piece(i + 1, WorkTarget(jobID: id), from: "\(two(8 + i)):00", to: "\(two(8 + i)):30")
    }
    for order in permutations(stretches) {
      let report = build(.day(dec16), order, names: book)
      #expect(report.jobs.map(\.name) == ["Alpha", "beta", "Job 2", "Job 10"])
    }
  }

  @Test func equalNamesSortByID() {
    // "alpha" and "Alpha" are one name once case is ignored. The smaller ID goes with the
    // lowercase one, so a case-sensitive sort would put them the other way round.
    let small = testID(0x31)
    let large = testID(0x32)
    let book = NameBook(jobs: [small: "alpha", large: "Alpha"])
    let first = piece(1, WorkTarget(jobID: small), from: "08:00", to: "09:00")
    let second = piece(2, WorkTarget(jobID: large), from: "09:00", to: "10:00")
    for order in [[first, second], [second, first]] {
      #expect(build(.day(dec16), order, names: book).jobs.map(\.id) == [.job(small), .job(large)])
    }

    // Jobs with no name at all fall back to their IDs too.
    let nameless = [testID(0x41), testID(0x42)].enumerated().map { i, id in
      piece(i + 3, WorkTarget(jobID: id), from: "10:00", to: "11:00")
    }
    for order in [nameless, nameless.reversed()] {
      #expect(
        build(.day(dec16), order).jobs.map(\.id) == [.job(testID(0x41)), .job(testID(0x42))])
    }
  }

  @Test func parentTotalsAreTheSumOfTheirChildren() throws {
    let both = WorkTarget(jobID: jobA, projectID: projectX, subTaskID: subTask1)
    let stretches = [
      piece(1, A, from: "08:00", to: "08:05"),  // no project
      piece(2, AX, from: "08:05", to: "08:10"),  // a project, no sub-task
      piece(3, both, from: "09:00", to: "10:00"),  // both
      piece(4, AX, .breakTime, from: "10:00", to: "10:05", paid: false),
      piece(5, A, .breakTime, from: "10:05", to: "10:15"),  // a paid break
      piece(6, B, from: "08:10", to: "08:20", rate: 24),
      piece(7, both, from: "11:00", to: "12:00", deleted: true),  // deleted
      piece(8, both, day: 17, from: "09:00", to: "10:00"),  // outside the range
    ]
    let names = NameBook(
      jobs: [jobA: "Job A", jobB: "Job B"], projects: [projectX: "Grant writing"],
      subTasks: [subTask1: "Budget narrative"])
    let report = build(.day(dec16), stretches, names: names)

    // The shape: three levels, always. Only a sub-task node has no children.
    func checkShape(_ nodes: [ReportNode]) {
      for node in nodes {
        switch node.id {
        case .job, .project: #expect(!node.children.isEmpty)
        case .subTask: #expect(node.children.isEmpty)
        }
      }
    }
    func checkSums(_ nodes: [ReportNode]) {
      for node in nodes where !node.children.isEmpty {
        #expect(node.totals == sum(node.children))
        checkSums(node.children)
      }
    }
    func allNodes(_ nodes: [ReportNode]) -> [ReportNode] {
      nodes + nodes.flatMap { allNodes($0.children) }
    }
    checkShape(allNodes(report.jobs))
    checkSums(report.jobs)
    #expect(report.totals == sum(report.jobs))

    // The sums are not trivially true: nothing dropped, nothing counted twice. In minutes, the
    // whole report has 80 of work (5 + 5 + 60 + 10), 10 of paid break and 5 of unpaid break.
    #expect(report.totals.workMillis == 4_800_000)
    #expect(report.totals.paidBreakMillis == 600_000)
    #expect(report.totals.unpaidBreakMillis == 300_000)
    #expect(Money.csvString(report.totals.earnings) == "57.33")
    let nodeA = try node(.job(jobA), in: report.jobs)
    #expect(nodeA.totals.workMillis == 4_200_000)
    #expect(Money.csvString(nodeA.totals.earnings) == "53.33")
    let projects = nodeA.children
    #expect(projects.map(\.id) == [.project(projectX), .project(nil)])
    #expect(projects[0].children.map(\.id) == [.subTask(subTask1), .subTask(nil)])
    #expect(projects[0].children.map { $0.totals.workMillis } == [3_600_000, 300_000])
    #expect(projects[0].children.map { $0.totals.unpaidBreakMillis } == [0, 300_000])
    #expect(projects[1].children.map { $0.totals.paidBreakMillis } == [600_000])
  }

  @Test func resultDoesNotDependOnInputOrder() {
    // Decimal addition is not associative: with these three amounts, the order of adding them
    // changes the last digits. A report is the same whichever way the stretches arrive.
    let both = WorkTarget(jobID: jobA, projectID: projectX, subTaskID: subTask1)
    let stretches = [
      piece(1, both, from: "08:00", to: "08:05"),
      piece(2, both, from: "08:05", to: "08:10"),
      piece(3, both, from: "09:00", to: "10:00"),
      piece(4, AX, from: "10:00", to: "10:05"),
      piece(5, B, from: "10:05", to: "10:15", rate: 24),
    ]
    let sessions = [
      session(testID(0x201), start: pst(16, "08:00"), pomodoros: 2),
      session(testID(0x202), start: pst(16, "09:00"), pomodoros: 3),
    ]
    let names = NameBook(
      jobs: [jobA: "Job A", jobB: "Job B"], projects: [projectX: "Grant writing"])
    let reference = build(.day(dec16), stretches, sessions: sessions, names: names)
    #expect(reference.totals.workMillis == 5_100_000)  // 5 + 5 + 60 + 5 + 10 minutes
    #expect(reference.jobs.count == 2)
    #expect(reference.pomodoros == 5)
    for order in permutations(stretches) {
      #expect(build(.day(dec16), order, sessions: sessions.reversed(), names: names) == reference)
    }
  }

  @Test func stretchesThatStartTogetherAddUpTheSameInAnyInputOrder() {
    // The addition order is by start, then by ID text. Two stretches with the same start are the
    // only way to test the second half, and real stretches never overlap, so these are made up.
    // Decimal addition is not associative, and these three amounts do not add up the same in both
    // orders, so a tie left to the input order shows in the totals.
    let s = piece(1, AX, from: "08:00", to: "09:00")
    let a = piece(2, AX, from: "10:00", to: "10:05")
    let b = piece(3, AX, from: "10:00", to: "10:10")
    let sab = build(.day(dec16), [s, a, b])
    let sba = build(.day(dec16), [s, b, a])
    #expect(sab == sba)
    #expect(sab.totals.workMillis == 4_500_000)  // 60 + 5 + 10 minutes
  }

  // MARK: Ranges

  @Test func ranges() {
    #expect(ReportRange.day(dec16) == ReportRange(first: dec16, last: dec16))
    #expect(ReportRange.day(dec16).contains(dec16))
    #expect(!ReportRange.day(dec16).contains(dec15) && !ReportRange.day(dec16).contains(dec17))

    // 2026-12-16 is a Wednesday.
    let sundayWeek = ReportRange.week(containing: dec16, firstWeekday: 1)
    #expect(sundayWeek == ReportRange(first: date(2026, 12, 13), last: date(2026, 12, 19)))
    let mondayWeek = ReportRange.week(containing: dec16, firstWeekday: 2)
    #expect(mondayWeek == ReportRange(first: date(2026, 12, 14), last: date(2026, 12, 20)))
    // Both ends are in the week, and the days either side are not.
    #expect(sundayWeek.contains(date(2026, 12, 13)) && sundayWeek.contains(date(2026, 12, 19)))
    #expect(!sundayWeek.contains(date(2026, 12, 12)) && !sundayWeek.contains(date(2026, 12, 20)))
    // A week can cross the end of a month or a year.
    #expect(
      ReportRange.week(containing: date(2026, 1, 1), firstWeekday: 2)
        == ReportRange(first: date(2025, 12, 29), last: date(2026, 1, 4)))
    #expect(
      ReportRange.week(containing: date(2026, 12, 31), firstWeekday: 1)
        == ReportRange(first: date(2026, 12, 27), last: date(2027, 1, 2)))
    #expect(
      ReportRange.week(containing: date(2026, 12, 1), firstWeekday: 1)
        == ReportRange(first: date(2026, 11, 29), last: date(2026, 12, 5)))
    // A first weekday outside 1...7 wraps round: 0 is a Saturday and 8 is a Sunday.
    #expect(
      ReportRange.week(containing: dec16, firstWeekday: 0)
        == ReportRange(first: date(2026, 12, 12), last: date(2026, 12, 18)))
    #expect(
      ReportRange.week(containing: dec16, firstWeekday: 8)
        == ReportRange(first: date(2026, 12, 13), last: date(2026, 12, 19)))

    #expect(
      ReportRange.month(containing: dec16)
        == ReportRange(first: date(2026, 12, 1), last: date(2026, 12, 31)))
    #expect(
      ReportRange.month(containing: date(2028, 2, 10))
        == ReportRange(first: date(2028, 2, 1), last: date(2028, 2, 29)))
    #expect(ReportRange.month(containing: dec16).contains(date(2026, 12, 1)))
    #expect(ReportRange.month(containing: dec16).contains(date(2026, 12, 31)))
    #expect(!ReportRange.month(containing: dec16).contains(date(2026, 11, 30)))
    #expect(!ReportRange.month(containing: dec16).contains(date(2027, 1, 1)))
  }

  @Test(arguments: [
    // year, month, a day in it, and the month's last day
    (2026, 12, 16, 31), (2026, 12, 31, 31), (2026, 1, 1, 31), (2026, 4, 30, 30),
    (2026, 11, 15, 30), (2026, 2, 28, 28), (2027, 2, 1, 28), (2028, 2, 29, 29),
    (2000, 2, 10, 29), (2100, 2, 10, 28),
  ])
  func aMonthEndsOnItsLastDay(year: Int, month: Int, day: Int, lastDay: Int) {
    #expect(
      ReportRange.month(containing: date(year, month, day))
        == ReportRange(first: date(year, month, 1), last: date(year, month, lastDay)))
  }

  @Test func everyWeekFitsItsFirstWeekday() {
    var d = date(2026, 12, 20)  // 20 days in a row, across New Year
    for _ in 0..<20 {
      for firstWeekday in 1...7 {
        let week = ReportRange.week(containing: d, firstWeekday: firstWeekday)
        let context: Comment = "the week containing \(d) that starts on weekday \(firstWeekday)"
        #expect(week.first.weekday == firstWeekday, context)
        #expect(week.last == week.first.adding(days: 6), context)
        #expect(week.contains(d), context)
      }
      d = d.adding(days: 1)
    }
  }

  @Test(arguments: [
    // given, and the weekday it stands for (1 = Sunday ... 7 = Saturday)
    (0, 7), (8, 1), (9, 2), (14, 7), (15, 1), (-1, 6), (-6, 1), (-7, 7),
    (Int.min, 6), (Int.max, 7),
  ])
  func weekNormalizesFirstWeekday(given: Int, weekday: Int) {
    let week = ReportRange.week(containing: dec16, firstWeekday: given)
    #expect(week == ReportRange.week(containing: dec16, firstWeekday: weekday))
    #expect(week.first.weekday == weekday)
  }

  @Test func customAndInvertedRanges() {
    let custom = ReportRange(first: dec15, last: dec17)
    #expect(custom.first == dec15 && custom.last == dec17)
    #expect(custom.contains(dec15) && custom.contains(dec16) && custom.contains(dec17))
    #expect(!custom.contains(dec14) && !custom.contains(dec18))
    #expect(ReportRange(first: dec16, last: dec16) == .day(dec16))

    // A custom report takes in both end days, each stretch counted on the day it starts.
    let stretches = [
      piece(1, A, day: 14, from: "08:00", to: "09:00"),
      piece(2, A, day: 15, from: "08:00", to: "09:00"),
      piece(3, A, day: 16, from: "08:00", to: "09:00"),
      piece(4, A, day: 17, from: "23:00", to: "24:00"),
      piece(5, A, day: 18, from: "08:00", to: "09:00"),
    ]
    let sessions = [
      session(testID(0x201), start: pst(14, "08:00"), pomodoros: 1),
      session(testID(0x202), start: pst(15, "08:00"), pomodoros: 2),
      session(testID(0x203), start: pst(17, "08:00"), pomodoros: 4),
      session(testID(0x204), start: pst(18, "08:00"), pomodoros: 8),
    ]
    let covered = build(custom, stretches, sessions: sessions)
    #expect(covered.range == custom)
    #expect(covered.totals.workMillis == 3 * 3_600_000)
    #expect(covered.pomodoros == 6)

    // The last day before the first is an empty range. It is not turned round into a full one.
    let inverted = ReportRange(first: dec17, last: dec15)
    #expect(inverted.first == dec17 && inverted.last == dec15)
    for d in [dec14, dec15, dec16, dec17, dec18] { #expect(!inverted.contains(d)) }
    let empty = build(inverted, stretches, sessions: sessions)
    #expect(empty == Report(range: inverted, totals: .zero, jobs: [], pomodoros: 0))
  }
}
