// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// An hourly rate that applies from `effectiveFrom` until the next period for the same owner.
public struct RatePeriod: Identifiable, Hashable, Sendable, Codable {
  public enum Owner: Hashable, Sendable, Codable {
    case job(UUID)
    case project(UUID)

    // Stored as `{"id":"<uuid>","kind":"job"}` (or `"project"`), not as the synthesized
    // `{"job":{"_0":"<uuid>"}}`. The text is part of the stored format, so a later refactor of
    // the cases can't change it, and a database can keep the kind and the ID in two columns.
    private enum CodingKeys: String, CodingKey { case kind, id }

    private enum Kind: String, Codable { case job, project }

    public init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      let id = try container.decode(UUID.self, forKey: .id)
      switch try container.decode(Kind.self, forKey: .kind) {
      case .job: self = .job(id)
      case .project: self = .project(id)
      }
    }

    public func encode(to encoder: Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      switch self {
      case .job(let id):
        try container.encode(Kind.job, forKey: .kind)
        try container.encode(id, forKey: .id)
      case .project(let id):
        try container.encode(Kind.project, forKey: .kind)
        try container.encode(id, forKey: .id)
      }
    }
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
