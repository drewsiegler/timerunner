// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// One line of the CSV export: a stretch plus the names its job, project and sub-task go by.
public struct CSVRow: Hashable, Sendable {
  public var stretch: Stretch
  public var jobName: String
  public var projectName: String?
  public var subTaskName: String?
  public var todoistTaskID: String?

  public init(
    stretch: Stretch, jobName: String, projectName: String?, subTaskName: String?,
    todoistTaskID: String?
  ) {
    self.stretch = stretch
    self.jobName = jobName
    self.projectName = projectName
    self.subTaskName = subTaskName
    self.todoistTaskID = todoistTaskID
  }
}

/// Formats stretches as the CSV export (spec §5.7). It only formats: time, pay and the local date
/// come from `Stretch`, clock text from `LocalTime`, and every number from `Money.csvString`. The
/// report total is rounded once and each CSV row is rounded on its own, so the CSV amount column
/// can differ from the total by a few cents. A name or Todoist task that starts with `=`, `+`, `-`,
/// `@`, a tab or a carriage return goes out with an apostrophe in front, so a spreadsheet shows it
/// as text and never runs it as a formula; no other column is changed.
public enum CSVWriter {
  /// The header line, without its line ending.
  public static let header =
    "date,start,end,tz,job,project,subtask,kind,minutes,paid,rate,amount,edited,source,todoist_task"

  /// The header, then one line per stretch ordered by start (equal starts by ID text), so the order
  /// never depends on the input order. Every line, the last too, ends with CRLF. A deleted stretch
  /// is skipped without a trace: it is not time anyone worked, even if the caller forgot to filter.
  public static func render(_ rows: [CSVRow]) -> String {
    let lines =
      rows
      .filter { !$0.stretch.meta.isDeleted }
      .sorted { startsBefore($0.stretch, $1.stretch) }
      .map(line)
    return ([header] + lines).map { $0 + "\r\n" }.joined()
  }

  /// `render(rows)` as UTF-8 behind a byte order mark, which makes Excel read it as UTF-8.
  public static func fileData(_ rows: [CSVRow]) -> Data {
    var data = Data([0xEF, 0xBB, 0xBF])
    data.append(contentsOf: render(rows).utf8)
    return data
  }

  private static func startsBefore(_ a: Stretch, _ b: Stretch) -> Bool {
    a.start != b.start ? a.start < b.start : a.id.uuidString < b.id.uuidString
  }

  private static func line(_ row: CSVRow) -> String {
    let s = row.stretch
    let cells: [String] = [
      s.localDate.description,
      LocalTime.clock(s.start, in: s.timeZoneID),
      LocalTime.clock(s.end, in: s.timeZoneID),
      LocalTime.utcOffset(at: s.start, in: s.timeZoneID),
      field(row.jobName),
      field(row.projectName),
      field(row.subTaskName),
      s.kind.rawValue,
      Money.csvString(Decimal(s.millis) / 60_000),
      s.paid ? "yes" : "no",
      s.hourlyRate.map(Money.csvString) ?? "",
      Money.csvString(s.amount),
      s.edited ? "yes" : "no",
      s.source.rawValue,
      field(row.todoistTaskID),
    ]
    return cells.joined(separator: ",")
  }

  /// A text field, quoted when it holds a comma, a double quote, CR or LF, with its quotes doubled.
  /// Before that, text whose first scalar is `=`, `+`, `-`, `@`, a tab or a carriage return gets an
  /// apostrophe in front, so a spreadsheet shows it as text instead of running it as a formula.
  /// Any other text goes out as it is. The scan reads Unicode scalars, not `Character`s, because
  /// Swift counts "\r\n" as one Character that is neither "\r" nor "\n", and a combining mark after
  /// a comma or quote fuses with it.
  private static func field(_ text: String?) -> String {
    guard let text else { return "" }
    let shown = startsLikeFormula(text) ? "'" + text : text
    let mustQuote = shown.unicodeScalars.contains { scalar in
      scalar == "," || scalar == "\"" || scalar == "\r" || scalar == "\n"
    }
    guard mustQuote else { return shown }
    var quoted = String.UnicodeScalarView()
    quoted.append("\"")
    for scalar in shown.unicodeScalars {
      if scalar == "\"" { quoted.append(scalar) }
      quoted.append(scalar)
    }
    quoted.append("\"")
    return String(quoted)
  }

  /// True when a spreadsheet would read a cell with this text as a formula: its first scalar is
  /// `=`, `+`, `-`, `@`, a tab or a carriage return. Empty text and text that starts with a space,
  /// a letter, a digit or an apostrophe are not.
  private static func startsLikeFormula(_ text: String) -> Bool {
    guard let first = text.unicodeScalars.first else { return false }
    switch first {
    case "=", "+", "-", "@", "\t", "\r": return true
    default: return false
    }
  }
}
