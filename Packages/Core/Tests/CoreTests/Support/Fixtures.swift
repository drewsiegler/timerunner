// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Synchronization

/// Shared test fixtures. Globals here must be `Sendable` (Swift 6 strict concurrency).

let la = "America/Los_Angeles"

/// Parses an ISO 8601 instant, with or without fractional seconds. Tests only.
func iso(_ s: String) -> Date {
  let plain = Date.ISO8601FormatStyle()
  let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
  if let d = try? fractional.parse(s) { return d }
  return try! plain.parse(s)
}

func testID(_ n: Int) -> UUID {
  let hex = String(n, radix: 16, uppercase: true)
  let padded = String(repeating: "0", count: max(0, 12 - hex.count)) + hex
  return UUID(uuidString: "00000000-0000-4000-8000-" + padded)
    ?? UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
}

let deviceA = DeviceID(rawValue: "device-A")
let deviceB = DeviceID(rawValue: "device-B")
let jobA = testID(0xA)
let jobB = testID(0xB)
let projectX = testID(0xF1)

// The three targets most tests use: `A` is job A, `AX` is job A with project X, `B` is job B. The
// short capitalised names are deliberate (they read like the spec's "Job A" and "Job B"), so the
// lint rule that asks for lowerCamelCase is switched off for these three.
// swift-format-ignore: AlwaysUseLowerCamelCase
let A = WorkTarget(jobID: jobA)
// swift-format-ignore: AlwaysUseLowerCamelCase
let AX = WorkTarget(jobID: jobA, projectID: projectX)
// swift-format-ignore: AlwaysUseLowerCamelCase
let B = WorkTarget(jobID: jobB)

func meta(_ at: Date, by: DeviceID = deviceA) -> RecordMeta { RecordMeta.new(at: at, by: by) }

func stretch(
  _ id: UUID, _ target: WorkTarget, _ kind: Stretch.Kind, from: String, to: String,
  rate: Decimal?, paid: Bool, zone: String = la
) -> Stretch {
  Stretch(
    id: id, sessionID: nil, target: target, kind: kind, start: iso(from), end: iso(to),
    timeZoneID: zone, paid: paid, hourlyRate: rate, source: .timer, edited: false,
    needsReview: false, meta: meta(iso(from)), rateSetByHand: false)
}

/// A session that started at `start`, in the zone it was recorded in. It has no end: only the start
/// and the Pomodoro count matter to the code that reads sessions so far. Tests only.
func session(
  _ id: UUID, start: String, pomodoros: Int, zone: String = la, deleted: Bool = false
) -> Session {
  var recordMeta = meta(iso(start))
  if deleted { recordMeta.deletedAt = iso(start).addingTimeInterval(3_600) }
  return Session(
    id: id, startedAt: iso(start), endedAt: nil, timeZoneID: zone, pomodorosCompleted: pomodoros,
    meta: recordMeta)
}

/// An ID generator that hands out `testID(first)`, `testID(first + 1)`, ... Safe to share across threads.
func sequentialIDs(from first: Int) -> @Sendable () -> UUID {
  let next = Mutex(first)
  return {
    next.withLock { n in
      defer { n += 1 }
      return testID(n)
    }
  }
}

/// A break-pay history in which each of `jobs` pays for breaks from the beginning, and every other
/// job does not.
func breaksPaidBook(paid jobs: UUID...) -> BreaksPaidBook {
  BreaksPaidBook(
    jobs.enumerated().map { index, job in
      BreaksPaidPeriod(
        id: testID(0xB000 + index), jobID: job, effectiveFrom: nil, breaksPaid: true,
        meta: meta(iso("2026-01-01T00:00:00Z")))
    })
}
