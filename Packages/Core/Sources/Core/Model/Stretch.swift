// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// One continuous run of work or break, with the pay terms fixed when it started.
public struct Stretch: Identifiable, Hashable, Sendable, Codable {
  public enum Kind: String, CaseIterable, Sendable, Codable {
    case work
    case breakTime = "break"
    case breakOverrun = "break_overrun"
  }

  public enum Source: String, Sendable, Codable { case timer, manual, nudge }

  public var id: UUID
  public var sessionID: UUID?
  public var target: WorkTarget
  public var kind: Kind
  public var start: Date
  public var end: Date
  public var timeZoneID: String
  public var paid: Bool
  public var hourlyRate: Decimal?
  /// True when the user typed this rate. A hand-set rate stays through time edits.
  public var rateSetByHand: Bool
  public var source: Source
  public var edited: Bool
  public var needsReview: Bool
  public var meta: RecordMeta

  public init(
    id: UUID, sessionID: UUID?, target: WorkTarget, kind: Kind, start: Date, end: Date,
    timeZoneID: String, paid: Bool, hourlyRate: Decimal?, source: Source, edited: Bool,
    needsReview: Bool, meta: RecordMeta, rateSetByHand: Bool = false
  ) {
    self.id = id
    self.sessionID = sessionID
    self.target = target
    self.kind = kind
    self.start = start
    self.end = end
    self.timeZoneID = timeZoneID
    self.paid = paid
    self.hourlyRate = hourlyRate
    self.rateSetByHand = rateSetByHand
    self.source = source
    self.edited = edited
    self.needsReview = needsReview
    self.meta = meta
  }

  public var millis: Millis { Millis.between(start, end) }

  /// Paid with a rate: the unrounded pay. Otherwise 0. An overrun is never paid (spec 5.3), so its
  /// amount is 0 whatever `paid` says.
  public var amount: Decimal {
    guard kind != .breakOverrun, paid, let hourlyRate else { return 0 }
    return Money.amount(hourlyRate: hourlyRate, millis: millis)
  }

  /// The local date of `start` in `timeZoneID`.
  public var localDate: LocalDate { LocalTime.date(of: start, in: timeZoneID) }

  private enum CodingKeys: String, CodingKey {
    case id, sessionID, target, kind, start, end, timeZoneID, paid, hourlyRate, rateSetByHand,
      source,
      edited, needsReview, meta
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(UUID.self, forKey: .id)
    sessionID = try c.decodeIfPresent(UUID.self, forKey: .sessionID)
    target = try c.decode(WorkTarget.self, forKey: .target)
    kind = try c.decode(Kind.self, forKey: .kind)
    start = try c.decode(Date.self, forKey: .start)
    end = try c.decode(Date.self, forKey: .end)
    timeZoneID = try c.decode(String.self, forKey: .timeZoneID)
    paid = try c.decode(Bool.self, forKey: .paid)
    hourlyRate = try decodeRate(c, forKey: .hourlyRate)
    rateSetByHand = try c.decodeIfPresent(Bool.self, forKey: .rateSetByHand) ?? false
    source = try c.decode(Source.self, forKey: .source)
    edited = try c.decode(Bool.self, forKey: .edited)
    needsReview = try c.decode(Bool.self, forKey: .needsReview)
    meta = try c.decode(RecordMeta.self, forKey: .meta)
  }

  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(id, forKey: .id)
    try c.encodeIfPresent(sessionID, forKey: .sessionID)
    try c.encode(target, forKey: .target)
    try c.encode(kind, forKey: .kind)
    try c.encode(start, forKey: .start)
    try c.encode(end, forKey: .end)
    try c.encode(timeZoneID, forKey: .timeZoneID)
    try c.encode(paid, forKey: .paid)
    try c.encodeIfPresent(hourlyRate?.description, forKey: .hourlyRate)
    try c.encode(rateSetByHand, forKey: .rateSetByHand)
    try c.encode(source, forKey: .source)
    try c.encode(edited, forKey: .edited)
    try c.encode(needsReview, forKey: .needsReview)
    try c.encode(meta, forKey: .meta)
  }
}
