// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

/// The break-pay history (Drew, 2026-12-19, deciding Q2). A job's "breaks are paid" setting has dated
/// entries, like the rate history, and a stretch is judged by the setting in effect at its start.
@Suite struct BreaksPaidBookTests {
  func entry(
    _ n: Int, _ job: UUID = jobA, from: String?, _ paid: Bool,
    modified: String = "2026-12-01T00:00:00Z", deleted: Bool = false
  ) -> BreaksPaidPeriod {
    var recordMeta = meta(iso(modified))
    if deleted { recordMeta.deletedAt = iso(modified) }
    return BreaksPaidPeriod(
      id: testID(n), jobID: job, effectiveFrom: from.map(iso), breaksPaid: paid, meta: recordMeta)
  }

  func pays(_ book: BreaksPaidBook, _ job: UUID = jobA, at instant: String) -> Bool {
    book.paysForBreaks(jobID: job, at: iso(instant))
  }

  func permutations<T>(of items: [T]) -> [[T]] {
    guard items.count > 1 else { return [items] }
    return items.indices.flatMap { index in
      var rest = items
      let head = rest.remove(at: index)
      return permutations(of: rest).map { [head] + $0 }
    }
  }

  // MARK: The lookup

  @Test func noEntryMeansBreaksAreUnpaid() {
    #expect(!pays(BreaksPaidBook([]), at: "2026-12-16T00:00:00Z"))
  }

  @Test func anEntryFromTheBeginningAppliesAtEveryInstant() {
    let book = BreaksPaidBook([entry(1, from: nil, true)])
    #expect(book.paysForBreaks(jobID: jobA, at: .distantPast))
    #expect(pays(book, at: "2026-12-16T00:00:00Z"))
    #expect(book.paysForBreaks(jobID: jobA, at: .distantFuture))
  }

  @Test func anEntryAppliesFromItsStartInstant() {
    let book = BreaksPaidBook([entry(1, from: "2026-12-10T17:00:00Z", true)])
    #expect(!pays(book, at: "2026-12-10T16:59:59.999Z"))  // no entry in effect yet
    #expect(pays(book, at: "2026-12-10T17:00:00Z"))
    #expect(pays(book, at: "2026-12-11T00:00:00Z"))
  }

  @Test func theLatestStartInEffectWins() {
    let book = BreaksPaidBook([
      entry(1, from: nil, false),
      entry(2, from: "2026-12-10T17:00:00Z", true),
      entry(3, from: "2026-12-12T17:00:00Z", false),
    ])
    #expect(!pays(book, at: "2026-12-09T00:00:00Z"))
    #expect(pays(book, at: "2026-12-10T17:00:00Z"))
    #expect(pays(book, at: "2026-12-11T00:00:00Z"))
    #expect(!pays(book, at: "2026-12-12T17:00:00Z"))
    #expect(!pays(book, at: "2026-12-20T00:00:00Z"))
  }

  @Test func entriesStartingTogetherGoToTheLaterEdit() {
    let early = entry(1, from: "2026-12-10T17:00:00Z", true, modified: "2026-12-01T09:00:00Z")
    let late = entry(2, from: "2026-12-10T17:00:00Z", false, modified: "2026-12-01T10:00:00Z")
    #expect(!pays(BreaksPaidBook([early, late]), at: "2026-12-11T00:00:00Z"))
    #expect(!pays(BreaksPaidBook([late, early]), at: "2026-12-11T00:00:00Z"))
    // The same edit time as well: the greater ID wins.
    let low = entry(2, from: "2026-12-10T17:00:00Z", false)
    let high = entry(3, from: "2026-12-10T17:00:00Z", true)
    #expect(pays(BreaksPaidBook([low, high]), at: "2026-12-11T00:00:00Z"))
    #expect(pays(BreaksPaidBook([high, low]), at: "2026-12-11T00:00:00Z"))
  }

  /// Two devices set the switch from the same instant. The ID only breaks a tie in the edit time,
  /// so the person's newer choice cannot lose to an older one that happens to have a greater ID.
  @Test func theLaterEditWinsATieEvenWithTheSmallerID() {
    let olderOn = entry(3, from: "2026-12-10T17:00:00Z", true, modified: "2026-12-01T09:00:00Z")
    let newerOff = entry(2, from: "2026-12-10T17:00:00Z", false, modified: "2026-12-01T10:00:00Z")
    #expect(!pays(BreaksPaidBook([olderOn, newerOff]), at: "2026-12-11T00:00:00Z"))
    #expect(!pays(BreaksPaidBook([newerOff, olderOn]), at: "2026-12-11T00:00:00Z"))
    // The other way round, so the answer is not simply "unpaid".
    let olderOff = entry(3, from: "2026-12-10T17:00:00Z", false, modified: "2026-12-01T09:00:00Z")
    let newerOn = entry(2, from: "2026-12-10T17:00:00Z", true, modified: "2026-12-01T10:00:00Z")
    #expect(pays(BreaksPaidBook([olderOff, newerOn]), at: "2026-12-11T00:00:00Z"))
    #expect(pays(BreaksPaidBook([newerOn, olderOff]), at: "2026-12-11T00:00:00Z"))
  }

  @Test func deletedEntriesAreIgnored() {
    let book = BreaksPaidBook([
      entry(1, from: nil, false),
      entry(2, from: "2026-12-10T17:00:00Z", true, deleted: true),
    ])
    #expect(!pays(book, at: "2026-12-11T00:00:00Z"))
  }

  @Test func jobsAreIndependent() {
    let onlyA = BreaksPaidBook([entry(1, jobA, from: nil, true)])
    #expect(pays(onlyA, jobA, at: "2026-12-16T00:00:00Z"))
    #expect(!pays(onlyA, jobB, at: "2026-12-16T00:00:00Z"))
    let onlyB = BreaksPaidBook([entry(2, jobB, from: nil, true)])
    #expect(!pays(onlyB, jobA, at: "2026-12-16T00:00:00Z"))
    #expect(pays(onlyB, jobB, at: "2026-12-16T00:00:00Z"))
  }

  @Test func theOrderOfTheEntriesDoesNotMatter() {
    let entries = [
      entry(1, from: nil, false),
      // The later edit (ID 2) has the smaller ID, so the edit time, not the ID, must decide the tie.
      entry(3, from: "2026-12-10T17:00:00Z", true, modified: "2026-12-01T09:00:00Z"),
      entry(2, from: "2026-12-10T17:00:00Z", false, modified: "2026-12-01T10:00:00Z"),
      entry(4, from: "2026-12-12T17:00:00Z", true),
    ]
    let instants = [
      "2026-12-09T00:00:00Z", "2026-12-10T17:00:00Z", "2026-12-11T00:00:00Z",
      "2026-12-12T17:00:00Z", "2026-12-20T00:00:00Z",
    ]
    let expected = [false, false, false, true, true]
    let orders = permutations(of: entries)
    #expect(orders.count == 24)
    for order in orders {
      let book = BreaksPaidBook(order)
      #expect(instants.map { pays(book, at: $0) } == expected)
    }
  }

  @Test func aFutureEntryDoesNotApplyYet() {
    let book = BreaksPaidBook([
      entry(1, from: nil, false), entry(2, from: "2027-01-01T08:00:00Z", true),
    ])
    #expect(!pays(book, at: "2026-12-16T21:00:00Z"))
    #expect(pays(book, at: "2027-01-01T08:00:00Z"))
  }

  // MARK: Pricing

  /// Job A pays 50 an hour from the beginning. Job B has no rate.
  var rates: RateBook {
    RateBook([
      RatePeriod(
        id: testID(0x50), owner: .job(jobA), effectiveFrom: nil, hourlyRate: 50,
        meta: meta(iso("2026-01-01T00:00:00Z")))
    ])
  }

  @Test func aBreakIsJudgedByTheSettingAtItsStart() {
    let book = BreaksPaidBook([
      entry(1, from: nil, false), entry(2, from: "2026-12-16T20:00:00Z", true),
    ])
    #expect(
      Pricing.price(
        kind: .breakTime, target: A, start: iso("2026-12-16T19:59:59Z"), rates: rates,
        breaksPaid: book) == Price(hourlyRate: 50, paid: false))
    #expect(
      Pricing.price(
        kind: .breakTime, target: A, start: iso("2026-12-16T20:00:00Z"), rates: rates,
        breaksPaid: book) == Price(hourlyRate: 50, paid: true))
  }

  @Test func aPayingSettingDoesNotPayABreakWithoutARate() {
    let book = BreaksPaidBook([entry(1, jobB, from: nil, true)])
    #expect(
      Pricing.price(
        kind: .breakTime, target: B, start: iso("2026-12-16T20:00:00Z"), rates: rates,
        breaksPaid: book) == Price(hourlyRate: nil, paid: false))
  }

  @Test func workAndOverrunIgnoreTheSetting() {
    let start = iso("2026-12-16T20:00:00Z")
    for book in [breaksPaidBook(paid: jobA), breaksPaidBook()] {
      #expect(
        Pricing.price(kind: .work, target: A, start: start, rates: rates, breaksPaid: book)
          == Price(hourlyRate: 50, paid: true))
      #expect(
        Pricing.price(kind: .breakOverrun, target: A, start: start, rates: rates, breaksPaid: book)
          == Price(hourlyRate: 50, paid: false))
    }
  }
}
