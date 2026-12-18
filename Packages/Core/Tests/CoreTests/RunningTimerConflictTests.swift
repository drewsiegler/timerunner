// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Core
import Foundation
import Testing

@Suite struct RunningTimerConflictTests {
  private let sessionA = testID(0xA1)
  private let sessionB = testID(0xB1)
  private let day = iso("2026-12-16T17:00:00Z")  // 09:00 in Los Angeles
  private let resolver = deviceB

  /// `minutes` after 09:00.
  private func at(_ minutes: Double) -> Date { day.addingTimeInterval(minutes * 60) }

  /// 10:10, when the devices met and the conflict was resolved.
  private var now: Date { at(70) }

  private func summary(_ session: UUID, from start: Double, to end: Double? = nil) -> SessionSummary
  {
    SessionSummary(sessionID: session, startedAt: at(start), endedAt: end.map { at($0) })
  }

  /// A saved stretch on job A that the timer made in `session`, from minute `from` to minute `to`.
  private func saved(
    _ n: Int, _ session: UUID?, _ from: Double, _ to: Double, _ kind: Stretch.Kind = .work
  ) -> Stretch {
    Stretch(
      id: testID(n), sessionID: session, target: A, kind: kind, start: at(from), end: at(to),
      timeZoneID: la, paid: kind == .work, hourlyRate: 40, source: .timer, edited: false,
      needsReview: false, meta: meta(at(to)), rateSetByHand: false)
  }

  private func resolve(
    _ a: SessionSummary, _ b: SessionSummary, _ stretches: [Stretch] = [], zone: String = la,
    by device: DeviceID? = nil, at time: Date? = nil
  ) -> RunningTimerResolution? {
    RunningTimerConflict.resolve(
      a, b, stretches: stretches, device: device ?? resolver, timeZoneID: zone, now: time ?? now)
  }

  /// A stretch as a resolution leaves it: changed, and touched at `now` by the resolving device.
  private func updated(_ stretch: Stretch, _ change: (inout Stretch) -> Void) -> Stretch {
    var result = stretch
    change(&result)
    result.meta.touch(at: now, by: resolver)
    return result
  }

  /// Puts each updated stretch where its original was.
  private func applying(_ updates: [Stretch], to stretches: [Stretch]) -> [Stretch] {
    let byID = Dictionary(updates.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    return stretches.map { byID[$0.id] ?? $0 }
  }

  // MARK: Who wins and what changes

  @Test func laterStartWins() throws {
    // A ran from 09:00 to 10:00. B started at 09:30, so A is cut there.
    let a1 = saved(0x101, sessionA, 0, 25)
    let a2 = saved(0x102, sessionA, 25, 30, .breakTime)
    let a3 = saved(0x103, sessionA, 30, 55)
    let a4 = saved(0x104, sessionA, 55, 60, .breakTime)
    let b1 = saved(0x201, sessionB, 30, 50)
    let b2 = saved(0x202, sessionB, 50, 70)
    let resolution = try #require(
      resolve(
        summary(sessionA, from: 0, to: 60), summary(sessionB, from: 30), [a1, a2, a3, a4, b1, b2]))
    #expect(resolution.winner == sessionB)
    #expect(resolution.loser == sessionA)
    #expect(resolution.cut == at(30))
    #expect(
      resolution.stretchUpdates == [
        updated(a2) { $0.needsReview = true },  // ends exactly at the cut: flagged
        updated(a3) {  // starts at the cut: tombstoned
          $0.meta.deletedAt = now
          $0.needsReview = true
        },
        updated(b1) { $0.needsReview = true },  // the winner's first stretch: flagged
        updated(a4) {  // starts after the cut: tombstoned
          $0.meta.deletedAt = now
          $0.needsReview = true
        },
      ])  // a1 ends before the cut and b2 is not the winner's first: untouched

    // The same conflict with another A: its second stretch ran from 09:20 to 09:45, across B's start.
    // It is not deleted. It ends at the cut and is flagged.
    let c1 = saved(0x111, sessionA, 0, 20)
    let c2 = saved(0x112, sessionA, 20, 45)
    let spanning = try #require(
      resolve(summary(sessionA, from: 0, to: 45), summary(sessionB, from: 30), [c1, c2, b1]))
    #expect(spanning.winner == sessionB)
    #expect(spanning.cut == at(30))
    #expect(
      spanning.stretchUpdates == [
        updated(c2) {
          $0.end = at(30)
          $0.needsReview = true
        },
        updated(b1) { $0.needsReview = true },
      ])
  }

  @Test func aTimerStillRunningIsCutToo() throws {
    let a1 = saved(0x101, sessionA, 0, 25)
    let a2 = saved(0x103, sessionA, 30, 55)
    let resolution = try #require(
      resolve(summary(sessionA, from: 0), summary(sessionB, from: 30), [a1, a2]))
    #expect(resolution.loser == sessionA)
    #expect(resolution.stretchUpdates.map(\.id) == [a2.id])
  }

  @Test func orderDoesNotMatter() {
    let stretches = [saved(0x103, sessionA, 30, 55), saved(0x201, sessionB, 30, 50)]
    let a = summary(sessionA, from: 0)
    let b = summary(sessionB, from: 30)
    #expect(resolve(a, b, stretches) != nil)
    #expect(resolve(a, b, stretches) == resolve(b, a, stretches))
    let low = summary(testID(0x11), from: 30)  // the same start: the ID breaks the tie
    let high = summary(testID(0x22), from: 30)
    #expect(resolve(low, high, stretches) != nil)
    #expect(resolve(low, high, stretches) == resolve(high, low, stretches))
  }

  @Test func noOverlapNoResolution() {
    let earlier = summary(sessionA, from: 0, to: 20)
    let later = summary(sessionB, from: 30)
    #expect(resolve(earlier, later) == nil)
    #expect(resolve(later, earlier) == nil)
  }

  @Test func anEndExactlyAtTheOtherStartIsNotAnOverlap() {
    let later = summary(sessionB, from: 30)
    let touching = summary(sessionA, from: 0, to: 30)
    #expect(resolve(touching, later) == nil)
    #expect(resolve(later, touching) == nil)
    let overlapping = SessionSummary(
      sessionID: sessionA, startedAt: at(0), endedAt: at(30).addingTimeInterval(0.001))
    #expect(resolve(overlapping, later) != nil)  // one millisecond over is an overlap
  }

  @Test func sameStartGreaterIDWins() throws {
    let low = summary(testID(0x11), from: 30)
    let high = summary(testID(0x22), from: 30)
    for (x, y) in [(low, high), (high, low)] {
      let resolution = try #require(resolve(x, y))
      #expect(resolution.winner == high.sessionID)
      #expect(resolution.loser == low.sessionID)
      #expect(resolution.cut == at(30))
      #expect(resolution.actions.map(\.sessionID) == [low.sessionID, high.sessionID])
    }
  }

  @Test func theSameSessionOnBothSidesIsNotAConflict() {
    // Two devices' copies of one session, caught at different moments.
    #expect(resolve(summary(sessionA, from: 0), summary(sessionA, from: 0)) == nil)
    #expect(resolve(summary(sessionA, from: 0), summary(sessionA, from: 0, to: 60)) == nil)
  }

  // MARK: The synthetic actions

  @Test func theTwoActionsAreSyntheticAndStable() throws {
    let resolution = try #require(
      resolve(summary(sessionA, from: 0), summary(sessionB, from: 30), zone: ny))
    #expect(
      resolution.actions == [
        TimerAction(
          id: StableID.derive(from: sessionA, purpose: .syntheticAction, index: 1),
          sessionID: sessionA, effectiveAt: at(30), recordedAt: now, deviceID: resolver,
          timeZoneID: ny, kind: .stop(reason: .superseded)),
        TimerAction(
          id: StableID.derive(from: sessionB, purpose: .syntheticAction, index: 2),
          sessionID: sessionB, effectiveAt: at(30), recordedAt: now, deviceID: resolver,
          timeZoneID: ny, kind: .flagNeedsReview),
      ])
    // Another device, later, in another zone: the same IDs, so the two copies merge into one.
    let again = try #require(
      resolve(
        summary(sessionA, from: 0), summary(sessionB, from: 30), zone: la, by: deviceA, at: at(95)))
    #expect(again.actions.map(\.id) == resolution.actions.map(\.id))
  }

  // MARK: The saved stretches

  @Test func onlyStretchesThatReallyChangeComeBack() throws {
    var flaggedAtTheCut = saved(0x102, sessionA, 25, 30, .breakTime)
    flaggedAtTheCut.needsReview = true  // ends at the cut, already flagged
    var deletedAfter = saved(0x103, sessionA, 30, 55)
    deletedAfter.meta.deletedAt = at(65)  // already tombstoned
    let noSession = saved(0x105, nil, 28, 40)  // a manual stretch: never touched
    let otherSession = saved(0x106, testID(0xC1), 28, 40)  // a third session: never touched
    var deletedFirst = saved(0x200, sessionB, 30, 32)
    deletedFirst.meta.deletedAt = at(33)  // deleted, so not the winner's earliest live stretch
    var flaggedFirst = saved(0x201, sessionB, 32, 50)
    flaggedFirst.needsReview = true  // the earliest live one, already flagged
    let second = saved(0x202, sessionB, 50, 70)
    let a = summary(sessionA, from: 0, to: 60)
    let b = summary(sessionB, from: 30)

    let settled = [
      flaggedAtTheCut, deletedAfter, noSession, otherSession, deletedFirst, flaggedFirst, second,
    ]
    #expect(try #require(resolve(a, b, settled)).stretchUpdates.isEmpty)

    // The earliest live stretch gets the flag, whatever deleted ones come before it.
    let unflaggedFirst = saved(0x201, sessionB, 32, 50)
    let fresh = settled.map { $0.id == flaggedFirst.id ? unflaggedFirst : $0 }
    #expect(
      try #require(resolve(a, b, fresh)).stretchUpdates == [
        updated(unflaggedFirst) { $0.needsReview = true }
      ])
  }

  @Test func resolvingAgainChangesNothingMore() throws {
    let b1 = saved(0x201, sessionB, 30, 50)
    let lists = [
      [
        saved(0x101, sessionA, 0, 25), saved(0x102, sessionA, 25, 30, .breakTime),
        saved(0x103, sessionA, 30, 55), b1,
      ],
      [saved(0x111, sessionA, 0, 20), saved(0x112, sessionA, 20, 45), b1],
    ]
    for list in lists {
      let a = summary(sessionA, from: 0, to: 60)
      let b = summary(sessionB, from: 30)
      let first = try #require(resolve(a, b, list))
      #expect(!first.stretchUpdates.isEmpty)
      let after = applying(first.stretchUpdates, to: list)
      let second = try #require(resolve(a, b, after, at: at(120)))
      #expect(second.stretchUpdates.isEmpty)
      #expect(second.actions.map(\.id) == first.actions.map(\.id))
    }
  }

  // MARK: The engine takes the resolution

  @Test func engineAppliesTheResolution() throws {
    func action(
      _ n: Int, _ session: UUID, _ device: DeviceID, _ minute: Double, _ kind: TimerAction.Kind
    ) -> TimerAction {
      TimerAction(
        id: testID(n), sessionID: session, effectiveAt: at(minute), recordedAt: at(minute),
        deviceID: device, timeZoneID: la, kind: kind)
    }
    // A started at 09:00, took its break, came back at 09:30 and stopped at 10:00.
    let logA = [
      action(1, sessionA, deviceA, 0, start(A)), action(2, sessionA, deviceA, 30, .back),
      action(3, sessionA, deviceA, 60, stopped),
    ]
    // B started at 09:30 and switched to another project at 09:40.
    let bProject = WorkTarget(jobID: jobB, projectID: projectX)
    let logB = [
      action(11, sessionB, deviceB, 30, start(B)),
      action(12, sessionB, deviceB, 40, switchTo(bProject)),
    ]
    let resolution = try #require(
      resolve(summary(sessionA, from: 0, to: 60), summary(sessionB, from: 30)))
    let forA = resolution.actions.filter { $0.sessionID == sessionA }
    let forB = resolution.actions.filter { $0.sessionID == sessionB }
    let later = at(75)

    let beforeA = TimerEngine.snapshot(actions: logA, now: later)
    #expect(beforeA.segments.map(\.start) == [at(0), at(25), at(30), at(55)])
    #expect(beforeA.endedAt == at(60))
    #expect(beforeA.segments.map(\.needsReview) == [false, false, false, false])

    let afterA = TimerEngine.snapshot(actions: logA + forA, now: later)
    #expect(afterA.phase == .ended)
    #expect(afterA.endedAt == at(30))
    #expect(afterA.segments.map(\.start) == [at(0), at(25)])
    #expect(afterA.segments.map(\.end) == [at(25), at(30)])
    #expect(afterA.segments.map(\.kind) == [.work, .breakTime])
    #expect(afterA.segments.map(\.needsReview) == [false, true])  // the last segment is flagged

    let beforeB = TimerEngine.snapshot(actions: logB, now: later)
    let afterB = TimerEngine.snapshot(actions: logB + forB, now: later)
    #expect(beforeB.segments.map(\.needsReview) == [false, false])
    #expect(afterB.segments.map(\.needsReview) == [true, false])  // its first segment is flagged
    #expect(afterB.segments.map(\.start) == beforeB.segments.map(\.start))  // and nothing is split
    #expect(afterB.segments.map(\.end) == beforeB.segments.map(\.end))
    #expect(afterB.lastEffectiveAt == beforeB.lastEffectiveAt)
  }
}

/// R23 and R24: what the engine does with the actions a resolution creates.
@Suite struct ConflictEngineRulesTests {
  private let superseded = TimerAction.Kind.stop(reason: .superseded)

  private func flags(_ snapshot: TimerSnapshot) -> [Bool] { snapshot.segments.map(\.needsReview) }

  /// The snapshot with every segment's flag cleared, to compare everything else.
  private func unflagged(_ snapshot: TimerSnapshot) -> TimerSnapshot {
    var result = snapshot
    result.segments = snapshot.segments.map {
      var segment = $0
      segment.needsReview = false
      return segment
    }
    return result
  }

  // MARK: R23

  @Test func aSupersededStopFlagsTheSegmentItCloses() {
    let sc = Scenario(steps: [step(0, start(A)), step(10, switchTo(AX)), step(20, superseded)])
    let s = sc.snapshot(at: 21)
    #expect(s.phase == .ended)
    #expect(sc.segs(s) == [Seg(0, 10, w, "A"), Seg(10, 20, w, "AX")])
    #expect(flags(s) == [false, true])
  }

  @Test func aSupersededStopFlagsTheLastSegmentWhenTheOneItClosesHasNoLength() {
    // The break ends at 30, so the overrun begins there. The stop drops that empty overrun.
    let sc = Scenario(steps: [step(0, start(A)), step(30, superseded)])
    let s = sc.snapshot(at: 31)
    #expect(s.phase == .ended)
    #expect(sc.segs(s) == [Seg(0, 25, w, "A"), Seg(25, 30, b, "A")])
    #expect(flags(s) == [false, true])
    // A switch at the same instant opens a segment that the stop then drops.
    let switched = Scenario(steps: [
      step(0, start(A)), step(10, switchTo(AX)), step(10, superseded),
    ])
    let t = switched.snapshot(at: 11)
    #expect(switched.segs(t) == [Seg(0, 10, w, "A")])
    #expect(flags(t) == [true])
  }

  @Test func aSupersededStopOnAPausedSessionFlagsOnlyASegmentThatEndsAtTheCut() {
    let before = Scenario(steps: [step(0, start(A)), step(10, .pause), step(20, superseded)])
    let s = before.snapshot(at: 21)
    #expect(s.phase == .ended)
    #expect(before.segs(s) == [Seg(0, 10, w, "A")])
    #expect(flags(s) == [false])  // the session was not running at the cut
    let atTheCut = Scenario(steps: [step(0, start(A)), step(10, .pause), step(10, superseded)])
    #expect(flags(atTheCut.snapshot(at: 11)) == [true])
  }

  @Test func aSupersededStopOtherwiseBehavesLikeAUserStop() {
    let cases: [(String, [Step], Double)] = [
      ("work", [step(0, start(A))], 10),
      ("a switch", [step(0, start(A)), step(10, switchTo(AX))], 20),
      ("a chime break", [step(0, start(A))], 27),
      ("an overrun", [step(0, start(A))], 33),
      ("after the overrun timed out", [step(0, start(A))], 100),
      ("a pause", [step(0, start(A)), step(10, .pause)], 20),
      ("a pending switch", [step(0, start(A)), step(27, switchTo(B))], 28),
      ("a walk-away range", [step(0, start(B)), step(20, .markIdle, recordedAt: 30)], 50),
    ]
    for (name, steps, stopAt) in cases {
      let user = Scenario(steps: steps + [step(stopAt, stopped)]).snapshot(at: 120)
      let cut = Scenario(steps: steps + [step(stopAt, superseded)]).snapshot(at: 120)
      #expect(unflagged(cut) == unflagged(user), "\(name)")
      #expect(cut.phase == .ended, "\(name)")
    }
  }

  // MARK: R24

  @Test func aFlagMarksTheSegmentThatContainsItAndSplitsNothing() {
    let steps = [step(0, start(B)), step(20, switchTo(AX))]
    let plain = Scenario(steps: steps).snapshot(at: 30)
    let flagged = Scenario(steps: steps + [step(10, .flagNeedsReview, recordedAt: 25)]).snapshot(
      at: 30)
    #expect(flags(plain) == [false, false])
    #expect(flags(flagged) == [true, false])  // the segment closed at 20 and kept its flag
    #expect(unflagged(flagged) == plain)  // the same boundaries, IDs and settling
  }

  @Test func aFlagAtASegmentBoundaryMarksTheSegmentThatStartsThere() {
    let sc = Scenario(steps: [
      step(0, start(B)), step(20, switchTo(AX)), step(20, .flagNeedsReview, recordedAt: 25),
    ])
    let s = sc.snapshot(at: 30)
    #expect(sc.segs(s) == [Seg(0, 20, w, "B"), Seg(20, nil, w, "AX")])
    #expect(flags(s) == [false, true])
  }

  @Test func aFlagRecordedBeforeTheStartItFlagsStillMarksTheFirstSegment() {
    // Two devices' clocks disagree, so the flag's `recordedAt` is earlier than the start's. At the
    // same instant the flag goes after the action that opens the segment, whatever the clocks say.
    let sc = Scenario(steps: [
      step(0, start(B), recordedAt: 5), step(0, .flagNeedsReview, recordedAt: 2),
    ])
    let s = sc.snapshot(at: 10)
    #expect(sc.segs(s) == [Seg(0, nil, w, "B")])
    #expect(flags(s) == [true])

    // The same at a switch: the flag marks the segment that starts there, not the one that ends.
    let atASwitch = Scenario(steps: [
      step(0, start(B)), step(20, switchTo(AX), recordedAt: 21),
      step(20, .flagNeedsReview, recordedAt: 19),
    ])
    #expect(flags(atASwitch.snapshot(at: 30)) == [false, true])
  }

  @Test func aFlagWithNoSegmentToMarkIsIgnored() {
    let beforeTheStart = Scenario(steps: [
      step(0, start(B)), step(-10, .flagNeedsReview, recordedAt: 5),
    ])
    #expect(flags(beforeTheStart.snapshot(at: 10)) == [false])
    let whilePaused = Scenario(steps: [
      step(0, start(B)), step(10, .pause), step(15, .flagNeedsReview, recordedAt: 16),
      step(20, .resume),
    ])
    #expect(flags(whilePaused.snapshot(at: 30)) == [false, false])
    let afterTheEnd = Scenario(steps: [
      step(0, start(B)), step(10, stopped), step(10, .flagNeedsReview, recordedAt: 20),
    ])
    #expect(flags(afterTheEnd.snapshot(at: 30)) == [false])
  }

  @Test func aFlagNeverChangesTheZoneOrTheLatestEffectiveTime() {
    // Started in Los Angeles, flagged from New York, then the chime opens the break. The break's
    // zone comes from the latest action that did something, which is the start.
    let sc = Scenario(steps: [
      step(0, start(A)), step(10, .flagNeedsReview, recordedAt: 12, zone: ny),
    ])
    let s = sc.snapshot(at: 27)
    #expect(sc.segs(s) == [Seg(0, 25, w, "A"), Seg(25, nil, b, "A")])
    #expect(flags(s) == [true, false])
    #expect(s.segments.map(\.timeZoneID) == [la, la])
    #expect(s.lastEffectiveAt == sc.date(0))
  }

  @Test func aFlagReachesEveryPieceOfASegmentSplitAtMidnight() {
    // 23:50 in Los Angeles: the work segment is cut at local midnight, ten minutes in.
    let sc = Scenario(
      t0: iso("2026-12-17T07:50:00Z"),
      steps: [step(0, start(B)), step(5, .flagNeedsReview, recordedAt: 6)])
    let s = sc.snapshot(at: 30)
    #expect(sc.segs(s) == [Seg(0, 10, w, "B"), Seg(10, nil, w, "B")])
    #expect(flags(s) == [true, true])
    #expect(s.segments.map(\.isSettled) == [true, false])
  }
}
