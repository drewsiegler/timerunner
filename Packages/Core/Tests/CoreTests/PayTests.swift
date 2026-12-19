// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

@Suite struct PayTests {
  let projectY = testID(0xF2), jobC = testID(0xC), jobD = testID(0xD), jobE = testID(0xE)
  func period(
    _ n: Int, _ owner: RatePeriod.Owner, from: String?, _ rate: Decimal?,
    modified: String = "2026-12-01T00:00:00Z", deleted: Bool = false
  ) -> RatePeriod {
    var m = meta(iso(modified))
    if deleted { m.deletedAt = iso(modified) }
    return RatePeriod(
      id: testID(n), owner: owner, effectiveFrom: from.map(iso), hourlyRate: rate, meta: m)
  }
  var book: RateBook {
    RateBook([
      period(1, .job(jobA), from: nil, 40), period(2, .job(jobA), from: "2026-12-10T17:00:00Z", 50),
      period(3, .project(projectX), from: nil, 60),
      period(4, .project(projectX), from: "2026-12-12T17:00:00Z", nil),
      period(5, .project(projectY), from: "2026-12-14T17:00:00Z", 70),
      period(6, .job(jobB), from: nil, nil),
      period(7, .job(jobA), from: "2026-12-11T00:00:00Z", 99, deleted: true),
      period(8, .job(jobD), from: "2026-12-01T00:00:00Z", 10, modified: "2026-12-01T09:00:00Z"),
      period(9, .job(jobD), from: "2026-12-01T00:00:00Z", 12, modified: "2026-12-01T10:00:00Z"),
      period(10, .job(jobE), from: nil, 30),
      period(11, .job(jobE), from: "2027-01-01T08:00:00Z", 35),
    ])
  }

  @Test func jobRateChangesAtItsStartInstant() {
    #expect(book.rate(for: A, at: iso("2026-12-01T00:00:00Z")) == 40)
    #expect(book.rate(for: A, at: iso("2026-12-10T16:59:59.999Z")) == 40)
    #expect(book.rate(for: A, at: iso("2026-12-10T17:00:00Z")) == 50)
    #expect(book.rate(for: A, at: iso("2026-12-11T18:00:00Z")) == 50)  // deleted 99 ignored
  }

  @Test func projectOverridesComeAndGo() {
    #expect(book.rate(for: AX, at: iso("2026-12-11T00:00:00Z")) == 60)
    #expect(book.rate(for: AX, at: iso("2026-12-13T00:00:00Z")) == 50)
    // Named like `AX` in Fixtures.swift: job A with project Y.
    // swift-format-ignore: AlwaysUseLowerCamelCase
    let AY = WorkTarget(jobID: jobA, projectID: projectY)
    #expect(book.rate(for: AY, at: iso("2026-12-13T00:00:00Z")) == 50)
    #expect(book.rate(for: AY, at: iso("2026-12-15T00:00:00Z")) == 70)
  }

  @Test func unpaidMissingTiedAndFutureRates() {
    #expect(book.rate(for: B, at: iso("2026-12-16T00:00:00Z")) == nil)
    #expect(book.rate(for: WorkTarget(jobID: jobC), at: iso("2026-12-16T00:00:00Z")) == nil)
    #expect(book.rate(for: WorkTarget(jobID: jobD), at: iso("2026-12-16T00:00:00Z")) == 12)
    // Review Focus 4
    #expect(book.rate(for: WorkTarget(jobID: jobE), at: iso("2026-12-16T21:00:00Z")) == 30)
    #expect(book.rate(for: WorkTarget(jobID: jobE), at: iso("2027-01-01T08:00:00Z")) == 35)
  }

  @Test func pricingByKind() {
    let t = iso("2026-12-16T21:00:00Z")
    let pays = breaksPaidBook(paid: jobA, jobB)
    let doesNotPay = breaksPaidBook()
    #expect(
      Pricing.price(kind: .work, target: A, start: t, rates: book, breaksPaid: doesNotPay)
        == Price(hourlyRate: 50, paid: true))
    #expect(
      Pricing.price(kind: .breakTime, target: A, start: t, rates: book, breaksPaid: pays)
        == Price(hourlyRate: 50, paid: true))
    #expect(
      Pricing.price(kind: .breakTime, target: A, start: t, rates: book, breaksPaid: doesNotPay)
        == Price(hourlyRate: 50, paid: false))
    #expect(
      Pricing.price(kind: .breakOverrun, target: A, start: t, rates: book, breaksPaid: pays)
        == Price(hourlyRate: 50, paid: false))
    #expect(
      Pricing.price(kind: .work, target: B, start: t, rates: book, breaksPaid: pays)
        == Price(hourlyRate: nil, paid: false))
    let zero = RateBook([period(12, .job(jobC), from: nil, 0)])
    #expect(
      Pricing.price(
        kind: .work, target: WorkTarget(jobID: jobC), start: t, rates: zero,
        breaksPaid: doesNotPay) == Price(hourlyRate: 0, paid: true))
  }
}
