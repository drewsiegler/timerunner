// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

/// The exact text that phases 2 and 3 will store and sync. A renamed key, label or raw string
/// changes what is on disk and in iCloud, and a round trip passes right through it, so each of
/// these fails until the change is a decision. The helper's encoder sorts keys and leaves slashes
/// alone, and dates are `JSONEncoder`'s default (seconds since 2001-01-01); the Store may choose
/// other options, but the key names, labels and raw strings are what these pin.
private func text<T: Encodable>(_ value: T) throws -> String {
  let encoder = JSONEncoder()
  encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
  return String(decoding: try encoder.encode(value), as: UTF8.self)
}

/// Encodes `value`, compares the exact text, and decodes that text back to the same value.
private func pin<T: Codable & Equatable>(
  _ value: T, _ expected: String, sourceLocation: SourceLocation = #_sourceLocation
) throws {
  #expect(try text(value) == expected, sourceLocation: sourceLocation)
  let decoded = try JSONDecoder().decode(T.self, from: Data(expected.utf8))
  #expect(decoded == value, sourceLocation: sourceLocation)
}

// 2026-12-16T17:00:00Z, which is 819133200 seconds after 2001-01-01.
private let t0 = iso("2026-12-16T17:00:00Z")
private let metaText =
  #"{"createdAt":819133200,"modifiedAt":819133200,"modifiedBy":"device-A"}"#
private let idA = "00000000-0000-4000-8000-00000000000A"
private let idX = "00000000-0000-4000-8000-0000000000F1"
private let standardSettingsText =
  #"{"keepGoingExtension":300,"longBreak":900,"longBreakEvery":4,"overrunAutoEnd":1800,"shortBreak":300,"work":1500}"#

@Suite struct StoredJSONTests {
  // MARK: Small values

  @Test func rawStringsOfTheEnumsAreStable() throws {
    try pin(TimerAction.StopReason.user, #""user""#)
    try pin(TimerAction.StopReason.overrunTimeout, #""overrunTimeout""#)
    try pin(TimerAction.StopReason.superseded, #""superseded""#)
    try pin(TimerAction.WalkAwayChoice.keepAsWork, #""keepAsWork""#)
    try pin(TimerAction.WalkAwayChoice.makeBreak, #""makeBreak""#)
    try pin(TimerAction.WalkAwayChoice.drop, #""drop""#)
    try pin(BreakKind.short, #""short""#)
    try pin(BreakKind.long, #""long""#)
    try pin(BreakKind.manual, #""manual""#)
    try pin(Stretch.Source.timer, #""timer""#)
    try pin(Stretch.Source.manual, #""manual""#)
    try pin(Stretch.Source.nudge, #""nudge""#)
    try pin(Stretch.Kind.work, #""work""#)
    try pin(Stretch.Kind.breakTime, #""break""#)
    try pin(Stretch.Kind.breakOverrun, #""break_overrun""#)
  }

  @Test func stretchFieldRawValuesAreStable() {
    // Phase 3 keys each field's sync stamp by these strings.
    #expect(
      Stretch.Field.allCases.map(\.rawValue) == [
        "start", "end", "jobID", "projectID", "subTaskID", "kind", "paid", "hourlyRate",
        "rateSetByHand", "timeZoneID", "source", "sessionID", "edited", "needsReview", "deletedAt",
      ])
  }

  @Test func aLocalDateAndADeviceIDAreSingleStrings() throws {
    try pin(LocalDate(year: 2026, month: 12, day: 16), #""2026-12-16""#)
    try pin(deviceA, #""device-A""#)
  }

  @Test func pomodoroSettingsKeys() throws {
    try pin(PomodoroSettings.standard, standardSettingsText)
    let custom = PomodoroSettings(
      work: 3000, shortBreak: 600, longBreak: 1200, longBreakEvery: 3, keepGoingExtension: 120,
      overrunAutoEnd: 900)
    try pin(
      custom,
      #"{"keepGoingExtension":120,"longBreak":1200,"longBreakEvery":3,"overrunAutoEnd":900,"shortBreak":600,"work":3000}"#
    )
  }

  @Test func workTargetKeys() throws {
    try pin(A, #"{"jobID":"\#(idA)"}"#)  // a missing project or sub-task is left out
    try pin(AX, #"{"jobID":"\#(idA)","projectID":"\#(idX)"}"#)
    let full = WorkTarget(jobID: jobA, projectID: projectX, subTaskID: testID(0x51))
    try pin(
      full,
      #"{"jobID":"\#(idA)","projectID":"\#(idX)","subTaskID":"00000000-0000-4000-8000-000000000051"}"#
    )
  }

  @Test func recordMetaKeys() throws {
    try pin(meta(t0), metaText)
    var deleted = RecordMeta(
      createdAt: t0, modifiedAt: t0.addingTimeInterval(60), modifiedBy: deviceB)
    try pin(
      deleted,
      #"{"createdAt":819133200,"modifiedAt":819133260,"modifiedBy":"device-B"}"#)
    deleted.deletedAt = t0.addingTimeInterval(120)
    try pin(
      deleted,
      #"{"createdAt":819133200,"deletedAt":819133320,"modifiedAt":819133260,"modifiedBy":"device-B"}"#
    )
  }

  // MARK: Timer actions

  @Test func timerActionKindLabelsAreStable() throws {
    let startText =
      #"{"start":{"sessionPomodoro":false,"settings":\#(standardSettingsText),"target":{"jobID":"\#(idA)"},"targetPomodoro":true}}"#
    try pin(
      TimerAction.Kind.start(
        target: A, targetPomodoro: true, sessionPomodoro: false, settings: .standard), startText)
    try pin(
      TimerAction.Kind.switchTarget(target: AX, targetPomodoro: false),
      #"{"switchTarget":{"target":{"jobID":"\#(idA)","projectID":"\#(idX)"},"targetPomodoro":false}}"#
    )
    try pin(TimerAction.Kind.stop(reason: .user), #"{"stop":{"reason":"user"}}"#)
    try pin(
      TimerAction.Kind.stop(reason: .overrunTimeout), #"{"stop":{"reason":"overrunTimeout"}}"#)
    try pin(TimerAction.Kind.stop(reason: .superseded), #"{"stop":{"reason":"superseded"}}"#)
    try pin(
      TimerAction.Kind.resolveWalkAway(choice: .keepAsWork),
      #"{"resolveWalkAway":{"choice":"keepAsWork"}}"#)
    try pin(
      TimerAction.Kind.resolveWalkAway(choice: .makeBreak),
      #"{"resolveWalkAway":{"choice":"makeBreak"}}"#)
    try pin(
      TimerAction.Kind.resolveWalkAway(choice: .drop), #"{"resolveWalkAway":{"choice":"drop"}}"#)
    // The kinds that carry nothing are an empty object under their name.
    let bare: [(TimerAction.Kind, String)] = [
      (.keepGoing, "keepGoing"), (.deferBreakWhileActive, "deferBreakWhileActive"),
      (.startBreak, "startBreak"), (.takeBreak, "takeBreak"), (.back, "back"), (.pause, "pause"),
      (.resume, "resume"), (.markIdle, "markIdle"), (.markReturned, "markReturned"),
      (.flagNeedsReview, "flagNeedsReview"),
    ]
    for (kind, name) in bare {
      try pin(kind, #"{"\#(name)":{}}"#)
    }
  }

  @Test func aTimerActionIsOneObjectWithTheKindInside() throws {
    let action = TimerAction(
      id: testID(1), sessionID: testID(0x900), effectiveAt: t0,
      recordedAt: t0.addingTimeInterval(5), deviceID: deviceA, timeZoneID: la, kind: .back)
    try pin(
      action,
      #"{"deviceID":"device-A","effectiveAt":819133200,"id":"00000000-0000-4000-8000-000000000001","kind":{"back":{}},"recordedAt":819133205,"sessionID":"00000000-0000-4000-8000-000000000900","timeZoneID":"America/Los_Angeles"}"#
    )
  }

  // MARK: Records

  @Test func sessionKeys() throws {
    var session = Session(
      id: testID(0x900), startedAt: t0, endedAt: nil, timeZoneID: la, pomodorosCompleted: 3,
      meta: meta(t0))
    let open =
      #"{"id":"00000000-0000-4000-8000-000000000900","meta":\#(metaText),"pomodorosCompleted":3,"startedAt":819133200,"timeZoneID":"America/Los_Angeles"}"#
    try pin(session, open)  // a session still running has no end
    session.endedAt = t0.addingTimeInterval(3_600)
    try pin(
      session,
      #"{"endedAt":819136800,"id":"00000000-0000-4000-8000-000000000900","meta":\#(metaText),"pomodorosCompleted":3,"startedAt":819133200,"timeZoneID":"America/Los_Angeles"}"#
    )
  }

  @Test func jobProjectAndSubTaskKeys() throws {
    var job = Job(
      id: jobA, name: "Acme", colorName: "blue", symbolName: "briefcase", breaksPaid: true,
      pomodoroByDefault: false, archivedAt: nil, meta: meta(t0))
    try pin(
      job,
      #"{"breaksPaid":true,"colorName":"blue","id":"\#(idA)","meta":\#(metaText),"name":"Acme","pomodoroByDefault":false,"symbolName":"briefcase"}"#
    )
    job.archivedAt = t0.addingTimeInterval(3_600)
    try pin(
      job,
      #"{"archivedAt":819136800,"breaksPaid":true,"colorName":"blue","id":"\#(idA)","meta":\#(metaText),"name":"Acme","pomodoroByDefault":false,"symbolName":"briefcase"}"#
    )

    var project = Project(
      id: projectX, jobID: jobA, name: "Site", archivedAt: nil, meta: meta(t0))
    try pin(
      project,
      #"{"id":"\#(idX)","jobID":"\#(idA)","meta":\#(metaText),"name":"Site"}"#)
    project.archivedAt = t0.addingTimeInterval(3_600)
    try pin(
      project,
      #"{"archivedAt":819136800,"id":"\#(idX)","jobID":"\#(idA)","meta":\#(metaText),"name":"Site"}"#
    )

    var subTask = SubTask(
      id: testID(0x51), jobID: jobA, projectID: nil, name: "Draft", todoistTaskID: nil,
      archivedAt: nil, lastUsedAt: nil, meta: meta(t0))
    let bare =
      #"{"id":"00000000-0000-4000-8000-000000000051","jobID":"\#(idA)","meta":\#(metaText),"name":"Draft"}"#
    try pin(subTask, bare)
    subTask.projectID = projectX
    subTask.todoistTaskID = "8675309"
    subTask.archivedAt = t0.addingTimeInterval(3_600)
    subTask.lastUsedAt = t0.addingTimeInterval(60)
    try pin(
      subTask,
      #"{"archivedAt":819136800,"id":"00000000-0000-4000-8000-000000000051","jobID":"\#(idA)","lastUsedAt":819133260,"meta":\#(metaText),"name":"Draft","projectID":"\#(idX)","todoistTaskID":"8675309"}"#
    )
  }

  @Test func stretchKeys() throws {
    var s = Stretch(
      id: testID(1), sessionID: nil, target: AX, kind: .work, start: t0,
      end: t0.addingTimeInterval(1_500), timeZoneID: la, paid: true, hourlyRate: 40,
      source: .manual, edited: true, needsReview: false, meta: meta(t0), rateSetByHand: true)
    try pin(
      s,
      #"{"edited":true,"end":819134700,"hourlyRate":"40","id":"00000000-0000-4000-8000-000000000001","kind":"work","meta":\#(metaText),"needsReview":false,"paid":true,"rateSetByHand":true,"source":"manual","start":819133200,"target":{"jobID":"\#(idA)","projectID":"\#(idX)"},"timeZoneID":"America/Los_Angeles"}"#
    )
    // An unpaid stretch with no rate, from a timer session.
    s.sessionID = testID(0x900)
    s.kind = .breakTime
    s.paid = false
    s.hourlyRate = nil
    s.rateSetByHand = false
    s.source = .timer
    try pin(
      s,
      #"{"edited":true,"end":819134700,"id":"00000000-0000-4000-8000-000000000001","kind":"break","meta":\#(metaText),"needsReview":false,"paid":false,"rateSetByHand":false,"sessionID":"00000000-0000-4000-8000-000000000900","source":"timer","start":819133200,"target":{"jobID":"\#(idA)","projectID":"\#(idX)"},"timeZoneID":"America/Los_Angeles"}"#
    )
  }

  // MARK: Rate periods

  @Test func aRatePeriodNamesItsOwnerByKindAndID() throws {
    let job = RatePeriod(
      id: testID(0x77), owner: .job(jobA), effectiveFrom: t0, hourlyRate: 40, meta: meta(t0))
    try pin(
      job,
      #"{"effectiveFrom":819133200,"hourlyRate":"40","id":"00000000-0000-4000-8000-000000000077","meta":\#(metaText),"owner":{"id":"\#(idA)","kind":"job"}}"#
    )
    // From the beginning, with no rate: a project's "no override".
    let project = RatePeriod(
      id: testID(0x78), owner: .project(projectX), effectiveFrom: nil, hourlyRate: nil,
      meta: meta(t0))
    try pin(
      project,
      #"{"id":"00000000-0000-4000-8000-000000000078","meta":\#(metaText),"owner":{"id":"\#(idX)","kind":"project"}}"#
    )
  }

  @Test func anOwnerIsKindPlusID() throws {
    try pin(RatePeriod.Owner.job(jobA), #"{"id":"\#(idA)","kind":"job"}"#)
    try pin(RatePeriod.Owner.project(projectX), #"{"id":"\#(idX)","kind":"project"}"#)
  }

  @Test func anOwnerOfAnUnknownKindDoesNotDecode() {
    // The kind is read as a plain string, so one we don't know is corrupt data, not a new case.
    let team = Data(#"{"id":"\#(idA)","kind":"team"}"#.utf8)
    #expect {
      try JSONDecoder().decode(RatePeriod.Owner.self, from: team)
    } throws: { error in
      if case DecodingError.dataCorrupted = error { return true }
      return false
    }
    let noID = Data(#"{"kind":"job"}"#.utf8)
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(RatePeriod.Owner.self, from: noID)
    }
  }

  // MARK: Breaks-paid periods

  @Test func aBreaksPaidPeriodNamesItsJobAndSetting() throws {
    let paid = BreaksPaidPeriod(
      id: testID(0x79), jobID: jobA, effectiveFrom: t0, breaksPaid: true, meta: meta(t0))
    try pin(
      paid,
      #"{"breaksPaid":true,"effectiveFrom":819133200,"id":"00000000-0000-4000-8000-000000000079","jobID":"\#(idA)","meta":\#(metaText)}"#
    )
    // From the beginning, and not paid: the key for the start is left out.
    let unpaid = BreaksPaidPeriod(
      id: testID(0x7A), jobID: jobA, effectiveFrom: nil, breaksPaid: false, meta: meta(t0))
    try pin(
      unpaid,
      #"{"breaksPaid":false,"id":"00000000-0000-4000-8000-00000000007A","jobID":"\#(idA)","meta":\#(metaText)}"#
    )
  }
}
