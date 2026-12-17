// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// Shared test fixtures. Globals here must be `Sendable` (Swift 6 strict concurrency).

let la = "America/Los_Angeles"

/// Parses an ISO 8601 instant, with or without fractional seconds. Tests only.
func iso(_ s: String) -> Date {
  let plain = Date.ISO8601FormatStyle()
  let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
  if let d = try? fractional.parse(s) { return d }
  return try! plain.parse(s)
}
