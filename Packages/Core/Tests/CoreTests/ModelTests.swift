// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

@Suite struct ModelTests {
  @Test func stretchDurationAmountAndLocalDate() {
    let s = stretch(
      testID(1), A, .work, from: "2026-12-16T21:00:00Z", to: "2026-12-16T21:25:00Z", rate: 40,
      paid: true)
    #expect(s.millis == 1_500_000)
    #expect(Money.csvString(s.amount) == "16.67")
    #expect(s.localDate.description == "2026-12-16")
    var unpaid = s
    unpaid.paid = false
    #expect(unpaid.amount == 0)
  }

  @Test func ratesEncodeAsExactStrings() throws {
    let s = stretch(
      testID(1), A, .work, from: "2026-12-16T21:00:00Z", to: "2026-12-16T21:25:00Z",
      rate: Decimal(string: "33.333333"), paid: true)
    let data = try JSONEncoder().encode(s)
    #expect(String(decoding: data, as: UTF8.self).contains("\"hourlyRate\":\"33.333333\""))
    #expect(try JSONDecoder().decode(Stretch.self, from: data) == s)
  }

  @Test func timerActionJSONIsStable() throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    #expect(
      String(decoding: try encoder.encode(TimerAction.Kind.stop(reason: .user)), as: UTF8.self)
        == #"{"stop":{"reason":"user"}}"#)
    #expect(
      String(decoding: try encoder.encode(TimerAction.Kind.keepGoing), as: UTF8.self)
        == #"{"keepGoing":{}}"#)
    let all: [TimerAction.Kind] = [
      .start(target: AX, targetPomodoro: true, sessionPomodoro: false, settings: .standard),
      .switchTarget(target: B, targetPomodoro: false), .keepGoing, .deferBreakWhileActive,
      .startBreak,
      .takeBreak, .back, .pause, .resume, .stop(reason: .superseded), .markIdle, .markReturned,
      .resolveWalkAway(choice: .makeBreak), .flagNeedsReview,
    ]
    for kind in all {
      #expect(try JSONDecoder().decode(TimerAction.Kind.self, from: encoder.encode(kind)) == kind)
    }
  }

  @Test func recordMetaTracksDeletion() {
    var m = RecordMeta.new(at: iso("2026-12-16T21:00:00Z"), by: deviceA)
    #expect(!m.isDeleted)
    m.deletedAt = iso("2026-12-16T22:00:00Z")
    #expect(m.isDeleted)
  }
}
