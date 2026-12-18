// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import Foundation

/// What a device knows about one timer session: enough to tell whether two of them overlapped.
public struct SessionSummary: Hashable, Sendable {
  public var sessionID: UUID
  public var startedAt: Date
  /// Nil while the session is running.
  public var endedAt: Date?

  public init(sessionID: UUID, startedAt: Date, endedAt: Date?) {
    self.sessionID = sessionID
    self.startedAt = startedAt
    self.endedAt = endedAt
  }
}

/// How to settle two timers that ran at once: the later start wins, and the earlier timer is cut
/// where the later one began.
public struct RunningTimerResolution: Hashable, Sendable {
  public var winner: UUID
  public var loser: UUID
  /// The winner's start, where the loser ends.
  public var cut: Date
  /// For the sessions' action logs: `stop(.superseded)` in the loser at `cut`, then
  /// `flagNeedsReview` in the winner at its start.
  public var actions: [TimerAction]
  /// The saved stretches to rewrite, by start and then ID. Only stretches that really change.
  public var stretchUpdates: [Stretch]

  public init(
    winner: UUID, loser: UUID, cut: Date, actions: [TimerAction], stretchUpdates: [Stretch]
  ) {
    self.winner = winner
    self.loser = loser
    self.cut = cut
    self.actions = actions
    self.stretchUpdates = stretchUpdates
  }
}

public enum RunningTimerConflict {
  /// Settles two sessions that ran at once, or returns nil if they didn't (or are one session).
  ///
  /// The later start wins, and on equal starts the greater session ID wins. The earlier session
  /// overlaps if it has no end or ends after the later one starts. The answer is the same in either
  /// order, and so are the action IDs, so two devices that both resolve it never duplicate anything.
  ///
  /// In the loser's saved stretches, one that starts at or after the cut is deleted and flagged
  /// `needsReview`, one that spans the cut ends there and is flagged, and one that ends exactly at
  /// the cut is flagged. The winner's earliest live stretch is flagged. Every changed stretch is
  /// touched at `now` by `device`. These are system changes, so `edited` stays as it was.
  ///
  /// The two actions are system actions: the stop is effective at `cut` and the flag at the
  /// winner's start. Either can be earlier than the `settledThrough` of its session, and that is
  /// deliberate, because a resolution is the one thing allowed to change settled pieces (D3). A
  /// caller must not pass them through `TimerEngine.clamp`, which bounds a user's actions to
  /// `settledThrough`. It would move the stop up to that boundary, and the loser would keep the
  /// time after the cut.
  public static func resolve(
    _ a: SessionSummary, _ b: SessionSummary, stretches: [Stretch], device: DeviceID,
    timeZoneID: String, now: Date
  ) -> RunningTimerResolution? {
    guard a.sessionID != b.sessionID else { return nil }
    let aStartedLater =
      a.startedAt.millis != b.startedAt.millis
      ? a.startedAt.millis > b.startedAt.millis
      : a.sessionID.uuidString > b.sessionID.uuidString
    let (winner, loser) = aStartedLater ? (a, b) : (b, a)
    let cut = winner.startedAt
    if let end = loser.endedAt, end.millis <= cut.millis { return nil }

    // Index 0 is reserved for phase 2's overrun-timeout stop.
    let stop = TimerAction(
      id: StableID.derive(from: loser.sessionID, purpose: .syntheticAction, index: 1),
      sessionID: loser.sessionID, effectiveAt: cut, recordedAt: now, deviceID: device,
      timeZoneID: timeZoneID, kind: .stop(reason: .superseded))
    let flag = TimerAction(
      id: StableID.derive(from: winner.sessionID, purpose: .syntheticAction, index: 2),
      sessionID: winner.sessionID, effectiveAt: winner.startedAt, recordedAt: now, deviceID: device,
      timeZoneID: timeZoneID, kind: .flagNeedsReview)
    return RunningTimerResolution(
      winner: winner.sessionID, loser: loser.sessionID, cut: cut, actions: [stop, flag],
      stretchUpdates: stretchUpdates(
        stretches, winner: winner.sessionID, loser: loser.sessionID, cut: cut, device: device,
        now: now))
  }

  private static func stretchUpdates(
    _ stretches: [Stretch], winner: UUID, loser: UUID, cut: Date, device: DeviceID, now: Date
  ) -> [Stretch] {
    let live = stretches.filter { !$0.meta.isDeleted }
    var updates: [Stretch] = []

    for stretch in live where stretch.sessionID == loser {
      let update: Stretch?
      if stretch.start.millis >= cut.millis {
        update = changed(stretch, device: device, now: now) {
          $0.meta.deletedAt = now
          $0.needsReview = true
        }
      } else if stretch.end.millis > cut.millis {
        update = changed(stretch, device: device, now: now) {
          $0.end = cut
          $0.needsReview = true
        }
      } else if stretch.end.millis == cut.millis {
        update = changed(stretch, device: device, now: now) { $0.needsReview = true }
      } else {
        update = nil
      }
      if let update { updates.append(update) }
    }

    if let first = live.filter({ $0.sessionID == winner }).min(by: isEarlier),
      let update = changed(first, device: device, now: now, { $0.needsReview = true })
    {
      updates.append(update)
    }
    return updates.sorted(by: isEarlier)
  }

  /// The stretch after `change`, touched at `now` by `device`. Nil if `change` alters nothing.
  private static func changed(
    _ stretch: Stretch, device: DeviceID, now: Date, _ change: (inout Stretch) -> Void
  ) -> Stretch? {
    var result = stretch
    change(&result)
    guard !result.hasSameContent(as: stretch) else { return nil }
    result.meta.touch(at: now, by: device)
    return result
  }

  /// By start, then by ID.
  private static func isEarlier(_ x: Stretch, _ y: Stretch) -> Bool {
    (x.start.millis, x.id.uuidString) < (y.start.millis, y.id.uuidString)
  }
}
