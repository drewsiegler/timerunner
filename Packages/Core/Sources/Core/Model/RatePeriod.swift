// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// An hourly rate that applies from `effectiveFrom` until the next period for the same owner.
public struct RatePeriod: Identifiable, Hashable, Sendable, Codable {
  public enum Owner: Hashable, Sendable, Codable {
    case job(UUID)
    case project(UUID)
  }

  public var id: UUID
  public var owner: Owner
  /// nil = from the beginning.
  public var effectiveFrom: Date?
  /// Job: nil = unpaid. Project: nil = no override.
  public var hourlyRate: Decimal?
  public var meta: RecordMeta

  public init(id: UUID, owner: Owner, effectiveFrom: Date?, hourlyRate: Decimal?, meta: RecordMeta)
  {
    self.id = id
    self.owner = owner
    self.effectiveFrom = effectiveFrom
    self.hourlyRate = hourlyRate
    self.meta = meta
  }

  private enum CodingKeys: String, CodingKey {
    case id, owner, effectiveFrom, hourlyRate, meta
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(UUID.self, forKey: .id)
    owner = try c.decode(Owner.self, forKey: .owner)
    effectiveFrom = try c.decodeIfPresent(Date.self, forKey: .effectiveFrom)
    hourlyRate = try decodeRate(c, forKey: .hourlyRate)
    meta = try c.decode(RecordMeta.self, forKey: .meta)
  }

  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(id, forKey: .id)
    try c.encode(owner, forKey: .owner)
    try c.encodeIfPresent(effectiveFrom, forKey: .effectiveFrom)
    try c.encodeIfPresent(hourlyRate?.description, forKey: .hourlyRate)
    try c.encode(meta, forKey: .meta)
  }
}

/// Decodes a rate written as a JSON string, so it never passes through `Double`.
func decodeRate<K: CodingKey>(_ c: KeyedDecodingContainer<K>, forKey key: K) throws -> Decimal? {
  guard let text = try c.decodeIfPresent(String.self, forKey: key) else { return nil }
  guard let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else {
    throw DecodingError.dataCorruptedError(
      forKey: key, in: c, debugDescription: "Invalid decimal rate: \(text)")
  }
  return value
}
