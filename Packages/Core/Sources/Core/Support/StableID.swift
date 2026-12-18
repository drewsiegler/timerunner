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

  /// Total: any `index` gives the same ID every time, and it never traps. `index + 1` is packed into
  /// the low 48 bits, so indexes from 0 up to 2^48 - 2 (the milliseconds from 1970 to year 10889)
  /// each get an ID of their own. An index outside that range wraps and can repeat one of them,
  /// so callers keep their instants in range (the engine ignores actions outside 1970 to year 10000).
  /// Int64 keeps this compiling on 32-bit-Int watch ABIs. The result has version nibble 8; random IDs are version 4.
  public static func derive(from base: UUID, purpose: Purpose, index: Int64) -> UUID {
    var bytes = base.uuid
    return withUnsafeMutableBytes(of: &bytes) { raw in
      raw[6] = (raw[6] & 0x0F) | 0x80
      raw[9] ^= purpose.rawValue
      // +1 so index 0 never returns the base. The loop below reads only the low 48 bits.
      let v = UInt64(bitPattern: index) &+ 1
      for i in 0..<6 {
        raw[10 + i] ^= UInt8((v >> (8 * UInt64(5 - i))) & 0xFF)
      }
      return UUID(uuid: raw.load(as: uuid_t.self))
    }
  }
}
