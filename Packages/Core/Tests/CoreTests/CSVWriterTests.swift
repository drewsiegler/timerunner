// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

@Suite struct CSVWriterTests {
  /// A row for Dec 16, 13:00 to 13:25 in Los Angeles at $40 an hour, unless told otherwise.
  func row(
    _ n: Int = 1, from: String = "2026-12-16T21:00:00Z", to: String = "2026-12-16T21:25:00Z",
    kind: Stretch.Kind = .work, rate: Decimal? = 40, paid: Bool = true, zone: String = la,
    job: String = "Job A", project: String? = "Grant writing",
    subTask: String? = "Budget narrative", todoist: String? = nil,
    source: Stretch.Source = .timer, edited: Bool = false, deleted: Bool = false
  ) -> CSVRow {
    var s = stretch(testID(n), AX, kind, from: from, to: to, rate: rate, paid: paid, zone: zone)
    s.source = source
    s.edited = edited
    if deleted { s.meta.deletedAt = iso("2026-12-17T00:00:00Z") }
    return CSVRow(
      stretch: s, jobName: job, projectName: project, subTaskName: subTask, todoistTaskID: todoist)
  }

  /// What `render` gives after its header line.
  func body(_ rows: [CSVRow]) -> String {
    let text = Array(CSVWriter.render(rows).utf8)
    let headerLine = Array((CSVWriter.header + "\r\n").utf8)
    guard text.starts(with: headerLine) else { return String(decoding: text, as: UTF8.self) }
    return String(decoding: text.dropFirst(headerLine.count), as: UTF8.self)
  }

  /// The cells of a one-row export, by column name. Only for rows without commas in their names.
  func cells(_ row: CSVRow) -> [String: String] {
    let names = CSVWriter.header.split(separator: ",").map(String.init)
    let values = body([row]).split(separator: ",", omittingEmptySubsequences: false)
    return Dictionary(uniqueKeysWithValues: zip(names, values.map(String.init)))
  }

  // MARK: Layout

  @Test func headerIsVerbatim() {
    #expect(
      CSVWriter.header
        == "date,start,end,tz,job,project,subtask,kind,minutes,paid,rate,amount,edited,source,todoist_task"
    )
  }

  @Test func specExampleRowsMatchExactly() {
    let work = CSVRow(
      stretch: stretch(
        testID(1), AX, .work, from: "2026-12-16T21:00:00Z", to: "2026-12-16T21:25:00Z",
        rate: 40, paid: true),
      jobName: "Job A", projectName: "Grant writing", subTaskName: "Budget narrative",
      todoistTaskID: nil)
    let brk = CSVRow(
      stretch: stretch(
        testID(2), AX, .breakTime, from: "2026-12-16T21:25:00Z", to: "2026-12-16T21:30:00Z",
        rate: 40, paid: false),
      jobName: "Job A", projectName: "Grant writing", subTaskName: "Budget narrative",
      todoistTaskID: nil)
    #expect(
      CSVWriter.render([brk, work])
        == "date,start,end,tz,job,project,subtask,kind,minutes,paid,rate,amount,edited,source,todoist_task\r\n"
        + "2026-12-16,13:00,13:25,-08:00,Job A,Grant writing,Budget narrative,work,25.00,yes,40.00,16.67,no,timer,\r\n"
        + "2026-12-16,13:25,13:30,-08:00,Job A,Grant writing,Budget narrative,break,5.00,no,40.00,0.00,no,timer,\r\n"
    )
  }

  @Test func everyLineEndsWithCRLF() {
    // Swift reads "\r\n" as one Character, so look at the bytes.
    let bytes = Array(CSVWriter.render([row(1), row(2)]).utf8)
    let lineFeeds = bytes.indices.filter { bytes[$0] == 0x0A }
    #expect(lineFeeds.count == 3)  // the header and two rows
    #expect(lineFeeds.allSatisfy { $0 > 0 && bytes[$0 - 1] == 0x0D })
    #expect(bytes.filter { $0 == 0x0D }.count == 3)
    #expect(bytes.suffix(2) == [0x0D, 0x0A])  // the last line has its ending too
  }

  @Test func fileDataHasABOMAndUTF8() {
    let rows = [row(job: "Caf\u{E9}")]
    let data = CSVWriter.fileData(rows)
    #expect(Array(data.prefix(3)) == [0xEF, 0xBB, 0xBF])
    #expect(data.dropFirst(3).starts(with: Data("date,".utf8)))  // one BOM, then the header
    #expect(String(decoding: data.dropFirst(3), as: UTF8.self) == CSVWriter.render(rows))
    #expect(data.range(of: Data([0x43, 0x61, 0x66, 0xC3, 0xA9])) != nil)  // "Café" in UTF-8
    #expect(
      CSVWriter.fileData([]) == Data([0xEF, 0xBB, 0xBF]) + Data((CSVWriter.header + "\r\n").utf8))
  }

  // MARK: Quoting

  @Test func quotesAwkwardNames() {
    #expect(
      body([row(job: #"Smith, Jones & "Co""#)])
        == #"2026-12-16,13:00,13:25,-08:00,"Smith, Jones & ""Co""",Grant writing,Budget narrative,work,25.00,yes,40.00,16.67,no,timer,"#
        + "\r\n")
    #expect(
      body([row(project: "Phase 1\nPhase 2")])
        == "2026-12-16,13:00,13:25,-08:00,Job A,\"Phase 1\nPhase 2\",Budget narrative,work,25.00,yes,40.00,16.67,no,timer,\r\n"
    )
  }

  @Test(arguments: [
    ("plain", "plain"), ("", ""),
    ("  padded  ", "  padded  "),  // no trimming
    ("O'Brien; Sons\ttab", "O'Brien; Sons\ttab"),
    ("Zo\u{EB} \u{65E5}\u{672C}", "Zo\u{EB} \u{65E5}\u{672C}"),
    ("a,b", "\"a,b\""),
    ("say \"hi\"", "\"say \"\"hi\"\"\""),
    ("\"", "\"\"\"\""),
    ("line\nbreak", "\"line\nbreak\""),
    ("line\rbreak", "\"line\rbreak\""),
    ("line\r\nbreak", "\"line\r\nbreak\""),  // one Character in Swift, still a CR and an LF
    ("a,\u{301}b", "\"a,\u{301}b\""),  // a combining accent fuses with the comma into one Character
    ("a\"\u{301}b", "\"a\"\"\u{301}b\""),
  ])
  func aFieldIsQuotedOnlyWhenItMustBe(name: String, field: String) {
    #expect(
      body([row(job: name)])
        == "2026-12-16,13:00,13:25,-08:00,\(field),Grant writing,Budget narrative,work,25.00,yes,40.00,16.67,no,timer,\r\n"
    )
  }

  @Test func textGoesOutByteForByte() {
    // Swift's == treats "e" plus U+0301 as the same string as "é", so comparing Strings can't show
    // whether the writer changed the text. The bytes can. A decomposed name stays decomposed and a
    // precomposed one stays precomposed, whether or not the cell is quoted.
    let decomposed = "Zoe\u{301}"
    let precomposed = "Zo\u{E9}"
    let r = row(job: decomposed, project: precomposed, subTask: "\(decomposed), Jr.")
    let bytes = Data(CSVWriter.render([r]).utf8)
    // Three cells in a row, each after a comma: "Zoe" and U+0301, then "Zo" and the precomposed é,
    // then a quoted cell of "Zoe", U+0301 and ", Jr." (it holds a comma, so it gets quotes).
    let expected: [UInt8] =
      [0x2C, 0x5A, 0x6F, 0x65, 0xCC, 0x81]
      + [0x2C, 0x5A, 0x6F, 0xC3, 0xA9]
      + [0x2C, 0x22, 0x5A, 0x6F, 0x65, 0xCC, 0x81, 0x2C, 0x20, 0x4A, 0x72, 0x2E, 0x22]
      + [0x2C]
    #expect(bytes.range(of: Data(expected)) != nil)
  }

  @Test func everyTextColumnGoesThroughTheQuotingRule() {
    let r = row(job: "a,1", project: "b\"2", subTask: "c\n3", todoist: "d,4")
    #expect(
      body([r])
        == "2026-12-16,13:00,13:25,-08:00,\"a,1\",\"b\"\"2\",\"c\n3\",work,25.00,yes,40.00,16.67,no,timer,\"d,4\"\r\n"
    )
  }

  // MARK: Formula guard (Q13)

  @Test(arguments: [
    // The six scalars that make a spreadsheet read a cell as a formula, first in the text.
    ("=SUM(A1:A9)", "'=SUM(A1:A9)"),
    ("+1 555 0100", "'+1 555 0100"),
    ("-5 degrees", "'-5 degrees"),
    ("@handle", "'@handle"),
    ("\tindented", "'\tindented"),
    ("\rreturned", "\"'\rreturned\""),  // the CR needs the quotes as well
    ("=", "'="),  // a trigger and nothing else
    // A trigger first in a name that has to be quoted anyway: the apostrophe goes inside the quotes.
    ("=1,2", "\"'=1,2\""),
    ("-say \"hi\"", "\"'-say \"\"hi\"\"\""),
    ("@line\nbreak", "\"'@line\nbreak\""),
    // Swift reads "=" plus an accent, and "\r\n", each as one Character that is neither "=" nor
    // "\r", so only a scan of the scalars finds the trigger.
    ("=\u{301}x", "'=\u{301}x"),
    ("\r\nx", "\"'\r\nx\""),
  ])
  func aNameThatStartsLikeAFormulaGetsAnApostrophe(name: String, field: String) {
    #expect(
      body([row(job: name)])
        == "2026-12-16,13:00,13:25,-08:00,\(field),Grant writing,Budget narrative,work,25.00,yes,40.00,16.67,no,timer,\r\n"
    )
  }

  @Test(arguments: [
    "Job A", "A=B", "007", "3-D printing", "O'Brien", "Zo\u{EB}",  // a letter or a digit first
    "x=1", "a+b", "a-b", "me@work", "tab\there",  // a trigger, but not first
    " =padded", " -1", " +1", " @x",  // a space first: nothing is trimmed, so nothing is guarded
    "'=quoted", "'+1", "'-1", "'@x", "'",  // an apostrophe first
  ])
  func aNameThatDoesNotStartLikeAFormulaIsUntouched(name: String) {
    #expect(
      body([row(job: name)])
        == "2026-12-16,13:00,13:25,-08:00,\(name),Grant writing,Budget narrative,work,25.00,yes,40.00,16.67,no,timer,\r\n"
    )
  }

  @Test func missingAndEmptyTextStayEmptyCells() {
    #expect(
      body([row(project: nil, subTask: nil, todoist: nil)])
        == "2026-12-16,13:00,13:25,-08:00,Job A,,,work,25.00,yes,40.00,16.67,no,timer,\r\n")
    #expect(
      body([row(job: "", project: "", subTask: "", todoist: "")])
        == "2026-12-16,13:00,13:25,-08:00,,,,work,25.00,yes,40.00,16.67,no,timer,\r\n")
  }

  @Test(arguments: ["job", "project", "subtask", "todoist_task"])
  func theGuardAppliesToEachOfTheFourTextColumns(column: String) {
    // Only the named column holds a formula; the other three hold plain text and must not change.
    func typed(_ name: String) -> String { name == column ? "=1+1" : "plain" }
    func shown(_ name: String) -> String { name == column ? "'=1+1" : "plain" }
    let r = row(
      job: typed("job"), project: typed("project"), subTask: typed("subtask"),
      todoist: typed("todoist_task"))
    #expect(
      body([r])
        == "2026-12-16,13:00,13:25,-08:00,\(shown("job")),\(shown("project")),\(shown("subtask")),work,25.00,yes,40.00,16.67,no,timer,\(shown("todoist_task"))\r\n"
    )
  }

  @Test func theNumberColumnsAreNeverGuarded() {
    // The figures of the spec example row, beside four names that all get the apostrophe. The tz
    // column starts with "-" here, and it is no more a name than the numbers are.
    #expect(
      body([row(job: "=a", project: "+b", subTask: "-c", todoist: "@d")])
        == "2026-12-16,13:00,13:25,-08:00,'=a,'+b,'-c,work,25.00,yes,40.00,16.67,no,timer,'@d\r\n"
    )
    // A rate typed with a minus sign, and an end before the start, put "-" first in the rate,
    // amount and minutes columns. A number that begins with "-" stays a number.
    #expect(
      body([row(rate: -5)])
        == "2026-12-16,13:00,13:25,-08:00,Job A,Grant writing,Budget narrative,work,25.00,yes,-5.00,-2.08,no,timer,\r\n"
    )
    #expect(
      body([row(from: "2026-12-16T21:25:00Z", to: "2026-12-16T21:00:00Z")])
        == "2026-12-16,13:25,13:00,-08:00,Job A,Grant writing,Budget narrative,work,-25.00,yes,40.00,-16.67,no,timer,\r\n"
    )
  }

  // MARK: Columns

  @Test func unpaidJobMissingNamesAndTodoist() {
    let unpaid = row(
      rate: nil, paid: false, job: "Job B", project: nil, subTask: nil, source: .manual)
    #expect(
      body([unpaid]) == "2026-12-16,13:00,13:25,-08:00,Job B,,,work,25.00,no,,0.00,no,manual,\r\n")
    let linked = row(
      rate: nil, paid: false, job: "Job B", project: nil, subTask: nil, todoist: "8bX2",
      source: .manual)
    #expect(
      body([linked])
        == "2026-12-16,13:00,13:25,-08:00,Job B,,,work,25.00,no,,0.00,no,manual,8bX2\r\n")
  }

  @Test func paidWithoutARateStillPrintsAZeroAmount() {
    #expect(
      body([row(rate: nil, paid: true)])
        == "2026-12-16,13:00,13:25,-08:00,Job A,Grant writing,Budget narrative,work,25.00,yes,,0.00,no,timer,\r\n"
    )
  }

  @Test func overrunEditedAndSummerOffset() {
    let overrun = row(
      3, from: "2026-07-15T21:00:00Z", to: "2026-07-15T21:10:00Z", kind: .breakOverrun,
      paid: false, edited: true)
    #expect(
      body([overrun])
        == "2026-07-15,14:00,14:10,-07:00,Job A,Grant writing,Budget narrative,break_overrun,10.00,no,40.00,0.00,yes,timer,\r\n"
    )
  }

  @Test(arguments: [
    (Stretch.Kind.work, "work"), (.breakTime, "break"), (.breakOverrun, "break_overrun"),
  ])
  func kindPrintsItsRawValue(kind: Stretch.Kind, text: String) {
    #expect(cells(row(kind: kind, paid: false))["kind"] == text)
  }

  @Test(arguments: [
    (Stretch.Source.timer, "timer"), (.manual, "manual"), (.nudge, "nudge"),
  ])
  func sourcePrintsItsRawValue(source: Stretch.Source, text: String) {
    #expect(cells(row(source: source))["source"] == text)
  }

  @Test func fractionalMinutes() {
    let r = row(to: "2026-12-16T21:25:30Z")
    #expect(
      body([r])
        == "2026-12-16,13:00,13:25,-08:00,Job A,Grant writing,Budget narrative,work,25.50,yes,40.00,17.00,no,timer,\r\n"
    )
  }

  @Test(arguments: [
    // Columns: rate, millis, minutes shown, rate shown, amount shown.
    // Minutes 0.005: a half rounds up, not to even.
    ("36", Millis(300), "0.01", "36.00", "0.00"),
    // Amount 0.025. Rounding the minutes first would make it 0.02.
    ("36", 2_500, "0.04", "36.00", "0.03"),
    // Amount 0.125 is exact in binary, so a Double formatter would round it to even.
    ("36", 12_500, "0.21", "36.00", "0.13"),
    // Minutes and rate are both 0.125.
    ("0.125", 7_500, "0.13", "0.13", "0.00"),
    ("37.505", 3_600_000, "60.00", "37.51", "37.51"),
    // Past a thousand there is still no thousands separator to break the columns.
    ("1250", 72_000_000, "1200.00", "1250.00", "25000.00"),
  ])
  func numbersRoundHalfAwayFromZeroToTwoDecimals(
    rate: String, millis: Millis, minutes: String, rateShown: String, amountShown: String
  ) throws {
    let hourly = try #require(Decimal(string: rate))
    var r = row(rate: hourly)
    r.stretch.end = Date(millis: r.stretch.start.millis + millis)
    let shown = cells(r)
    #expect(shown["minutes"] == minutes)
    #expect(shown["rate"] == rateShown)
    #expect(shown["amount"] == amountShown)
  }

  // MARK: Time zones

  @Test func endsAtMidnight() {
    let r = row(from: "2026-12-17T07:30:00Z", to: "2026-12-17T08:00:00Z")
    #expect(
      body([r])
        == "2026-12-16,23:30,00:00,-08:00,Job A,Grant writing,Budget narrative,work,30.00,yes,40.00,20.00,no,timer,\r\n"
    )
  }

  @Test(arguments: [
    // Spring forward: 01:30 PST to 03:30 PDT is one hour.
    ("2026-03-08T09:30:00Z", "2026-03-08T10:30:00Z", "2026-03-08,01:30,03:30,-08:00"),
    // Fall back: 01:30 PDT to 01:30 PST is one hour.
    ("2026-11-01T08:30:00Z", "2026-11-01T09:30:00Z", "2026-11-01,01:30,01:30,-07:00"),
  ])
  func offsetIsTheOneAtTheStartAcrossDaylightSaving(from: String, to: String, leading: String) {
    let rest = ",Job A,Grant writing,Budget narrative,work,60.00,yes,40.00,40.00,no,timer,\r\n"
    #expect(body([row(from: from, to: to)]) == leading + rest)
  }

  @Test func eachRowIsShownInItsOwnZoneAndSortedByInstant() {
    let kolkata = row(
      2, from: "2026-12-16T21:00:00Z", to: "2026-12-16T21:30:00Z", zone: "Asia/Kolkata",
      job: "Kolkata")
    let losAngeles = row(
      1, from: "2026-12-16T22:00:00Z", to: "2026-12-16T22:25:00Z", job: "Los Angeles")
    // Kolkata started first, though its local date is the later one and its ID the larger.
    let expected =
      "2026-12-17,02:30,03:00,+05:30,Kolkata,Grant writing,Budget narrative,work,30.00,yes,40.00,20.00,no,timer,\r\n"
      + "2026-12-16,14:00,14:25,-08:00,Los Angeles,Grant writing,Budget narrative,work,25.00,yes,40.00,16.67,no,timer,\r\n"
    #expect(body([losAngeles, kolkata]) == expected)
    #expect(body([kolkata, losAngeles]) == expected)
  }

  @Test func anUnknownZoneFallsBackToGMT() {
    #expect(
      body([row(zone: "Nowhere/Land")])
        == "2026-12-16,21:00,21:25,+00:00,Job A,Grant writing,Budget narrative,work,25.00,yes,40.00,16.67,no,timer,\r\n"
    )
  }

  // MARK: Order

  @Test func rowsSortByStartWhateverTheInputOrder() {
    // Start order is the reverse of ID order, so sorting by ID alone would fail.
    let early = row(3, from: "2026-12-16T17:00:00Z", to: "2026-12-16T17:30:00Z", job: "Early")
    let middle = row(2, from: "2026-12-16T18:00:00Z", to: "2026-12-16T18:30:00Z", job: "Middle")
    let late = row(1, from: "2026-12-16T19:00:00Z", to: "2026-12-16T19:30:00Z", job: "Late")
    let expected =
      "2026-12-16,09:00,09:30,-08:00,Early,Grant writing,Budget narrative,work,30.00,yes,40.00,20.00,no,timer,\r\n"
      + "2026-12-16,10:00,10:30,-08:00,Middle,Grant writing,Budget narrative,work,30.00,yes,40.00,20.00,no,timer,\r\n"
      + "2026-12-16,11:00,11:30,-08:00,Late,Grant writing,Budget narrative,work,30.00,yes,40.00,20.00,no,timer,\r\n"
    let rows = [late, early, middle]
    for order in [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]] {
      #expect(body(order.map { rows[$0] }) == expected)
    }
  }

  @Test func rowsWithEqualStartsSortByID() {
    // The smaller ID has the name that sorts last, so neither name order nor input order can pass.
    let first = row(1, job: "Zed")
    let second = row(2, job: "Abe")
    let expected =
      "2026-12-16,13:00,13:25,-08:00,Zed,Grant writing,Budget narrative,work,25.00,yes,40.00,16.67,no,timer,\r\n"
      + "2026-12-16,13:00,13:25,-08:00,Abe,Grant writing,Budget narrative,work,25.00,yes,40.00,16.67,no,timer,\r\n"
    #expect(body([first, second]) == expected)
    #expect(body([second, first]) == expected)
  }

  // MARK: Deleted stretches

  @Test func deletedStretchesAreNotExported() {
    let early = row(1, from: "2026-12-16T17:00:00Z", to: "2026-12-16T17:30:00Z", job: "Early")
    let gone = row(
      2, from: "2026-12-16T18:00:00Z", to: "2026-12-16T18:30:00Z", job: "Gone", deleted: true)
    let late = row(3, from: "2026-12-16T19:00:00Z", to: "2026-12-16T19:30:00Z", job: "Late")
    // No trace of the deleted row between the others: no empty line either.
    #expect(
      body([late, gone, early])
        == "2026-12-16,09:00,09:30,-08:00,Early,Grant writing,Budget narrative,work,30.00,yes,40.00,20.00,no,timer,\r\n"
        + "2026-12-16,11:00,11:30,-08:00,Late,Grant writing,Budget narrative,work,30.00,yes,40.00,20.00,no,timer,\r\n"
    )
  }

  @Test func onlyTheHeaderWhenThereIsNothingToExport() {
    let headerOnly = CSVWriter.header + "\r\n"
    #expect(CSVWriter.render([]) == headerOnly)
    #expect(CSVWriter.render([row(1, deleted: true), row(2, deleted: true)]) == headerOnly)
  }
}
