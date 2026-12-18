// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

@Suite struct LocalTimeTests {
  @Test func localDateFollowsTheZone() {
    #expect(LocalTime.date(of: iso("2026-12-17T07:59:59Z"), in: la).description == "2026-12-16")
    #expect(LocalTime.date(of: iso("2026-12-17T08:00:00Z"), in: la).description == "2026-12-17")
  }

  @Test func splitsAtLocalMidnight() {
    let pieces = LocalTime.splitAtDayBoundaries(
      DateInterval(start: iso("2026-12-17T07:50:00Z"), end: iso("2026-12-17T08:20:00Z")), in: la)
    #expect(pieces.map(\.start) == [iso("2026-12-17T07:50:00Z"), iso("2026-12-17T08:00:00Z")])
    #expect(pieces.map(\.end) == [iso("2026-12-17T08:00:00Z"), iso("2026-12-17T08:20:00Z")])
  }

  @Test func multiDaySplitAndExactMidnightEnd() {
    let three = LocalTime.splitAtDayBoundaries(
      DateInterval(start: iso("2026-12-17T06:00:00Z"), end: iso("2026-12-18T09:00:00Z")), in: la)
    #expect(
      three.map(\.start) == [
        iso("2026-12-17T06:00:00Z"), iso("2026-12-17T08:00:00Z"), iso("2026-12-18T08:00:00Z"),
      ])
    let one = LocalTime.splitAtDayBoundaries(
      DateInterval(start: iso("2026-12-17T07:50:00Z"), end: iso("2026-12-17T08:00:00Z")), in: la)
    #expect(one.count == 1)
  }

  @Test func dayWithoutMidnightSplitsAtItsRealStart() {
    let santiago = "America/Santiago"
    let pieces = LocalTime.splitAtDayBoundaries(
      DateInterval(start: iso("2026-09-06T03:30:00Z"), end: iso("2026-09-06T04:30:00Z")),
      in: santiago)
    #expect(pieces.map(\.start) == [iso("2026-09-06T03:30:00Z"), iso("2026-09-06T04:00:00Z")])
    #expect(
      LocalTime.date(of: iso("2026-09-06T03:30:00Z"), in: santiago).description == "2026-09-05")
    #expect(
      LocalTime.date(of: iso("2026-09-06T04:00:00Z"), in: santiago).description == "2026-09-06")
  }

  @Test func daylightSavingDaysHaveTheirRealLength() throws {
    #expect(
      LocalTime.dayInterval(try #require(LocalDate("2026-03-08")), in: la).duration == 23 * 3600)
    #expect(
      LocalTime.dayInterval(try #require(LocalDate("2026-11-01")), in: la).duration == 25 * 3600)
    let fallBack = LocalTime.splitAtDayBoundaries(
      DateInterval(start: iso("2026-11-01T07:30:00Z"), end: iso("2026-11-01T09:30:00Z")), in: la)
    #expect(fallBack.count == 1)
  }

  @Test(arguments: [
    ("2026-12-16T21:00:00Z", la, "-08:00"), ("2026-07-01T19:00:00Z", la, "-07:00"),
    ("2026-12-16T21:00:00Z", "Asia/Kolkata", "+05:30"), ("2026-12-16T21:00:00Z", "UTC", "+00:00"),
    ("2026-12-16T21:00:00Z", "Not/AZone", "+00:00"),
  ])
  func utcOffsets(instant: String, zone: String, expected: String) {
    #expect(LocalTime.utcOffset(at: iso(instant), in: zone) == expected)
  }

  @Test func clockAndDateArithmetic() throws {
    #expect(LocalTime.clock(iso("2026-12-16T21:00:00Z"), in: la) == "13:00")
    #expect(try #require(LocalDate("2026-12-31")).adding(days: 1).description == "2027-01-01")
    #expect(try #require(LocalDate("2028-02-28")).adding(days: 1).description == "2028-02-29")
    #expect(try #require(LocalDate("2026-12-16")).weekday == 4)
    #expect(LocalDate(year: 2026, month: 12, day: 16) < LocalDate(year: 2027, month: 1, day: 1))
  }

  @Test func isoFixtureAcceptsFractionalSeconds() {
    #expect(iso("2026-12-10T16:59:59.999Z").millis == iso("2026-12-10T16:59:59Z").millis + 999)
  }
}
