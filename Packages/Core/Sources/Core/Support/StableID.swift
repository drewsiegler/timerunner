// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// Deterministic IDs derived from a base UUID, so two devices that derive the same
/// thing get the same ID and sync never duplicates it.
public enum StableID {
  public enum Purpose: UInt8, Sendable {
    case segment = 1
    case syntheticAction = 2
  }

  /// `index` must satisfy `0 <= index < 2^48 - 1`: `index + 1` is packed into 48 bits, so it must fit.
  /// Int64 keeps this compiling on 32-bit-Int watch ABIs. The result has version nibble 8; random IDs are version 4.
  public static func derive(from base: UUID, purpose: Purpose, index: Int64) -> UUID {
    precondition(0 <= index && index < (1 << 48) - 1, "index out of range")
    var bytes = base.uuid
    return withUnsafeMutableBytes(of: &bytes) { raw in
      raw[6] = (raw[6] & 0x0F) | 0x80
      raw[9] ^= purpose.rawValue
      let v = UInt64(index) + 1  // +1 so index 0 never returns the base
      for i in 0..<6 {
        raw[10 + i] ^= UInt8((v >> (8 * UInt64(5 - i))) & 0xFF)
      }
      return UUID(uuid: raw.load(as: uuid_t.self))
    }
  }
}
