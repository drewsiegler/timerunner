# Phase 1: Core Engine Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the `Core` Swift package: models, the timer engine (Pomodoro, breaks, walk-away), Mac activity rules, pay rules with rate history, timesheet edits with undo, sync conflict rules, the CSV writer and report totals. All of it is pure Swift, and every rule is pinned by a test.

**Architecture:** The timer is an append-only log of `TimerAction`s per session. `TimerEngine.snapshot(actions:now:)` replays the log and returns the current phase and the time *segments* so far. A segment becomes **settled** once nothing later can change it; only settled segments are saved as `Stretch` rows (phase 2). Pay, edits, conflicts, CSV and reports are pure functions over `Stretch` values.

**Tech Stack:** Swift 6.4 toolchain, `swift-tools-version: 6.2`, Swift 6 language mode, Foundation only, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-17-timerunner-design.md` (§5.1–5.4, §5.6, §5.7 CSV and reports, §6). Read `CLAUDE.md` too. Executors read the spec, CLAUDE.md and this plan.

**Branch:** `phase-1-core`, created from `main` in Task 1. Don't push or open a pull request unless Drew asks.

## Decisions this plan makes

These fill gaps the spec leaves to the builder. Every task assumes them.

- **D1. Milliseconds.** Durations are whole milliseconds (`Int64`), from each instant rounded to the millisecond. Amount = rate × ms ÷ 3,600,000 in `Decimal`, multiplied before dividing. Round only for display and CSV, half away from zero, to the cent.
- **D2. Segments and stable IDs.** The engine emits segments split at local midnight in the zone of the action that opened them. A segment piece's ID is `StableID.derive(from: sessionID, purpose: .segment, index: start in ms)`. Every device computes the same IDs, so saving a segment twice never duplicates it.
- **D3. Settled means final.** A piece is settled when it is closed and no later action may change it. Phase 2's `TimerService` clamps each new action's effective time to at least the snapshot's `settledThrough`. That makes "settled pieces never change" hold. Task 7 pins it with a property test. Timesheet edits must end by the snapshot's `lockedFrom`, the start of the earliest unsettled segment, so a hand-made stretch can never overlap time the timer hasn't saved yet (such as an unanswered walk-away). The one deliberate exception to "settled is final" is a sync conflict's superseded stop (Task 10), whose changes reach saved stretches through `stretchUpdates`.
- **D4. Actions carry their context.** `start` records the Pomodoro settings and the job's Pomodoro flag, and `switchTarget` records the new job's flag. Changing settings later never rewrites a session.
- **D5. Rate history.** A job's first rate period is effective "from the beginning" (`effectiveFrom == nil`), so a backdated manual stretch still gets a rate. A project period with a `nil` rate means "no override from here on".
- **D6. Stretches keep their rate.** A stretch stores `hourlyRate`, `paid` and `rateSetByHand`, and `amount` is computed from them. Changing a rate in the rate book never rewrites a saved stretch. Only an edit changes a stretch's price, and only in these ways (spec §5.4 and §5.6; Drew, 2026-12-17):
  - A new stretch, from the timer or added by hand, is priced at its start, and `rateSetByHand` is false.
  - Editing the start re-prices the stretch at its new start, unless its rate was set by hand. Editing only the end keeps the rate and `paid`.
  - Setting the rate by hand stores that rate (nil means none) and sets `rateSetByHand`. A hand-set rate and `paid` stay through any change to the stretch's times.
  - Moving the stretch to another job or project re-prices it at its start and clears `rateSetByHand`. A move that changes only the sub-task keeps the rate, `paid` and the flag.
  - Changing work to break, or back, works `paid` out again and leaves the rate and the flag alone.
  - Split halves and midnight pieces copy the price of the stretch they came from. A neighbor that an edit trims or splits keeps its price, and so do delete and restore.
  - A merge needs equal rates and `paid` flags, and the merged stretch is hand-set if either one was.
- **D7. Keep going at or after the chime splits work at the chime.** That covers the iPhone's Keep going and the Mac's "still typing" deferral, so the work piece that closed at the chime stays final.
- **D8. Walk-away ranges wait for an answer.** On the Mac, an idle stretch of 10 minutes or more becomes a *pending* segment. It is not settled until the user answers. If the session ends unanswered, it stays work and is flagged `needsReview`.
- **D9. Edits and reports are built here.** Spec §7 lists timesheet editing and reports under phase 2. Their logic is pure and money-critical, so it is built and tested in Core now, and phase 2 adds only storage and UI.
- **D10. Sync merge.** Per-field last-writer-wins with `(timestamp, deviceID)` stamps. Deletion is the `deletedAt` field, so a delete beats an edit to other fields, and a later restore beats the delete.
  - Superseded in part by Drew's Q11 (2026-12-17): job, project, sub-task, kind, paid, rate, hand-set flag and start merge as one linked set, with a repair when the merged end isn't after the start; see spec section 6 and FieldMerge.swift.
- **D11. Smaller calls.** A manual "take a break" during a Pomodoro abandons that work interval: it doesn't count toward the long break, and the next interval starts fresh. A switch made during a break or a pause applies when work resumes. Starting a session while one runs is a switch (enforced in phase 2).

## Questions for Drew

These touch how time or pay is counted (spec §5.3–5.4). The plan uses the default shown until Drew answers. If he answers differently, change the named test first.

1. **Late Keep going.** If Keep going comes after the chime but before the break's scheduled end, the break is cancelled and the time since the chime counts as work. After the break's scheduled end, Keep going acts like Back. *(Task 5, cases "late keep going…")*
2. **The breaks-paid switch has no history.** A saved stretch keeps its `paid` flag. An edit that re-prices it (D6), changes its kind or sets its rate by hand works `paid` out again with the job's current switch. The alternative is giving the switch a history like rates. *(Task 9)*
3. **Hand edits skip the break cap.** Timer-recorded breaks are paid only up to their scheduled length (spec). A break whose times the user edits, or work the user turns into a break, is not capped. *(Task 9)*
4. **Walk-away "make it a break".** The idle time becomes a break up to the short-break length (paid if the job pays breaks), and the rest becomes unpaid overrun. *(Task 8)*
5. **Stop during an overrun.** A manual stop during an overrun keeps the overrun (unpaid) up to the stop. The 30-minute auto-end drops it, as the spec says. *(Task 5)*
6. **Unanswered walk-aways.** The spec says the app never decides on its own. If the session ends, or a second walk-away starts, before the user answers, the idle time is kept as work and flagged Needs review, so it waits in the timesheet for a decision instead of vanishing. The alternative is to carry the question into the next session. *(Task 8, `unansweredRangeIsPendingThenFlaggedAtStop`)*

## Global Constraints

- `Core` imports only Foundation. No SwiftUI, UIKit, AppKit, CloudKit, GRDB, CryptoKit or other frameworks.
- Core never reads the clock: no `Date()`, `Date.now` or `Date(timeIntervalSinceNow:)` in `Sources/`. Callers pass `now`. New IDs come from a `makeID` parameter.
- Money is `Decimal`, never `Double`. Round only through `Money.rounded` and `Money.csvString`.
- Swift 6 language mode with complete strict concurrency. Every public type is `Sendable`. Any `@unchecked Sendable` needs a comment saying why it's safe.
- Public structs get an explicit `public init` that takes every stored property, because Swift doesn't synthesize public ones. Store and the apps build these values.
- No force unwraps or `try!` outside tests.
- Every `.swift` file starts with the two-line header below. In `Package.swift` the header goes on lines 2–3, because line 1 must be the tools version.
  ```swift
  // SPDX-License-Identifier: AGPL-3.0-only
  // Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
  ```
- Tests use Swift Testing (`import Testing`, `@Test`, `#expect`, `#require`), never XCTest.
- Spec values: work 25 min, short break 5 min, long break 15 min after every 4th work interval, Keep going adds 5 min, overrun auto-end after 30 min. Mac thresholds: input within 30 s of the chime, a 60 s pause starts the break, 10 min of no input is a walk-away.
- CSV header, verbatim: `date,start,end,tz,job,project,subtask,kind,minutes,paid,rate,amount,edited,source,todoist_task`
- Run tests with `swift test --package-path Packages/Core`. Command Line Tools are enough for this phase.
- Commit after each task with `git commit -s`. End each message with the `Co-Authored-By` line from your session's attribution instructions.
- Don't change a **(Drew)** decision or a pay rule in spec §5.3–5.4 without asking Drew.

## Review Focus

Five inputs the spec implies that are most likely to bite. Each one gets a test in the task that owns the code.

1. **Two actions in the same millisecond** (a Watch tap and Siri at once). The engine sorts by `(effectiveAt, recordedAt, id.uuidString)` and never emits a zero-length segment. *(Task 6)*
2. **Actions dated after `now`** (another device's clock runs ahead). The snapshot ignores them until `now` passes them. *(Task 5)*
3. **A forgotten timer on a Pomodoro-off job running 72 hours.** It splits into one piece per local day, and all but the last are settled. *(Task 7)*
4. **A rate change scheduled for the future** (next month's raise). It doesn't touch today. *(Task 4)*
5. **A stretch ending exactly at midnight.** The CSV gives the start's date and end `00:00`, and the report counts it on the start's day. *(Tasks 11 and 12)*

## File map

```
.gitignore                                         Task 1
Packages/Core/Package.swift                        Task 1
Packages/Core/Sources/Core/
  Support/Millis.swift  Money.swift  StableID.swift            Task 1
  Support/LocalTime.swift                                      Task 2
  Model/DeviceID.swift  RecordMeta.swift  Catalog.swift  RatePeriod.swift
        WorkTarget.swift  Stretch.swift  Session.swift  Settings.swift   Task 3
  Timer/TimerAction.swift                                      Task 3
  Pay/RateBook.swift  Pricing.swift                            Task 4
  Timer/TimerSnapshot.swift  TimerEngine.swift                 Tasks 5–8, 10
  Timer/Materialize.swift                                      Task 7
  Timer/ActivityRules.swift                                    Task 8
  Timesheet/Timesheet.swift  StretchFields.swift               Task 9
  Sync/FieldMerge.swift  RunningTimerConflict.swift            Task 10
  Export/CSVWriter.swift                                       Task 11
  Reports/ReportBuilder.swift  ReportRange.swift               Task 12
Packages/Core/Tests/CoreTests/
  Support/Fixtures.swift (Task 2, grows)  Support/EngineScenario.swift (Task 5)
  Support/SimulatedDevice.swift (Task 10)
  one *Tests.swift file per task, named in the task
```

---

### Task 1: Package scaffold, milliseconds, money and stable IDs

**Files:**
- Create: `.gitignore`, `Packages/Core/Package.swift`
- Create: `Packages/Core/Sources/Core/Support/Millis.swift`, `Money.swift`, `StableID.swift`
- Test: `Packages/Core/Tests/CoreTests/SupportTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public typealias Millis = Int64
  extension Date {
    public var millis: Millis            // (timeIntervalSince1970 * 1000).rounded()
    public init(millis: Millis)
  }
  extension Millis { public static func between(_ start: Date, _ end: Date) -> Millis }  // end.millis - start.millis
  public enum Money {
    public static func amount(hourlyRate: Decimal, millis: Millis) -> Decimal   // rate * ms / 3_600_000, unrounded
    public static func rounded(_ value: Decimal, scale: Int = 2) -> Decimal      // NSDecimalRound, .plain
    public static func csvString(_ value: Decimal) -> String                     // rounded, exactly 2 decimals, POSIX, no grouping
  }
  public enum StableID {
    public enum Purpose: UInt8, Sendable { case segment = 1, syntheticAction = 2 }
    public static func derive(from base: UUID, purpose: Purpose, index: Int) -> UUID   // 0 ≤ index < 2^48
  }
  ```

- [ ] **Step 1: Create the branch and the package**

```bash
git switch -c phase-1-core
```

`.gitignore` lists `.DS_Store`, `.build/`, `.swiftpm/`, `DerivedData/`, `xcuserdata/` and `*.xcuserstate`. `Package.swift`:

```swift
// swift-tools-version: 6.2
// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import PackageDescription

let package = Package(
  name: "Core",
  platforms: [.iOS(.v26), .macOS(.v26), .watchOS(.v26)],
  products: [.library(name: "Core", targets: ["Core"])],
  targets: [
    .target(name: "Core"),
    .testTarget(name: "CoreTests", dependencies: ["Core"]),
  ]
)
```

- [ ] **Step 2: Write the failing tests** in `SupportTests.swift`

```swift
@Suite struct MillisTests {
  @Test func roundsToTheNearestMillisecond() {
    #expect(Date(timeIntervalSince1970: 1_797_440_400.123_4).millis == 1_797_440_400_123)
    #expect(Date(timeIntervalSince1970: 1_797_440_400.123_6).millis == 1_797_440_400_124)
    #expect(Date(millis: 1_797_440_400_123).millis == 1_797_440_400_123)
    #expect(Millis.between(Date(millis: 0), Date(millis: 1_500_000)) == 1_500_000)
  }
}

@Suite struct MoneyTests {
  @Test(arguments: [
    ("40", Millis(1_500_000), "16.67"), ("40", 300_000, "3.33"),
    ("24", 7_500_000, "50.00"), ("40", 14_700_000, "163.33"),
  ])
  func amountIsRoundedOnlyForDisplay(rate: String, millis: Millis, shown: String) throws {
    let amount = Money.amount(hourlyRate: try #require(Decimal(string: rate)), millis: millis)
    #expect(Money.csvString(amount) == shown)
  }

  @Test func amountsAddUpExactlyBeforeRounding() {
    #expect(Money.amount(hourlyRate: 36, millis: 1) == Decimal(string: "0.00001"))
    #expect(Money.amount(hourlyRate: 36, millis: 100_000) == 1)
  }

  @Test(arguments: [
    ("2.675", "2.68"), ("2.665", "2.67"), ("0.005", "0.01"),
    ("40", "40.00"), ("0", "0.00"), ("1234.5", "1234.50"),
  ])
  func roundsHalfAwayFromZero(value: String, shown: String) throws {
    #expect(Money.csvString(try #require(Decimal(string: value))) == shown)
  }
}

@Suite struct StableIDTests {
  @Test func derivedIDsAreDeterministicAndDistinct() throws {
    let base = try #require(UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F"))
    let a = StableID.derive(from: base, purpose: .segment, index: 1_797_440_400_000)
    #expect(a == StableID.derive(from: base, purpose: .segment, index: 1_797_440_400_000))
    #expect(a != StableID.derive(from: base, purpose: .segment, index: 1_797_440_400_001))
    #expect(a != StableID.derive(from: base, purpose: .syntheticAction, index: 1_797_440_400_000))
    #expect(StableID.derive(from: base, purpose: .segment, index: 0) != base)
    #expect(Array(a.uuidString)[14] == "8")  // version nibble 8 marks derived IDs
  }
}
```

- [ ] **Step 3: Run the tests and see them fail to compile**

Run: `swift test --package-path Packages/Core`
Expected: FAIL, with errors like `cannot find 'Money' in scope`.

- [ ] **Step 4: Implement `Millis.swift`, `Money.swift` and `StableID.swift`**

`Money.csvString`: round with `.plain` first, then format with `Decimal.FormatStyle` using `.precision(.fractionLength(2))`, `.grouping(.never)` and the `en_US_POSIX` locale. The format style's own rounding is to-nearest-even, so it must never be the one that rounds. `StableID.derive`, which the tests don't fully determine:

```
bytes = base.uuid (16 bytes)
bytes[6] = (bytes[6] & 0x0F) | 0x80          // version 8 = derived; random IDs are version 4
bytes[9] ^= purpose.rawValue
v = UInt64(index + 1)                        // +1 so index 0 never returns the base
for i in 0..<6: bytes[10 + i] ^= UInt8((v >> (8 * (5 - i))) & 0xFF)   // 48-bit big-endian
precondition(0 <= index && index < 1 << 48)
```

- [ ] **Step 5: Run the tests and see them pass**

Run: `swift test --package-path Packages/Core`
Expected: PASS, with 4 tests and 0 failures.

- [ ] **Step 6: Commit** `.gitignore`, `Packages/Core`: "Core: add package, milliseconds, money and stable IDs"

---

### Task 2: Local dates, day boundaries and UTC offsets

**Files:**
- Create: `Packages/Core/Sources/Core/Support/LocalTime.swift`
- Create: `Packages/Core/Tests/CoreTests/Support/Fixtures.swift`
- Test: `Packages/Core/Tests/CoreTests/LocalTimeTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public struct LocalDate: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    public let year: Int, month: Int, day: Int
    public init(year: Int, month: Int, day: Int)
    public init?(_ iso: String)                  // "2026-12-16"
    public var description: String               // "2026-12-16"; Codable encodes this string
    public func adding(days: Int) -> LocalDate
    public var weekday: Int                      // 1 = Sunday … 7 = Saturday
  }
  public enum LocalTime {
    public static func calendar(_ timeZoneID: String) -> Calendar      // gregorian; unknown IDs fall back to GMT
    public static func date(of instant: Date, in timeZoneID: String) -> LocalDate
    public static func dayInterval(_ date: LocalDate, in timeZoneID: String) -> DateInterval
    public static func splitAtDayBoundaries(_ interval: DateInterval, in timeZoneID: String) -> [DateInterval]
    public static func clock(_ instant: Date, in timeZoneID: String) -> String       // "13:00", 24-hour
    public static func utcOffset(at instant: Date, in timeZoneID: String) -> String  // "-08:00"
  }
  ```
- Test fixtures added to `Fixtures.swift`: `func iso(_ s: String) -> Date` (ISO 8601, with or without fractional seconds), `let la = "America/Los_Angeles"`.

Use `Calendar.dateInterval(of: .day, for:)` for day boundaries, so a day whose midnight doesn't exist (Chile's DST start) splits at its real start. The values below were checked against this Mac's time zone data.

- [ ] **Step 1: Write the failing tests** in `LocalTimeTests.swift`

```swift
@Suite struct LocalTimeTests {
  @Test func localDateFollowsTheZone() {
    #expect(LocalTime.date(of: iso("2026-12-17T07:59:59Z"), in: la).description == "2026-12-16")
    #expect(LocalTime.date(of: iso("2026-12-17T08:00:00Z"), in: la).description == "2026-12-17")
  }

  @Test func splitsAtLocalMidnight() {
    let pieces = LocalTime.splitAtDayBoundaries(
      DateInterval(start: iso("2026-12-17T07:50:00Z"), end: iso("2026-12-17T08:20:00Z")), in: la)
    #expect(pieces.map(\.start) == [iso("2026-12-17T07:50:00Z"), iso("2026-12-17T08:00:00Z")])
    #expect(pieces.map(\.end) == [iso("2026-12-17T08:00:00Z"), iso("2026-12-17T08:20:00Z")])
  }

  @Test func multiDaySplitAndExactMidnightEnd() {
    let three = LocalTime.splitAtDayBoundaries(
      DateInterval(start: iso("2026-12-17T06:00:00Z"), end: iso("2026-12-18T09:00:00Z")), in: la)
    #expect(three.map(\.start) == [iso("2026-12-17T06:00:00Z"), iso("2026-12-17T08:00:00Z"), iso("2026-12-18T08:00:00Z")])
    let one = LocalTime.splitAtDayBoundaries(
      DateInterval(start: iso("2026-12-17T07:50:00Z"), end: iso("2026-12-17T08:00:00Z")), in: la)
    #expect(one.count == 1)
  }

  @Test func dayWithoutMidnightSplitsAtItsRealStart() {
    let santiago = "America/Santiago"
    let pieces = LocalTime.splitAtDayBoundaries(
      DateInterval(start: iso("2026-09-06T03:30:00Z"), end: iso("2026-09-06T04:30:00Z")), in: santiago)
    #expect(pieces.map(\.start) == [iso("2026-09-06T03:30:00Z"), iso("2026-09-06T04:00:00Z")])
    #expect(LocalTime.date(of: iso("2026-09-06T03:30:00Z"), in: santiago).description == "2026-09-05")
    #expect(LocalTime.date(of: iso("2026-09-06T04:00:00Z"), in: santiago).description == "2026-09-06")
  }

  @Test func daylightSavingDaysHaveTheirRealLength() throws {
    #expect(LocalTime.dayInterval(try #require(LocalDate("2026-03-08")), in: la).duration == 23 * 3600)
    #expect(LocalTime.dayInterval(try #require(LocalDate("2026-11-01")), in: la).duration == 25 * 3600)
    let fallBack = LocalTime.splitAtDayBoundaries(
      DateInterval(start: iso("2026-11-01T07:30:00Z"), end: iso("2026-11-01T09:30:00Z")), in: la)
    #expect(fallBack.count == 1)
  }

  @Test(arguments: [
    ("2026-12-16T21:00:00Z", la, "-08:00"), ("2026-07-01T19:00:00Z", la, "-07:00"),
    ("2026-12-16T21:00:00Z", "Asia/Kolkata", "+05:30"), ("2026-12-16T21:00:00Z", "UTC", "+00:00"),
    ("2026-12-16T21:00:00Z", "Not/AZone", "+00:00"),
  ])
  func utcOffsets(instant: String, zone: String, expected: String) {
    #expect(LocalTime.utcOffset(at: iso(instant), in: zone) == expected)
  }

  @Test func clockAndDateArithmetic() throws {
    #expect(LocalTime.clock(iso("2026-12-16T21:00:00Z"), in: la) == "13:00")
    #expect(try #require(LocalDate("2026-12-31")).adding(days: 1).description == "2027-01-01")
    #expect(try #require(LocalDate("2028-02-28")).adding(days: 1).description == "2028-02-29")
    #expect(try #require(LocalDate("2026-12-16")).weekday == 4)
    #expect(LocalDate(year: 2026, month: 12, day: 16) < LocalDate(year: 2027, month: 1, day: 1))
  }
}
```

- [ ] **Step 2: Run the tests and see them fail.** Run `swift test --package-path Packages/Core`. Expected: compile errors naming `LocalTime` and `LocalDate`.
- [ ] **Step 3: Implement `LocalTime.swift`** to the interface above. Formatters use `en_US_POSIX`.
- [ ] **Step 4: Run the tests and see them pass.** Expected: all tests pass.
- [ ] **Step 5: Commit:** "Core: add local dates, day boundaries and UTC offsets"

---

### Task 3: Models and action coding

**Files:**
- Create: `Packages/Core/Sources/Core/Model/DeviceID.swift`, `RecordMeta.swift`, `Catalog.swift`, `RatePeriod.swift`, `WorkTarget.swift`, `Stretch.swift`, `Session.swift`, `Settings.swift`
- Create: `Packages/Core/Sources/Core/Timer/TimerAction.swift`
- Modify: `Packages/Core/Tests/CoreTests/Support/Fixtures.swift`
- Test: `Packages/Core/Tests/CoreTests/ModelTests.swift`

**Interfaces:**
- Consumes: `Millis`, `Money.amount` (Task 1); `LocalDate`, `LocalTime.date(of:in:)` (Task 2).
- Produces (all `public`, `Hashable`, `Sendable`, `Codable`, with memberwise `public init`s):
  ```swift
  struct DeviceID: RawRepresentable, Comparable { var rawValue: String }
  struct RecordMeta {
    var createdAt: Date; var modifiedAt: Date; var modifiedBy: DeviceID; var deletedAt: Date?
    static func new(at: Date, by: DeviceID) -> RecordMeta
    var isDeleted: Bool
    mutating func touch(at: Date, by: DeviceID)          // sets modifiedAt and modifiedBy
  }
  struct Job: Identifiable { var id: UUID; var name: String; var colorName: String; var symbolName: String
    var breaksPaid: Bool; var pomodoroByDefault: Bool; var archivedAt: Date?; var meta: RecordMeta }
  struct Project: Identifiable { var id: UUID; var jobID: UUID; var name: String; var archivedAt: Date?; var meta: RecordMeta }
  struct SubTask: Identifiable { var id: UUID; var jobID: UUID; var projectID: UUID?; var name: String
    var todoistTaskID: String?; var archivedAt: Date?; var lastUsedAt: Date?; var meta: RecordMeta }
  struct RatePeriod: Identifiable {
    enum Owner: Hashable, Sendable, Codable { case job(UUID), project(UUID) }
    var id: UUID; var owner: Owner
    var effectiveFrom: Date?      // nil = from the beginning
    var hourlyRate: Decimal?      // job: nil = unpaid; project: nil = no override
    var meta: RecordMeta }
  struct WorkTarget { var jobID: UUID; var projectID: UUID?; var subTaskID: UUID?
    init(jobID: UUID, projectID: UUID? = nil, subTaskID: UUID? = nil) }
  struct Stretch: Identifiable {
    enum Kind: String, CaseIterable, Sendable, Codable { case work, breakTime = "break", breakOverrun = "break_overrun" }
    enum Source: String, Sendable, Codable { case timer, manual, nudge }
    var id: UUID; var sessionID: UUID?; var target: WorkTarget; var kind: Kind
    var start: Date; var end: Date; var timeZoneID: String
    var paid: Bool; var hourlyRate: Decimal?; var rateSetByHand: Bool; var source: Source
    var edited: Bool; var needsReview: Bool; var meta: RecordMeta
    var millis: Millis { get }            // Millis.between(start, end)
    var amount: Decimal { get }           // paid with a rate ? Money.amount : 0
    var localDate: LocalDate { get }      // date of start in timeZoneID
  }
  struct Session: Identifiable { var id: UUID; var startedAt: Date; var endedAt: Date?
    var timeZoneID: String; var pomodorosCompleted: Int; var meta: RecordMeta }
  struct PomodoroSettings {
    var work: TimeInterval = 1500; var shortBreak: TimeInterval = 300; var longBreak: TimeInterval = 900
    var longBreakEvery = 4; var keepGoingExtension: TimeInterval = 300; var overrunAutoEnd: TimeInterval = 1800
    static let standard = PomodoroSettings() }
  struct ActivitySettings {
    var activeAtChimeWindow: TimeInterval = 30; var breakAfterPause: TimeInterval = 60
    var walkAwayAfter: TimeInterval = 600; var chimeDecisionGrace: TimeInterval = 5
    static let standard = ActivitySettings() }
  struct TimerAction: Identifiable {
    var id: UUID; var sessionID: UUID; var effectiveAt: Date; var recordedAt: Date
    var deviceID: DeviceID; var timeZoneID: String; var kind: Kind
    enum Kind: Hashable, Sendable, Codable {
      case start(target: WorkTarget, targetPomodoro: Bool, sessionPomodoro: Bool, settings: PomodoroSettings)
      case switchTarget(target: WorkTarget, targetPomodoro: Bool)
      case keepGoing, deferBreakWhileActive, startBreak, takeBreak, back, pause, resume
      case stop(reason: StopReason)
      case markIdle, markReturned
      case resolveWalkAway(choice: WalkAwayChoice)
      case flagNeedsReview
    }
    enum StopReason: String, Hashable, Sendable, Codable { case user, overrunTimeout, superseded }
    enum WalkAwayChoice: String, Hashable, Sendable, Codable { case keepAsWork, makeBreak, drop }
  }
  ```
- `Stretch` and `RatePeriod` encode `hourlyRate` as a JSON **string** (`Decimal.description`) and decode it with `Decimal(string:locale:)` using `en_US_POSIX`. A JSON number would pass through `Double` and could change the cents.
- `Stretch.rateSetByHand` is a plain JSON Bool that is always written, and a missing key decodes as false. It is the last parameter of `Stretch.init`, with a default of false.
- Never rename a `TimerAction.Kind` case or label. Phase 2 stores these as JSON. Add new cases instead.
- Fixtures added: `testID(_ n: Int) -> UUID` (`00000000-0000-4000-8000-` followed by `n` as 12 hex digits), `deviceA`/`deviceB` (`DeviceID(rawValue: "device-A")`, `"device-B"`), `jobA = testID(0xA)`, `jobB = testID(0xB)`, `projectX = testID(0xF1)`, targets `A`, `AX` (jobA + projectX) and `B`, plus `meta(_ at: Date, by: DeviceID = deviceA) -> RecordMeta` and `stretch(_ id: UUID, _ target: WorkTarget, _ kind: Stretch.Kind, from: String, to: String, rate: Decimal?, paid: Bool, zone: String = la) -> Stretch` (source `.timer`, not edited, meta at `from`).

- [ ] **Step 1: Write the failing tests** in `ModelTests.swift`

```swift
@Suite struct ModelTests {
  @Test func stretchDurationAmountAndLocalDate() {
    let s = stretch(testID(1), A, .work, from: "2026-12-16T21:00:00Z", to: "2026-12-16T21:25:00Z", rate: 40, paid: true)
    #expect(s.millis == 1_500_000)
    #expect(Money.csvString(s.amount) == "16.67")
    #expect(s.localDate.description == "2026-12-16")
    var unpaid = s; unpaid.paid = false
    #expect(unpaid.amount == 0)
  }

  @Test func ratesEncodeAsExactStrings() throws {
    let s = stretch(testID(1), A, .work, from: "2026-12-16T21:00:00Z", to: "2026-12-16T21:25:00Z",
                    rate: try #require(Decimal(string: "33.333333")), paid: true)
    let data = try JSONEncoder().encode(s)
    #expect(String(decoding: data, as: UTF8.self).contains("\"hourlyRate\":\"33.333333\""))
    #expect(try JSONDecoder().decode(Stretch.self, from: data) == s)
  }

  @Test func timerActionJSONIsStable() throws {
    let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
    #expect(String(decoding: try encoder.encode(TimerAction.Kind.stop(reason: .user)), as: UTF8.self) == #"{"stop":{"reason":"user"}}"#)
    #expect(String(decoding: try encoder.encode(TimerAction.Kind.keepGoing), as: UTF8.self) == #"{"keepGoing":{}}"#)
    let all: [TimerAction.Kind] = [
      .start(target: AX, targetPomodoro: true, sessionPomodoro: false, settings: .standard),
      .switchTarget(target: B, targetPomodoro: false), .keepGoing, .deferBreakWhileActive, .startBreak,
      .takeBreak, .back, .pause, .resume, .stop(reason: .superseded), .markIdle, .markReturned,
      .resolveWalkAway(choice: .makeBreak), .flagNeedsReview,
    ]
    for kind in all { #expect(try JSONDecoder().decode(TimerAction.Kind.self, from: encoder.encode(kind)) == kind) }
  }

  @Test func recordMetaTracksDeletion() {
    var m = RecordMeta.new(at: iso("2026-12-16T21:00:00Z"), by: deviceA)
    #expect(!m.isDeleted)
    m.deletedAt = iso("2026-12-16T22:00:00Z")
    #expect(m.isDeleted)
  }
}
```

- [ ] **Step 2: Run the tests and see them fail.** Expected: compile errors for the missing types.
- [ ] **Step 3: Implement the model files** to the interface. Hand-write `Codable` only for `Stretch` and `RatePeriod` (the `hourlyRate` string), and `LocalDate`'s string form comes from Task 2.
- [ ] **Step 4: Run the tests and see them pass.**
- [ ] **Step 5: Commit:** "Core: add models and stable action coding"

---

### Task 4: Rate history and pricing

**Files:**
- Create: `Packages/Core/Sources/Core/Pay/RateBook.swift`, `Pricing.swift`
- Test: `Packages/Core/Tests/CoreTests/PayTests.swift`

**Interfaces:**
- Consumes: `RatePeriod`, `WorkTarget`, `Stretch.Kind`, `RecordMeta` (Task 3).
- Produces:
  ```swift
  public struct RateBook: Sendable {
    public init(_ periods: [RatePeriod])                                   // tombstoned periods ignored
    public func rate(for target: WorkTarget, at instant: Date) -> Decimal?
  }
  public struct Price: Hashable, Sendable { public var hourlyRate: Decimal?; public var paid: Bool }
  public enum Pricing {
    public static func price(kind: Stretch.Kind, target: WorkTarget, start: Date, rates: RateBook, breaksPaid: Bool) -> Price
  }
  ```

Rules (spec §5.4):
- For each owner, the winning period is the latest `effectiveFrom ≤ instant`, where `nil` sorts earliest. Ties go to the later `meta.modifiedAt`, then the greater `id.uuidString`.
- If the target has a project whose winning period has a non-nil rate, use it. Otherwise use the job's winning period's rate. No job period, or a `nil` rate, means unpaid.
- Work: `paid = rate != nil`. Break: `paid = rate != nil && breaksPaid`. Overrun: `paid = false`. The rate is returned in every case, even when unpaid.

- [ ] **Step 1: Write the failing tests** in `PayTests.swift`

```swift
@Suite struct PayTests {
  let projectY = testID(0xF2), jobC = testID(0xC), jobD = testID(0xD), jobE = testID(0xE)
  func period(_ n: Int, _ owner: RatePeriod.Owner, from: String?, _ rate: Decimal?,
              modified: String = "2026-12-01T00:00:00Z", deleted: Bool = false) -> RatePeriod {
    var m = meta(iso(modified)); if deleted { m.deletedAt = iso(modified) }
    return RatePeriod(id: testID(n), owner: owner, effectiveFrom: from.map(iso), hourlyRate: rate, meta: m)
  }
  var book: RateBook {
    RateBook([
      period(1, .job(jobA), from: nil, 40), period(2, .job(jobA), from: "2026-12-10T17:00:00Z", 50),
      period(3, .project(projectX), from: nil, 60), period(4, .project(projectX), from: "2026-12-12T17:00:00Z", nil),
      period(5, .project(projectY), from: "2026-12-14T17:00:00Z", 70),
      period(6, .job(jobB), from: nil, nil),
      period(7, .job(jobA), from: "2026-12-11T00:00:00Z", 99, deleted: true),
      period(8, .job(jobD), from: "2026-12-01T00:00:00Z", 10, modified: "2026-12-01T09:00:00Z"),
      period(9, .job(jobD), from: "2026-12-01T00:00:00Z", 12, modified: "2026-12-01T10:00:00Z"),
      period(10, .job(jobE), from: nil, 30), period(11, .job(jobE), from: "2027-01-01T08:00:00Z", 35),
    ])
  }

  @Test func jobRateChangesAtItsStartInstant() {
    #expect(book.rate(for: A, at: iso("2026-12-01T00:00:00Z")) == 40)
    #expect(book.rate(for: A, at: iso("2026-12-10T16:59:59.999Z")) == 40)
    #expect(book.rate(for: A, at: iso("2026-12-10T17:00:00Z")) == 50)
    #expect(book.rate(for: A, at: iso("2026-12-11T18:00:00Z")) == 50)   // deleted 99 ignored
  }

  @Test func projectOverridesComeAndGo() {
    #expect(book.rate(for: AX, at: iso("2026-12-11T00:00:00Z")) == 60)
    #expect(book.rate(for: AX, at: iso("2026-12-13T00:00:00Z")) == 50)
    let AY = WorkTarget(jobID: jobA, projectID: projectY)
    #expect(book.rate(for: AY, at: iso("2026-12-13T00:00:00Z")) == 50)
    #expect(book.rate(for: AY, at: iso("2026-12-15T00:00:00Z")) == 70)
  }

  @Test func unpaidMissingTiedAndFutureRates() {
    #expect(book.rate(for: B, at: iso("2026-12-16T00:00:00Z")) == nil)
    #expect(book.rate(for: WorkTarget(jobID: jobC), at: iso("2026-12-16T00:00:00Z")) == nil)
    #expect(book.rate(for: WorkTarget(jobID: jobD), at: iso("2026-12-16T00:00:00Z")) == 12)
    #expect(book.rate(for: WorkTarget(jobID: jobE), at: iso("2026-12-16T21:00:00Z")) == 30)   // Review Focus 4
    #expect(book.rate(for: WorkTarget(jobID: jobE), at: iso("2027-01-01T08:00:00Z")) == 35)
  }

  @Test func pricingByKind() {
    let t = iso("2026-12-16T21:00:00Z")
    #expect(Pricing.price(kind: .work, target: A, start: t, rates: book, breaksPaid: false) == Price(hourlyRate: 50, paid: true))
    #expect(Pricing.price(kind: .breakTime, target: A, start: t, rates: book, breaksPaid: true) == Price(hourlyRate: 50, paid: true))
    #expect(Pricing.price(kind: .breakTime, target: A, start: t, rates: book, breaksPaid: false) == Price(hourlyRate: 50, paid: false))
    #expect(Pricing.price(kind: .breakOverrun, target: A, start: t, rates: book, breaksPaid: true) == Price(hourlyRate: 50, paid: false))
    #expect(Pricing.price(kind: .work, target: B, start: t, rates: book, breaksPaid: true) == Price(hourlyRate: nil, paid: false))
    let zero = RateBook([period(12, .job(jobC), from: nil, 0)])
    #expect(Pricing.price(kind: .work, target: WorkTarget(jobID: jobC), start: t, rates: zero, breaksPaid: false) == Price(hourlyRate: 0, paid: true))
  }
}
```

- [ ] **Step 2: Run the tests and see them fail.**
- [ ] **Step 3: Implement `RateBook` and `Pricing`.** Index the periods by owner once in `init`.
- [ ] **Step 4: Run the tests and see them pass.**
- [ ] **Step 5: Commit:** "Core: add rate history and pricing"

---

### Task 5: Timer engine, part 1: the Pomodoro cycle

**Files:**
- Create: `Packages/Core/Sources/Core/Timer/TimerSnapshot.swift`, `TimerEngine.swift`
- Create: `Packages/Core/Tests/CoreTests/Support/EngineScenario.swift`
- Test: `Packages/Core/Tests/CoreTests/TimerEnginePomodoroTests.swift`

**Interfaces:**
- Consumes: `TimerAction`, `PomodoroSettings`, `WorkTarget`, `Stretch.Kind` (Task 3); `StableID` (Task 1); `LocalTime` (Task 2).
- Produces (later tasks rely on every name here):
  ```swift
  public enum Phase: String, Hashable, Sendable { case idle, working, onBreak, overrun, paused, ended }
  public enum BreakKind: String, Hashable, Sendable, Codable { case short, long, manual }
  public struct Chime: Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable { case workEnd, breakEnd }
    public var kind: Kind; public var at: Date }
  public struct Segment: Identifiable, Hashable, Sendable {
    public var id: UUID; public var sessionID: UUID; public var target: WorkTarget; public var kind: Stretch.Kind
    public var start: Date; public var end: Date?          // nil while open
    public var timeZoneID: String
    public var isSettled: Bool; public var needsReview: Bool; public var walkAwayPending: Bool }
  public struct TimerSnapshot: Hashable, Sendable {
    public var sessionID: UUID?; public var phase: Phase
    public var target: WorkTarget?          // active target; during a break, the break's target
    public var pendingTarget: WorkTarget?   // a switch made during a break or a pause
    public var breakKind: BreakKind?        // while on break, in overrun, or paused from them
    public var phaseStartedAt: Date?        // start of the open segment, or of the pause
    public var phaseEndsAt: Date?           // planned work end or scheduled break end; nil if open-ended
    public var breakDue: BreakKind?         // Mac: a chime break deferred until the next pause (Task 8)
    public var pomodorosCompleted: Int
    public var segments: [Segment]          // ordered by start
    public var settledThrough: Date?        // end of the latest settled segment
    public var pendingWalkAway: DateInterval?   // Task 8
    public var walkAwayOpen: Bool               // Task 8
    public var endedAt: Date?
    public var nextChime: Chime?
    public var nextTransitionAt: Date?      // Task 7
    public var lastEffectiveAt: Date?       // latest applied action
    public var isRunning: Bool { get }      // phase is working, onBreak, overrun or paused
    public var lockedFrom: Date? { get }    // start of the earliest unsettled segment; edits must end by then
    public static let idle: TimerSnapshot
  }
  public enum TimerEngine {
    public static func snapshot(actions: [TimerAction], now: Date) -> TimerSnapshot   // one session's actions
  }
  ```

**Replay.** Sort the actions by `(effectiveAt, recordedAt, id.uuidString)` and drop any with `effectiveAt > now`. For each action, first apply every time-based transition (R2–R4) due at or before the action's time, in time order, then apply the action. Finally apply transitions up to `now`. Segment IDs follow D2: `StableID.derive(from: sessionID, purpose: .segment, index: Int(start.millis))`. Drop zero-length segments. For now a segment is settled when it is closed; Tasks 7 and 8 refine that. `settledThrough` is the latest settled end. `nextChime` is `.workEnd` at the planned work end while working with the rhythm on, or `.breakEnd` at the scheduled end while on break.

**Rules for this task.** Action kinds not listed here are ignored until their task adds them. In this task the rhythm is "on" when `sessionPomodoro && targetPomodoro`.

| # | When | Then |
|---|---|---|
| R1 | `start` | Open work at t for the target. Rhythm on: `phaseEndsAt = t + work`. Rhythm off: suspended, with remaining = work. |
| R2 | working, rhythm on, planned end C ≤ time | `pomodorosCompleted += 1`. Close work at C. Open a break at C for the same target: long if the count is a multiple of `longBreakEvery`, otherwise short. Scheduled end = C + length. |
| R3 | on break, scheduled end E ≤ time | Close the break at E and open an overrun at E. |
| R4 | overrun, `time ≥ E + overrunAutoEnd` | Remove the overrun segment. Phase `.ended`, `endedAt = E`. |
| R5 | `back` on break or in overrun | Close the current segment at t. Open work at t with a fresh interval: rhythm on means `phaseEndsAt = t + work`. |
| R6 | `keepGoing` | Working, rhythm on, t < planned end: planned end += `keepGoingExtension`, with no split. On a chime-started (short or long) break with t < its scheduled end: remove the break, `pomodorosCompleted −= 1`, open work at the break's start C for the break's target, and set planned end = t + `keepGoingExtension`. On a manual break or in overrun: same as `back`. Otherwise: ignored. |
| R7 | `stop` | Close the current segment at t (an overrun is kept up to t). Phase `.ended`, `endedAt = t`. Every later action is ignored. |

- [ ] **Step 1: Write the test DSL** in `EngineScenario.swift`

```swift
struct Step: Sendable { var at: Double; var kind: TimerAction.Kind; var recordedAt: Double?; var zone: String }
func step(_ at: Double, _ kind: TimerAction.Kind, recordedAt: Double? = nil, zone: String = la) -> Step
func start(_ t: WorkTarget, session: Bool = true) -> TimerAction.Kind   // targetPomodoro: t.jobID == jobA
func switchTo(_ t: WorkTarget) -> TimerAction.Kind                      // targetPomodoro: t.jobID == jobA
let w = Stretch.Kind.work, b = Stretch.Kind.breakTime, o = Stretch.Kind.breakOverrun
let stopped = TimerAction.Kind.stop(reason: .user)

struct Seg: Equatable, Sendable, CustomStringConvertible {
  var from: Double; var to: Double?; var kind: Stretch.Kind; var target: String   // "A", "AX" or "B"
  init(_ from: Double, _ to: Double?, _ kind: Stretch.Kind, _ target: String)
}
struct Scenario: Sendable {
  static let sessionID = testID(900)
  var t0 = iso("2026-12-16T17:00:00Z")            // 09:00 in Los Angeles
  var steps: [Step]
  func actions() -> [TimerAction]                  // ids testID(1), testID(2)… in step order; deviceA
  func snapshot(at minute: Double) -> TimerSnapshot   // passes only the actions recorded by that minute
  func segs(_ s: TimerSnapshot) -> [Seg]           // minutes after t0
  func minute(_ d: Date?) -> Double?
}
struct EngineCase: Sendable, CustomTestStringConvertible {
  var name: String; var steps: [Step]; var now: Double
  var phase: Phase; var segs: [Seg]; var endsAt: Double?; var pomodoros: Int
  var testDescription: String { name }
}
func check(_ c: EngineCase)   // builds a Scenario and #expects phase, segs, minute(phaseEndsAt), pomodoros
```

- [ ] **Step 2: Write the failing tests** in `TimerEnginePomodoroTests.swift`

```swift
let s0 = step(0, start(A))
let pomodoroCases: [EngineCase] = [
  .init(name: "work counts toward the chime", steps: [s0], now: 10, phase: .working, segs: [Seg(0, nil, w, "A")], endsAt: 25, pomodoros: 0),
  .init(name: "the chime starts a short break", steps: [s0], now: 27, phase: .onBreak, segs: [Seg(0, 25, w, "A"), Seg(25, nil, b, "A")], endsAt: 30, pomodoros: 1),
  .init(name: "overrun after the break", steps: [s0], now: 33, phase: .overrun, segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, nil, o, "A")], endsAt: nil, pomodoros: 1),
  .init(name: "back ends the overrun", steps: [s0, step(34, .back)], now: 40, phase: .working, segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, 34, o, "A"), Seg(34, nil, w, "A")], endsAt: 59, pomodoros: 1),
  .init(name: "back ends a break early", steps: [s0, step(27, .back)], now: 28, phase: .working, segs: [Seg(0, 25, w, "A"), Seg(25, 27, b, "A"), Seg(27, nil, w, "A")], endsAt: 52, pomodoros: 1),
  .init(name: "back at the break's end leaves no overrun", steps: [s0, step(30, .back)], now: 31, phase: .working, segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, nil, w, "A")], endsAt: 55, pomodoros: 1),
  .init(name: "overrun still open at 29 minutes", steps: [s0], now: 59, phase: .overrun, segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, nil, o, "A")], endsAt: nil, pomodoros: 1),
  .init(name: "30 minutes of overrun ends the session at the break's end", steps: [s0], now: 60, phase: .ended, segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A")], endsAt: nil, pomodoros: 1),
  .init(name: "keep going before the chime extends without a split", steps: [s0, step(20, .keepGoing)], now: 28, phase: .working, segs: [Seg(0, nil, w, "A")], endsAt: 30, pomodoros: 0),
  .init(name: "keep going at the chime splits at the chime", steps: [s0, step(25, .keepGoing)], now: 28, phase: .working, segs: [Seg(0, 25, w, "A"), Seg(25, nil, w, "A")], endsAt: 30, pomodoros: 0),
  .init(name: "late keep going cancels the break (Q1)", steps: [s0, step(27, .keepGoing)], now: 28, phase: .working, segs: [Seg(0, 25, w, "A"), Seg(25, nil, w, "A")], endsAt: 32, pomodoros: 0),
  .init(name: "keep going in overrun acts as back (Q1)", steps: [s0, step(33, .keepGoing)], now: 34, phase: .working, segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, 33, o, "A"), Seg(33, nil, w, "A")], endsAt: 58, pomodoros: 1),
  .init(name: "the fourth break is long", steps: [s0, step(30, .back), step(60, .back), step(90, .back)], now: 116, phase: .onBreak, segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, 55, w, "A"), Seg(55, 60, b, "A"), Seg(60, 85, w, "A"), Seg(85, 90, b, "A"), Seg(90, 115, w, "A"), Seg(115, nil, b, "A")], endsAt: 130, pomodoros: 4),
  .init(name: "stop during work", steps: [s0, step(12, stopped)], now: 20, phase: .ended, segs: [Seg(0, 12, w, "A")], endsAt: nil, pomodoros: 0),
  .init(name: "stop during overrun keeps it up to the stop (Q5)", steps: [s0, step(40, stopped)], now: 41, phase: .ended, segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, 40, o, "A")], endsAt: nil, pomodoros: 1),
  .init(name: "actions after stop are ignored", steps: [s0, step(12, stopped), step(15, .back)], now: 20, phase: .ended, segs: [Seg(0, 12, w, "A")], endsAt: nil, pomodoros: 0),
  .init(name: "two backs in the same millisecond act once", steps: [s0, step(27, .back), step(27, .back)], now: 28, phase: .working, segs: [Seg(0, 25, w, "A"), Seg(25, 27, b, "A"), Seg(27, nil, w, "A")], endsAt: 52, pomodoros: 1),
  .init(name: "an action dated after now is ignored (Review Focus 2)", steps: [s0, step(12, stopped)], now: 10, phase: .working, segs: [Seg(0, nil, w, "A")], endsAt: 25, pomodoros: 0),
]

@Test(arguments: pomodoroCases) func pomodoroCycle(_ c: EngineCase) { check(c) }

@Test func settlingIdsAndChimes() {
  let scenario = Scenario(steps: [s0])
  let s = scenario.snapshot(at: 27)
  #expect(s.segments.map(\.isSettled) == [true, false])
  #expect(s.settledThrough == scenario.t0.addingTimeInterval(25 * 60))
  #expect(s.segments[1].id == StableID.derive(from: Scenario.sessionID, purpose: .segment, index: Int(scenario.t0.addingTimeInterval(25 * 60).millis)))
  #expect(s.nextChime == Chime(kind: .breakEnd, at: scenario.t0.addingTimeInterval(30 * 60)))
  #expect(TimerEngine.snapshot(actions: [], now: scenario.t0) == .idle)
}
```

- [ ] **Step 3: Run the tests and see them fail.** Expected: compile errors for `TimerEngine`.
- [ ] **Step 4: Implement `TimerSnapshot.swift` and `TimerEngine.swift`** to R1–R7. Keep the replay state in a private struct, with one method per action kind and one for advancing time.
- [ ] **Step 5: Run the tests and see them pass.**
- [ ] **Step 6: Commit:** "Core: add the timer engine's Pomodoro cycle"

---

### Task 6: Timer engine, part 2: switching, Pomodoro-off jobs, pause and manual breaks

**Files:**
- Modify: `Packages/Core/Sources/Core/Timer/TimerEngine.swift`
- Test: `Packages/Core/Tests/CoreTests/TimerEngineSwitchingTests.swift`

**Interfaces:**
- Consumes: `TimerEngine.snapshot`, `TimerSnapshot`, `EngineCase`, `check`, `step`, `start`, `switchTo` (Task 5).
- Produces: no new public API. Adds rules R8–R13.

| # | When | Then |
|---|---|---|
| R8 | `switchTarget` while working | Same target: ignored. Otherwise close at t and open work at t for the new target. Rhythm on → new target off (or session off): suspend, keeping `remaining = planned end − t`. Suspended → new target on (and session on): planned end = t + remaining. Otherwise keep the current state. |
| R9 | `switchTarget` on break, in overrun or paused | Set `pendingTarget`. The break keeps its target. The switch applies when work next starts (R5, R6, R13). |
| R10 | work starts after a break | Use `pendingTarget ?? target`. Fresh interval: rhythm on → planned end = t + work; off → suspended with remaining = work. When R6 cancels a chime break, the time from C to t stays on the break's target, and a pending target takes over at t as a switch (R8). |
| R11 | `takeBreak` while working | Close work at t. Open a manual break at t with scheduled end t + `shortBreak`. The interval in progress is abandoned: the count is unchanged and work after the break starts fresh (D11). Otherwise: ignored. |
| R12 | `pause` | Working: close at t and keep the remaining interval time. On break: close at t and keep the remaining break time. In overrun: close at t. Phase `.paused`. Otherwise: ignored. |
| R13 | `resume` | Paused from work: open work at t for `pendingTarget ?? target`, with planned end = t + remaining if the rhythm is on for that target, else suspended. Paused from a break: reopen the same break kind and target at t, with scheduled end t + remaining break. Paused from overrun: work with a fresh interval (R10). Otherwise: ignored. |

- [ ] **Step 1: Write the failing tests**

```swift
let switchingCases: [EngineCase] = [
  .init(name: "switching keeps the rhythm", steps: [step(0, start(A)), step(10, switchTo(AX))], now: 27, phase: .onBreak, segs: [Seg(0, 10, w, "A"), Seg(10, 25, w, "AX"), Seg(25, nil, b, "AX")], endsAt: 30, pomodoros: 1),
  .init(name: "a Pomodoro-off job has no chime", steps: [step(0, start(B))], now: 100, phase: .working, segs: [Seg(0, nil, w, "B")], endsAt: nil, pomodoros: 0),
  .init(name: "off job pauses the rhythm, switching back resumes it", steps: [step(0, start(A)), step(10, switchTo(B)), step(40, switchTo(A))], now: 50, phase: .working, segs: [Seg(0, 10, w, "A"), Seg(10, 40, w, "B"), Seg(40, nil, w, "A")], endsAt: 55, pomodoros: 0),
  .init(name: "a session without Pomodoro never chimes", steps: [step(0, start(A, session: false)), step(10, switchTo(AX))], now: 60, phase: .working, segs: [Seg(0, 10, w, "A"), Seg(10, nil, w, "AX")], endsAt: nil, pomodoros: 0),
  .init(name: "a switch during a break applies when work resumes", steps: [step(0, start(A)), step(27, switchTo(B)), step(32, .back)], now: 40, phase: .working, segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, 32, o, "A"), Seg(32, nil, w, "B")], endsAt: nil, pomodoros: 1),
  .init(name: "after a break, back to a Pomodoro job starts a full interval", steps: [step(0, start(A)), step(27, switchTo(B)), step(32, .back), step(50, switchTo(A))], now: 51, phase: .working, segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, 32, o, "A"), Seg(32, 50, w, "B"), Seg(50, nil, w, "A")], endsAt: 75, pomodoros: 1),
  .init(name: "paused time is not recorded", steps: [step(0, start(A)), step(10, .pause)], now: 15, phase: .paused, segs: [Seg(0, 10, w, "A")], endsAt: nil, pomodoros: 0),
  .init(name: "resume keeps the remaining interval", steps: [step(0, start(A)), step(10, .pause), step(20, .resume)], now: 21, phase: .working, segs: [Seg(0, 10, w, "A"), Seg(20, nil, w, "A")], endsAt: 35, pomodoros: 0),
  .init(name: "pause during a break keeps the remaining break", steps: [step(0, start(A)), step(27, .pause), step(40, .resume)], now: 41, phase: .onBreak, segs: [Seg(0, 25, w, "A"), Seg(25, 27, b, "A"), Seg(40, nil, b, "A")], endsAt: 43, pomodoros: 1),
  .init(name: "resume after pausing an overrun starts work", steps: [step(0, start(A)), step(35, .pause), step(50, .resume)], now: 51, phase: .working, segs: [Seg(0, 25, w, "A"), Seg(25, 30, b, "A"), Seg(30, 35, o, "A"), Seg(50, nil, w, "A")], endsAt: 75, pomodoros: 1),
  .init(name: "a manual break abandons the interval", steps: [step(0, start(A)), step(10, .takeBreak), step(15, .back)], now: 16, phase: .working, segs: [Seg(0, 10, w, "A"), Seg(10, 15, b, "A"), Seg(15, nil, w, "A")], endsAt: 40, pomodoros: 0),
  .init(name: "a manual break without Pomodoro uses the short-break length", steps: [step(0, start(B)), step(50, .takeBreak)], now: 57, phase: .overrun, segs: [Seg(0, 50, w, "B"), Seg(50, 55, b, "B"), Seg(55, nil, o, "B")], endsAt: nil, pomodoros: 0),
  .init(name: "a switch while paused applies on resume", steps: [step(0, start(A)), step(10, .pause), step(12, switchTo(B)), step(20, .resume)], now: 21, phase: .working, segs: [Seg(0, 10, w, "A"), Seg(20, nil, w, "B")], endsAt: nil, pomodoros: 0),
  .init(name: "switching to the same target does not split", steps: [step(0, start(A)), step(10, switchTo(A))], now: 12, phase: .working, segs: [Seg(0, nil, w, "A")], endsAt: 25, pomodoros: 0),
  .init(name: "same-millisecond pause, resume, resume (Review Focus 1)", steps: [step(0, start(A)), step(10, .pause), step(10, .resume), step(10, .resume)], now: 11, phase: .working, segs: [Seg(0, 10, w, "A"), Seg(10, nil, w, "A")], endsAt: 25, pomodoros: 0),
  .init(name: "keep going after a switch during the break", steps: [step(0, start(A)), step(26, switchTo(B)), step(27, .keepGoing)], now: 28, phase: .working, segs: [Seg(0, 25, w, "A"), Seg(25, 27, w, "A"), Seg(27, nil, w, "B")], endsAt: nil, pomodoros: 0),
]
@Test(arguments: switchingCases) func switchingAndPausing(_ c: EngineCase) { check(c) }
```

- [ ] **Step 2: Run the tests and see them fail.** Run `swift test --package-path Packages/Core --filter switchingAndPausing`. Expected: most cases fail.
- [ ] **Step 3: Implement R8–R13.**
- [ ] **Step 4: Run all the tests and see them pass.**
- [ ] **Step 5: Commit:** "Core: add switching, Pomodoro-off jobs, pause and manual breaks"

---

### Task 7: Timer engine, part 3: day splits, daylight saving, settling and saving segments

**Files:**
- Modify: `Packages/Core/Sources/Core/Timer/TimerEngine.swift`
- Create: `Packages/Core/Sources/Core/Timer/Materialize.swift`
- Test: `Packages/Core/Tests/CoreTests/TimerEngineDayTests.swift`, `TimerEngineStabilityTests.swift`

**Interfaces:**
- Consumes: Tasks 2, 4, 5 and 6.
- Produces:
  ```swift
  extension TimerEngine {
    /// The effective time to record for a new action: min(now, max(proposed, settledThrough, lastEffectiveAt)).
    public static func clamp(_ proposed: Date, snapshot: TimerSnapshot, now: Date) -> Date
  }
  extension Stretch {
    /// A settled segment saved as a stretch: source .timer, not edited, meta created at `now` by `device`.
    public init?(settled segment: Segment, price: Price, now: Date, device: DeviceID)   // nil unless settled and closed
  }
  ```

| # | Rule |
|---|---|
| R14 | Each segment splits at local day boundaries (`LocalTime.splitAtDayBoundaries`) in its zone. A segment's zone is the zone of the action that opened it. A segment opened by a time transition uses the latest action's zone. Each piece gets its own ID from its own start (D2) and inherits the flags. |
| R15 | A piece is settled when it is closed and either its segment is settled, or its segment is an open, non-pending **work** segment and the piece is not the last one. Pieces of an open break, overrun or pending segment stay unsettled. |
| R16 | `nextTransitionAt` is the earliest of: the planned work end, the scheduled break end, overrun end + `overrunAutoEnd`, and (while running and not paused) the next local day boundary of the open segment. It is `nil` when paused, ended or idle. |

- [ ] **Step 1: Write the failing tests** in `TimerEngineDayTests.swift`

```swift
@Suite struct TimerEngineDayTests {
  @Test func workAcrossMidnightSplitsIntoASettledPieceAndAnOpenOne() {
    let sc = Scenario(t0: iso("2026-12-17T07:50:00Z"), steps: [step(0, start(B))])
    let s = sc.snapshot(at: 30)
    #expect(sc.segs(s) == [Seg(0, 10, w, "B"), Seg(10, nil, w, "B")])
    #expect(s.segments.map(\.isSettled) == [true, false])
    #expect(s.settledThrough == iso("2026-12-17T08:00:00Z"))
    #expect(s.nextTransitionAt == iso("2026-12-18T08:00:00Z"))
  }
  @Test func breakPiecesStayUnsettledWhileTheBreakIsOpen() {
    let sc = Scenario(t0: iso("2026-12-17T07:32:00Z"), steps: [step(0, start(A))])
    let s = sc.snapshot(at: 29)                     // break 07:57–08:02, split at 08:00
    #expect(sc.segs(s) == [Seg(0, 25, w, "A"), Seg(25, 28, b, "A"), Seg(28, nil, b, "A")])
    #expect(s.segments.map(\.isSettled) == [true, false, false])
  }
  @Test func daylightSavingUsesRealElapsedTime() {
    let spring = Scenario(t0: iso("2026-03-08T09:30:00Z"), steps: [step(0, start(B)), step(60, stopped)])
    #expect(spring.snapshot(at: 61).segments.map { Millis.between($0.start, $0.end!) } == [3_600_000])
    let fall = Scenario(t0: iso("2026-11-01T07:30:00Z"), steps: [step(0, start(B)), step(120, stopped)])
    #expect(fall.snapshot(at: 121).segments.count == 1)
  }
  @Test func santiagoSplitsWhereItsDayReallyStarts() {
    let sc = Scenario(t0: iso("2026-09-06T03:30:00Z"), steps: [step(0, start(B), zone: "America/Santiago"), step(60, stopped, zone: "America/Santiago")])
    #expect(sc.snapshot(at: 61).segments.map(\.start) == [iso("2026-09-06T03:30:00Z"), iso("2026-09-06T04:00:00Z")])
  }
  @Test func zoneComesFromTheOpeningAction() {
    let sc = Scenario(steps: [step(0, start(B)), step(30, switchTo(AX), zone: "America/New_York")])
    #expect(sc.snapshot(at: 31).segments.map(\.timeZoneID) == [la, "America/New_York"])
  }
  @Test func seventyTwoHourForgottenTimer() {          // Review Focus 3
    let sc = Scenario(steps: [step(0, start(B))])
    let s = sc.snapshot(at: 72 * 60)
    #expect(s.segments.count == 4)
    #expect(s.segments.map(\.isSettled) == [true, true, true, false])
  }
  @Test func nextTransitionTimes() {
    let a = Scenario(steps: [step(0, start(A))])
    #expect(a.minute(a.snapshot(at: 10).nextTransitionAt) == 25)
    #expect(a.minute(a.snapshot(at: 33).nextTransitionAt) == 60)
  }
  @Test func clampAndMaterialize() throws {
    let sc = Scenario(steps: [step(0, start(A))])
    let s = sc.snapshot(at: 27)
    let t = { sc.t0.addingTimeInterval($0 * 60) }
    #expect(TimerEngine.clamp(t(20), snapshot: s, now: t(27)) == t(25))
    #expect(TimerEngine.clamp(t(30), snapshot: s, now: t(27)) == t(27))
    let stretch = try #require(Stretch(settled: s.segments[0], price: Price(hourlyRate: 40, paid: true), now: t(27), device: deviceA))
    #expect(Stretch(settled: s.segments[1], price: Price(hourlyRate: 40, paid: true), now: t(27), device: deviceA) == nil)
    #expect(s.lockedFrom == t(25))
    #expect(stretch.id == s.segments[0].id && stretch.source == .timer && !stretch.edited && stretch.millis == 1_500_000)
  }
}
```

- [ ] **Step 2: Write the property test** in `TimerEngineStabilityTests.swift`. Settled pieces never change (D3).

```swift
let stabilityScenarios: [Scenario] = (pomodoroCases + switchingCases).map { Scenario(steps: $0.steps) } + [
  Scenario(t0: iso("2026-12-17T07:50:00Z"), steps: [step(0, start(B)), step(30, switchTo(A)), step(70, .back)]),
  Scenario(t0: iso("2026-12-17T07:32:00Z"), steps: [step(0, start(A)), step(27, .keepGoing), step(40, stopped)]),
]
@Test(arguments: stabilityScenarios)
func settledPiecesNeverChange(_ sc: Scenario) throws {
  let actions = sc.actions()
  let last = try #require(actions.last)
  let final = TimerEngine.snapshot(actions: actions, now: last.recordedAt.addingTimeInterval(86_400))
  for k in 1..<actions.count {
    let before = TimerEngine.snapshot(actions: Array(actions[..<k]), now: actions[k].recordedAt)
    #expect(actions[k].effectiveAt >= (before.settledThrough ?? .distantPast), "scenario breaks the clamp")
    for piece in before.segments where piece.isSettled {
      #expect(final.segments.contains(piece), "settled \(piece) changed after action \(k)")
    }
  }
  #expect(Set(final.segments.map(\.id)).count == final.segments.count)
}
```

Drop any pomodoro or switching case whose steps break the clamp, with a comment saying which. As listed, none do.

- [ ] **Step 3: Run the tests and see them fail.**
- [ ] **Step 4: Implement R14–R16, `lockedFrom`, `clamp` and `Stretch.init(settled:…)`.** Split pieces in a post-processing pass after replay.
- [ ] **Step 5: Run all the tests and see them pass.**
- [ ] **Step 6: Commit:** "Core: split segments at local midnight and settle them"

---

### Task 8: Mac activity rules and walk-away

**Files:**
- Create: `Packages/Core/Sources/Core/Timer/ActivityRules.swift`
- Modify: `Packages/Core/Sources/Core/Timer/TimerEngine.swift`
- Test: `Packages/Core/Tests/CoreTests/ActivityRulesTests.swift`, `TimerEngineWalkAwayTests.swift`
- Modify: `TimerEngineStabilityTests.swift` (add the walk-away scenarios)

**Interfaces:**
- Consumes: `TimerSnapshot` (including `breakDue`, `breakKind`, `walkAwayOpen`, `pendingWalkAway`), `ActivitySettings`, the test DSL.
- Produces:
  ```swift
  public enum ActivityRules {
    public struct Decision: Hashable, Sendable { public var kind: TimerAction.Kind; public var effectiveAt: Date }
    public static func decide(snapshot: TimerSnapshot, lastInput: Date?, now: Date, settings: ActivitySettings) -> Decision?
  }
  ```

Engine rules (spec §5.3, D7, D8):

| # | When | Then |
|---|---|---|
| R17 | `deferBreakWhileActive` at t, on a chime-started break that began at t | Remove the break and `pomodorosCompleted −= 1`. Open work at t (same target) with `breakDue` = that break kind and no planned end. Otherwise: ignored. |
| R18 | `startBreak` while working with `breakDue` (also `takeBreak` in that state) | `pomodorosCompleted += 1`. Close work at t and open the due break kind at t, with scheduled end t + its length. Clear `breakDue`. While `breakDue` is set, pause and resume keep it. A switch to a Pomodoro-off target clears it and suspends the rhythm with 0 remaining, so switching back to a Pomodoro job chimes at once. |
| R19 | `markIdle` at L, while working without `breakDue` and with no pending segment open | Close at L and open work at L with `walkAwayPending`. If an earlier pending range is still unanswered, it becomes work with `needsReview`. |
| R20 | A pending segment closes, still pending, at `markReturned`, at the chime, or at any action that closes the current segment | After `markReturned`, open normal work at t for the same target. |
| R21 | `resolveWalkAway`, applied to the latest closed, unanswered range [a, e] | `keepAsWork`: normal work. `makeBreak`: a break [a, min(a + shortBreak, e)] plus an overrun [a + shortBreak, e] if longer, same target, no Pomodoro credit (Q4). `drop`: removed. Ignored while the range is still open. |
| R22 | The session ends (stop or auto-end) | Unanswered ranges become work with `needsReview`. The snapshot exposes `pendingWalkAway` (closed and unanswered) and `walkAwayOpen`. |

`ActivityRules.decide` takes the first match:

| # | Snapshot | Decision |
|---|---|---|
| A1 | on a chime-started break that began at C, `now − C ≤ chimeDecisionGrace`, `lastInput ≥ C − activeAtChimeWindow` | `deferBreakWhileActive` at C |
| A2 | working with `breakDue` since C (`phaseStartedAt`), and `lastInput` is nil or `now − lastInput ≥ breakAfterPause` | `startBreak` at `max(lastInput ?? C, C)` |
| A3 | overrun since E, `lastInput > E` | `back` at `lastInput` |
| A4 | working, no `breakDue`, not `walkAwayOpen`, `lastInput` set, `now − lastInput ≥ walkAwayAfter` | `markIdle` at `max(lastInput, phaseStartedAt)` |
| A5 | working, `walkAwayOpen`, `lastInput >` the open pending segment's start | `markReturned` at `lastInput` |
| — | anything else, including input during a break before its chime | `nil` |

A1 looks back from the chime: "still working" means input in the 30 s before it. The 5 s grace only covers the once-a-second polling. Compare durations in whole milliseconds (D1).

- [ ] **Step 1: Write the failing `ActivityRulesTests`**

Build snapshots with `Scenario`, since they are real engine output, and call `decide`. `C` = minute 25 of `Scenario(steps: [step(0, start(A))])`.

```swift
@Suite struct ActivityRulesTests {
  let sc = Scenario(steps: [step(0, start(A))])
  func t(_ m: Double) -> Date { sc.t0.addingTimeInterval(m * 60) }
  func decide(_ s: TimerSnapshot, input: Double?, now: Double) -> ActivityRules.Decision? {
    ActivityRules.decide(snapshot: s, lastInput: input.map(t), now: t(now), settings: .standard)
  }
  @Test func defersTheBreakWhenTypingAtTheChime() {
    #expect(decide(sc.snapshot(at: 25 + 1.0 / 60), input: 25 - 10.0 / 60, now: 25 + 1.0 / 60) == .init(kind: .deferBreakWhileActive, effectiveAt: t(25)))
  }
  @Test func noDeferAfter45SecondsQuietOrWhenLate() {
    #expect(decide(sc.snapshot(at: 25 + 1.0 / 60), input: 25 - 45.0 / 60, now: 25 + 1.0 / 60) == nil)
    #expect(decide(sc.snapshot(at: 27), input: 25.5, now: 27) == nil)   // evaluated 2 min late (Mac was asleep)
  }
  @Test func deferredBreakStartsAfterA60SecondPauseBackdated() {
    let deferred = Scenario(steps: [step(0, start(A)), step(25, .deferBreakWhileActive, recordedAt: 25 + 1.0 / 60)])
    #expect(decide(deferred.snapshot(at: 29 + 5.0 / 60), input: 28, now: 29 + 5.0 / 60) == .init(kind: .startBreak, effectiveAt: t(28)))
    #expect(decide(deferred.snapshot(at: 28 + 59.0 / 60), input: 28, now: 28 + 59.0 / 60) == nil)
    #expect(decide(deferred.snapshot(at: 25 + 55.0 / 60), input: 25 - 10.0 / 60, now: 25 + 55.0 / 60) == .init(kind: .startBreak, effectiveAt: t(25)))
  }
  @Test func inputDuringABreakDoesNotEndIt() { #expect(decide(sc.snapshot(at: 28), input: 27.5, now: 28) == nil) }
  @Test func firstInputAfterTheBreakEndsTheOverrun() {
    #expect(decide(sc.snapshot(at: 32), input: 32, now: 32 + 1.0 / 60) == .init(kind: .back, effectiveAt: t(32)))
  }
  @Test func walkAwayAfterTenQuietMinutesOnAnyJob() {
    let off = Scenario(steps: [step(0, start(B))])
    #expect(decide(off.snapshot(at: 30 + 5.0 / 60), input: 20, now: 30 + 5.0 / 60) == .init(kind: .markIdle, effectiveAt: t(20)))
    #expect(decide(off.snapshot(at: 29 + 59.0 / 60), input: 20, now: 29 + 59.0 / 60) == nil)
  }
  @Test func returnEndsTheIdleRange() {
    let idle = Scenario(steps: [step(0, start(B)), step(20, .markIdle, recordedAt: 30)])
    #expect(decide(idle.snapshot(at: 45), input: 45, now: 45 + 1.0 / 60) == .init(kind: .markReturned, effectiveAt: t(45)))
  }
}
```

- [ ] **Step 2: Write the failing `TimerEngineWalkAwayTests`**

```swift
let awaySteps = [step(0, start(B)), step(20, .markIdle, recordedAt: 30), step(45, .markReturned)]
let walkAwayCases: [EngineCase] = [
  .init(name: "keep it as work", steps: awaySteps + [step(46, .resolveWalkAway(choice: .keepAsWork))], now: 50, phase: .working, segs: [Seg(0, 20, w, "B"), Seg(20, 45, w, "B"), Seg(45, nil, w, "B")], endsAt: nil, pomodoros: 0),
  .init(name: "make it a break (Q4)", steps: awaySteps + [step(46, .resolveWalkAway(choice: .makeBreak))], now: 50, phase: .working, segs: [Seg(0, 20, w, "B"), Seg(20, 25, b, "B"), Seg(25, 45, o, "B"), Seg(45, nil, w, "B")], endsAt: nil, pomodoros: 0),
  .init(name: "drop it", steps: awaySteps + [step(46, .resolveWalkAway(choice: .drop))], now: 50, phase: .working, segs: [Seg(0, 20, w, "B"), Seg(45, nil, w, "B")], endsAt: nil, pomodoros: 0),
  .init(name: "a chime during the idle time", steps: [step(0, start(A)), step(5, .markIdle, recordedAt: 15), step(40, .back), step(41, .resolveWalkAway(choice: .makeBreak))], now: 42, phase: .working, segs: [Seg(0, 5, w, "A"), Seg(5, 10, b, "A"), Seg(10, 25, o, "A"), Seg(25, 30, b, "A"), Seg(30, 40, o, "A"), Seg(40, nil, w, "A")], endsAt: 65, pomodoros: 1),
  .init(name: "deferred break starts on the pause", steps: [step(0, start(A)), step(25, .deferBreakWhileActive, recordedAt: 25 + 1.0 / 60), step(27, .startBreak, recordedAt: 28)], now: 29, phase: .onBreak, segs: [Seg(0, 25, w, "A"), Seg(25, 27, w, "A"), Seg(27, nil, b, "A")], endsAt: 32, pomodoros: 1),
]
@Test(arguments: walkAwayCases) func walkAway(_ c: EngineCase) { check(c) }

@Test func unansweredRangeIsPendingThenFlaggedAtStop() {
  let pending = Scenario(steps: awaySteps)
  let s = pending.snapshot(at: 46)
  #expect(s.pendingWalkAway == DateInterval(start: pending.t0.addingTimeInterval(1200), end: pending.t0.addingTimeInterval(2700)))
  #expect(s.segments.map(\.isSettled) == [true, false, false])
  #expect(s.lockedFrom == pending.t0.addingTimeInterval(1200))   // no hand-made stretch can land in the open question
  let ended = Scenario(steps: awaySteps + [step(50, stopped)]).snapshot(at: 51)
  #expect(ended.segments.map(\.needsReview) == [false, true, false])
  #expect(ended.pendingWalkAway == nil)
}
```

Add `Scenario(steps: awaySteps + [step(46, .resolveWalkAway(choice: .makeBreak))])` and the "chime during the idle time" steps to `stabilityScenarios`.

- [ ] **Step 3: Run the tests and see them fail.**
- [ ] **Step 4: Implement R17–R22 and `ActivityRules.decide`.**
- [ ] **Step 5: Run all the tests and see them pass,** the stability property included.
- [ ] **Step 6: Commit:** "Core: add Mac activity rules and walk-away"

---

### Task 9: Timesheet edits and undo

**Files:**
- Create: `Packages/Core/Sources/Core/Timesheet/StretchFields.swift`, `Timesheet.swift`
- Test: `Packages/Core/Tests/CoreTests/TimesheetTests.swift`

**Interfaces:**
- Consumes: `Stretch`, `RateBook`, `Pricing`, `LocalTime.splitAtDayBoundaries`, `DeviceID`.
- Produces:
  ```swift
  extension Stretch {
    public enum Field: String, CaseIterable, Hashable, Sendable, Codable {
      case start, end, jobID, projectID, subTaskID, kind, paid, hourlyRate, rateSetByHand, timeZoneID, source, sessionID, edited, needsReview, deletedAt }   // 15 cases
    /// Canonical text: instants ISO 8601 UTC with milliseconds; decimals `description`; Bools "true"/"false"; UUIDs uppercase; nil → nil.
    public func value(of field: Field) -> String?
    public func hasSameContent(as other: Stretch) -> Bool   // every Field equal (meta timestamps ignored)
  }
  public struct FieldDiff: Hashable, Sendable { public var field: Stretch.Field; public var old: String?; public var new: String? }
  public struct StretchChange: Hashable, Sendable { public var before: Stretch?; public var after: Stretch
    public var diffs: [FieldDiff] { get } }   // changed fields, in Field.allCases order
  public struct TrimNotice: Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable { case trimmed, split, removed }
    public var kind: Kind; public var stretchID: UUID; public var before: Stretch }
  public struct ChangeSet: Hashable, Sendable { public var id: UUID; public var changes: [StretchChange]; public var notices: [TrimNotice] }
  public enum TimesheetEdit: Hashable, Sendable {
    case setTimes(id: UUID, start: Date, end: Date)
    case split(id: UUID, at: Date)
    case merge(first: UUID, second: UUID)
    case move(id: UUID, to: WorkTarget)
    case setKind(id: UUID, kind: Stretch.Kind)                   // .work or .breakTime only
    case add(target: WorkTarget, kind: Stretch.Kind, start: Date, end: Date, timeZoneID: String)
    case setRate(id: UUID, hourlyRate: Decimal?)                 // by hand; nil = no rate
    case delete(id: UUID)
    case restore(id: UUID)
  }
  public enum TimesheetError: Error, Hashable, Sendable {
    case notFound, endNotAfterStart, endInFuture, overlapsRunningTimer, invalidKind
    case cannotMerge(MergeProblem)
    public enum MergeProblem: String, Hashable, Sendable { case notTouching, differentTarget, differentKind, differentRate, crossesMidnight }
  }
  public struct EditContext: Sendable {
    public var rates: RateBook; public var breaksPaid: [UUID: Bool]   // by job ID; missing = false
    public var lockedFrom: Date?       // the running timer's unsettled time starts here
    public var now: Date; public var device: DeviceID; public var makeID: @Sendable () -> UUID
  }
  public enum Timesheet {
    public static func apply(_ edit: TimesheetEdit, to stretches: [Stretch], context: EditContext) throws -> ChangeSet
    public static func undo(_ changeSet: ChangeSet, current: [Stretch], context: EditContext) -> ChangeSet
  }
  ```

Rules (spec §5.6, D6, Q2, Q3):
- Validate first. Unknown ID → `.notFound`. `end ≤ start` → `.endNotAfterStart`. `end > now` → `.endInFuture`. `end > lockedFrom` → `.overlapsRunningTimer`. `setKind(.breakOverrun)` → `.invalidKind`. Deleted stretches are ignored except by `restore`.
- **No overlaps.** After `setTimes`, `add` or `restore` gives the edited stretch E the range [s, e], fix each live neighbor N that overlaps it:
  - If N is inside [s, e], tombstone it (`.removed`).
  - If N contains [s, e], split it: N keeps its ID over [N.start, s], and a new piece from `makeID` covers [e, N.end] (`.split`).
  - Otherwise trim N's overlapping side (`.trimmed`).
  - Each changed neighbor gets `edited = true` and a `TrimNotice`.
- **Midnight.** If E crosses a local day boundary, it splits. The first piece keeps E's ID, and the later pieces get `makeID` IDs.
- **Pricing** (D6). `paid` is worked out from the rate and the job's current breaks switch: work → `rate != nil`, break → `rate != nil && breaksPaid[job]`, overrun → false. Hand edits never apply the break cap (Q3). Per edit:
  - `setTimes` re-prices at the new start, but only when the start changes and `rateSetByHand` is false. An end-only edit, or any edit to a hand-set stretch, keeps the rate and `paid`. Midnight pieces copy the resulting price and flag.
  - `split` copies the rate, `paid` and the flag to both halves. `merge` sets `rateSetByHand` when either stretch has it. `delete` and `restore` keep the price, and so does a neighbor that an edit trims or splits.
  - `move` re-prices at the stretch's start for the new target and clears `rateSetByHand`, but only when the job or project changes. A move that changes only the sub-task keeps the rate, `paid` and the flag.
  - `setKind` recomputes `paid` from the stored rate and leaves the rate and the flag alone.
  - `setRate` stores the rate (nil = none), sets `rateSetByHand`, recomputes `paid` and marks the stretch edited. Setting the same rate again on a hand-set stretch changes nothing.
  - `add` prices like a new stretch, with `source = .manual`, `edited = false` and `rateSetByHand = false`.
- **Merge.** Allowed only when `first.end == second.start` and target, kind, rate and paid match, and the result stays within one local day. First keeps its ID and takes `second.end`. Second is tombstoned. Otherwise throw `.cannotMerge` with the first problem found.
- Every changed stretch gets `meta.touch(at: now, by: device)`. User-edited stretches get `edited = true`. A delete sets `meta.deletedAt = now`. `changes` lists the edited stretch first, then the others by start.
- **ID order.** Call `makeID` first for `ChangeSet.id`, then for each new stretch in the order it is created: the added stretch, then split-off neighbor pieces, then midnight pieces.
- **Undo** returns a new change set. Each `after` restores the earlier `before` content, touched at `now`. A stretch the change set created is tombstoned. Each `before` is the current value.

- [ ] **Step 1: Write the failing tests**

Fixture day (`la`, Dec 16): `at("HH:mm")` gives that local time on Dec 16 in Los Angeles (UTC = local + 8 h). `s1` A work 09:00–10:00, `s2` B work 10:00–11:00, `s3` A break 11:00–11:30. Rates: A 40 from the beginning and 50 from 10:30. B 24. `breaksPaid = [jobA: true, jobB: false]`. `now = 2026-12-17T20:00:00Z` (noon on Dec 17, so every edit in these tests, the midnight one included, is in the past). Add `sequentialIDs(from: 101) -> @Sendable () -> UUID` to `Fixtures.swift`. It is backed by a `Mutex` from the Synchronization module and hands out `testID(101)`, `testID(102)` and so on. Tests:

```swift
@Test func extendingTrimsTheNextStretch() throws {
  let cs = try Timesheet.apply(.setTimes(id: s1.id, start: s1.start, end: at("10:15")), to: day, context: ctx)
  #expect(cs.changes.map(\.after.id) == [s1.id, s2.id])
  #expect(cs.changes[1].after.start == at("10:15") && cs.changes[1].after.edited)
  #expect(cs.notices.map(\.kind) == [.trimmed])
  #expect(cs.changes[0].after.hourlyRate == 40)                 // an end-only edit keeps the rate
  #expect(cs.changes[0].diffs == [FieldDiff(field: .end, old: "2026-12-16T18:00:00.000Z", new: "2026-12-16T18:15:00.000Z"),
                                   FieldDiff(field: .edited, old: "false", new: "true")])
}
@Test func addingInsideAStretchSplitsIt() throws {
  let cs = try Timesheet.apply(.add(target: B, kind: .work, start: at("09:20"), end: at("09:40"), timeZoneID: la), to: day, context: ctx)
  let manual = try #require(cs.changes.first?.after)
  #expect(manual.id == testID(102) && manual.source == .manual && manual.hourlyRate == 24 && manual.paid && !manual.edited)
  #expect(cs.changes.contains { $0.after.id == s1.id && $0.after.end == at("09:20") })
  #expect(cs.changes.contains { $0.after.id == testID(103) && $0.after.start == at("09:40") && $0.after.end == at("10:00") })
  #expect(cs.notices.map(\.kind) == [.split])
}
```

Also write these, each with the same exactness:
- `coveringANeighborRemovesIt`: s1 becomes 09:00–11:00, and s2 gets `deletedAt == now` with notice `.removed`.
- `splitKeepsRate`: split s1 at 09:30 gives `testID(102)` over 09:30–10:00 at rate 40, both edited.
- `mergeRules`: s1 with s2 throws `.cannotMerge(.differentTarget)`. Splitting s1 and then merging the pieces gives back 09:00–10:00, with the second piece tombstoned.
- `moveReprices`: s2 moved to A takes rate 40, since it starts at 10:00 before A's 10:30 change. A B stretch from 11:45 to 12:15, added to the day for this test only, moved to A takes 50.
- `setKindRecomputesPaid`: s1 to a break is paid (A pays breaks). s2 to a break is unpaid with its rate of 24 kept.
- `endPastMidnightSplits`: s2's end set to 2026-12-17T08:30:00Z gives s2 10:00–00:00 plus a `testID(102)` piece 00:00–00:30.
- `validation`: each error case above.
- `deleteThenRestoreTrimsWhatWasAddedSince`.
- `undoRestoresEverything`: after the add test's change set, `undo` gives s1 its original content (`hasSameContent`), and both new stretches are tombstoned.
- Start re-pricing, `setRate` and the hand-set flag (D6, Q2) are covered by these tests in `TimesheetTests`: `movingTheStartRepricesAtTheNewStart`, `changingOnlyTheEndKeepsTheRateAcrossARateChange`, `midnightPiecesInheritTheNewPrice`, `aBackdatedRatePeriodLeavesASavedStretchAlone`, `setRateOnWorkAndBreaks`, `setRateOnAnOverrunStaysUnpaid`, `settingTheSameRateChangesNothing`, `setRateMarksTheRateAsSetByHand`, `startEditKeepsAHandSetRate`, `moveToAnotherJobClearsAHandSetRate`, `subTaskOnlyMoveKeepsTheStoredRate`, `piecesAndMergesKeepAHandSetRate`, `undoOfSetRateRestoresRateBookPricing` and `rateSetByHandIsAField`.

- [ ] **Step 2: Run the tests and see them fail.**
- [ ] **Step 3: Implement `StretchFields.swift` and `Timesheet.swift`.**
- [ ] **Step 4: Run the tests and see them pass.**
- [ ] **Step 5: Commit:** "Core: add timesheet edits, overlap trimming and undo"

---

### Task 10: Sync conflict rules

**Files:**
- Create: `Packages/Core/Sources/Core/Sync/FieldMerge.swift`, `RunningTimerConflict.swift`
- Modify: `Packages/Core/Sources/Core/Timer/TimerEngine.swift` (rules R23–R24)
- Create: `Packages/Core/Tests/CoreTests/Support/SimulatedDevice.swift`
- Test: `Packages/Core/Tests/CoreTests/FieldMergeTests.swift`, `RunningTimerConflictTests.swift`

**Interfaces:**
- Consumes: `Stretch.Field`, `value(of:)` (Task 9); `TimerAction`, `TimerEngine` (Tasks 3, 5); `StableID` (Task 1).
- Produces:
  ```swift
  public struct FieldStamp: Hashable, Comparable, Sendable, Codable { public var at: Date; public var device: DeviceID }  // (at, device) order
  public protocol FieldMergeable: Hashable, Sendable {
    associatedtype Field: Hashable, CaseIterable, Sendable
    static func copy(_ field: Field, from source: Self, into target: inout Self)
    func value(of field: Field) -> String?
    // As built, the protocol also has `linkedFields` and `mergeRepair` (Drew's Q11, see D10): FieldMerge.swift.
  }
  extension Stretch: FieldMergeable {}
  public struct Versioned<Value: FieldMergeable>: Hashable, Sendable { public var value: Value; public var stamps: [Value.Field: FieldStamp] }
  public struct LostValue<Field: Hashable & Sendable>: Hashable, Sendable { public var field: Field; public var value: String?; public var stamp: FieldStamp }
  public enum FieldMerge {
    public static func merge<V: FieldMergeable>(_ a: Versioned<V>, _ b: Versioned<V>) -> (merged: Versioned<V>, lost: [LostValue<V.Field>])
  }
  public struct SessionSummary: Hashable, Sendable { public var sessionID: UUID; public var startedAt: Date; public var endedAt: Date? }
  public struct RunningTimerResolution: Hashable, Sendable {
    public var winner: UUID; public var loser: UUID; public var cut: Date
    public var actions: [TimerAction]       // [stop(.superseded) in the loser at cut, flagNeedsReview in the winner at its start]
    public var stretchUpdates: [Stretch] }
  public enum RunningTimerConflict {
    public static func resolve(_ a: SessionSummary, _ b: SessionSummary, stretches: [Stretch],
                               device: DeviceID, timeZoneID: String, now: Date) -> RunningTimerResolution?
  }
  ```

Rules (spec §6, D10):
- **Merge.** For each field, the greater stamp wins, and a missing stamp loses to any stamp. Equal stamps with different values go to the greater `value(of:)` text, so `merge(a, b) == merge(b, a)`. When the values differ, the losing value goes in `lost`, in `Field.allCases` order. The merged stamp is the winner's. Superseded in part by Drew's Q11 (D10): as built, the linked fields merge as one set, and a repair flags `needsReview` when the merged end isn't after the start. See FieldMerge.swift.
- **Two timers.** If the sessions overlap (the earlier one has no end, or ends after the later one starts), the later start wins. On a tie, the greater `sessionID.uuidString` wins. `cut` = the winner's start.
  - Stop action ID: `StableID.derive(from: loser, purpose: .syntheticAction, index: 1)`.
  - Flag action ID: `StableID.derive(from: winner, purpose: .syntheticAction, index: 2)`.
  - Index 0 is reserved for phase 2's overrun-timeout stop.
  - `stretchUpdates`: the loser's live stretches that start at or after `cut` are tombstoned with `needsReview`. One that spans `cut` ends at `cut` with `needsReview`. One that ends exactly at `cut` gets `needsReview`. The winner's earliest live stretch gets `needsReview`. All are touched at `now` by `device`.
  - Returns `nil` if the sessions don't overlap.
- **Engine.** R23: `stop(reason: .superseded)` behaves like `stop` and flags the segment it closes `needsReview`. R24: `flagNeedsReview` flags the segment that contains, or starts at, its effective time. It never splits anything.

- [ ] **Step 1: Write the simulated-device helper and the failing tests**

```swift
struct SimulatedDevice {
  let id: DeviceID
  var records: [UUID: Versioned<Stretch>] = [:]
  var lost: [LostValue<Stretch.Field>] = []
  mutating func create(_ s: Stretch, at: Date)                              // stamps every field
  mutating func edit(_ id: UUID, at: Date, _ change: (inout Stretch) -> Void)  // stamps the fields whose value(of:) changed
  static func sync(_ a: inout SimulatedDevice, _ b: inout SimulatedDevice)  // merge both ways; both end with equal records
}
```

Write these tests. Each one creates s1 on device A, syncs both devices, and then edits:
- `differentFieldsBothSurvive`: A edits `end` at 10:00 and B edits `jobID` at 10:01. After sync both are kept and nothing is lost.
- `sameFieldLaterEditWins`: A sets end 10:15 at 10:00 and B sets end 10:20 at 10:05. Both devices end with 10:20, and each device's `lost` has 10:15 with A's stamp.
- `mergeIsCommutative`: for three fixed pairs, `merge(a, b).merged == merge(b, a).merged`.
- `equalTimestampsGoByDevice`: both edit `end` at exactly 10:00. Device B's value wins, because `"device-B" > "device-A"`.
- `deleteBeatsALaterEdit`: A deletes at 10:00 and B edits end at 10:05. The merge stays deleted but keeps B's end. A restore at 10:10 shows it live with B's end.
- `deleteBeatsAnEarlierEdit`: same, with B's edit at 09:55.
- `threeDevicesConverge`: syncing A–B, B–C, then C–A, against A–C, C–B, then B–A, ends with equal records.

`RunningTimerConflictTests`:
- `laterStartWins`: A started 09:00 with stretches 09:00–09:25 w, 09:25–09:30 b, 09:30–09:55 w, 09:55–10:00 b and a 09:20–09:45 variant. B started 09:30. Expect winner B, cut 09:30, the exact tombstones, trims and flags described above, and a flag on B's first stretch.
- `orderDoesNotMatter`: `resolve(a, b) == resolve(b, a)`.
- `noOverlapNoResolution`: A ended 09:20 and B started 09:30, so `nil`.
- `sameStartGreaterIDWins`.
- `engineAppliesTheResolution`: A's log plus the stop action gives `.ended` at 09:30 with the last segment flagged. B's log plus the flag action flags its first segment.

- [ ] **Step 2: Run the tests and see them fail.**
- [ ] **Step 3: Implement `FieldMerge`, the `Stretch` conformance, `RunningTimerConflict`, R23 and R24.**
- [ ] **Step 4: Run all the tests and see them pass.**
- [ ] **Step 5: Commit:** "Core: add sync conflict rules"

---

### Task 11: CSV writer

**Files:**
- Create: `Packages/Core/Sources/Core/Export/CSVWriter.swift`
- Test: `Packages/Core/Tests/CoreTests/CSVWriterTests.swift`

**Interfaces:**
- Consumes: `Stretch`, `LocalTime.clock`, `LocalTime.utcOffset`, `Money.csvString`.
- Produces:
  ```swift
  public struct CSVRow: Hashable, Sendable {
    public var stretch: Stretch; public var jobName: String; public var projectName: String?
    public var subTaskName: String?; public var todoistTaskID: String? }
  public enum CSVWriter {
    public static let header: String          // the exact header in Global Constraints
    public static func render(_ rows: [CSVRow]) -> String   // header + rows sorted by start; "\r\n" after every line
    public static func fileData(_ rows: [CSVRow]) -> Data   // UTF-8 BOM (EF BB BF) + render(rows)
  }
  ```

Columns (spec §5.7):
- `date`: the start's local date.
- `start`, `end`: `HH:mm` in the stretch's zone (a stretch ending at midnight shows `00:00`).
- `tz`: the offset at the start.
- `minutes`: ms ÷ 60,000, 2 decimals.
- `paid`: `yes` or `no`.
- `rate`: 2 decimals, or empty when there's no rate.
- `amount`: 2 decimals, `0.00` when unpaid.
- `edited`: `yes` or `no`.
- `kind` and `source`: their raw values.
- Quote a field that contains a comma, a quote, CR or LF, and double the quotes inside it.

- [ ] **Step 1: Write the failing tests**, starting with the spec's two rows verbatim

```swift
@Test func specExampleRowsMatchExactly() {
  let work = CSVRow(stretch: stretch(testID(1), AX, .work, from: "2026-12-16T21:00:00Z", to: "2026-12-16T21:25:00Z", rate: 40, paid: true),
                    jobName: "Job A", projectName: "Grant writing", subTaskName: "Budget narrative", todoistTaskID: nil)
  let brk = CSVRow(stretch: stretch(testID(2), AX, .breakTime, from: "2026-12-16T21:25:00Z", to: "2026-12-16T21:30:00Z", rate: 40, paid: false),
                   jobName: "Job A", projectName: "Grant writing", subTaskName: "Budget narrative", todoistTaskID: nil)
  #expect(CSVWriter.render([brk, work]) ==
    "date,start,end,tz,job,project,subtask,kind,minutes,paid,rate,amount,edited,source,todoist_task\r\n"
    + "2026-12-16,13:00,13:25,-08:00,Job A,Grant writing,Budget narrative,work,25.00,yes,40.00,16.67,no,timer,\r\n"
    + "2026-12-16,13:25,13:30,-08:00,Job A,Grant writing,Budget narrative,break,5.00,no,40.00,0.00,no,timer,\r\n")
}
```

Also write these:
- `quotesAwkwardNames`: the job `Smith, Jones & "Co"` renders as `"Smith, Jones & ""Co"""`, and a name containing a newline is quoted.
- `unpaidJobMissingNamesAndTodoist`: renders `…,work,25.00,no,,0.00,no,manual,` with an empty project and sub-task, and `…,8bX2` at the end when a Todoist ID is given.
- `overrunEditedAndSummerOffset`: `break_overrun`, `yes` and `-07:00` for a July stretch.
- `fractionalMinutes`: 25 min 30 s gives `25.50`.
- `endsAtMidnight` (Review Focus 5): 2026-12-17T07:30Z–08:00Z gives `2026-12-16,23:30,00:00,-08:00,…,30.00,…`.
- `fileDataHasABOMAndUTF8`: the first three bytes are `EF BB BF`, and "Café" survives.

- [ ] **Step 2: Run the tests and see them fail.**
- [ ] **Step 3: Implement `CSVWriter`.**
- [ ] **Step 4: Run the tests and see them pass.**
- [ ] **Step 5: Commit:** "Core: add the CSV writer"

---

### Task 12: Report totals and date ranges

**Files:**
- Create: `Packages/Core/Sources/Core/Reports/ReportRange.swift`, `ReportBuilder.swift`
- Test: `Packages/Core/Tests/CoreTests/ReportBuilderTests.swift`

**Interfaces:**
- Consumes: `Stretch` (including `localDate`, `amount`, `millis`), `Session`, `LocalDate`, `LocalTime`.
- Produces:
  ```swift
  public struct ReportRange: Hashable, Sendable {
    public var first: LocalDate; public var last: LocalDate          // inclusive
    public static func day(_ d: LocalDate) -> ReportRange
    public static func week(containing d: LocalDate, firstWeekday: Int) -> ReportRange   // 1 = Sunday
    public static func month(containing d: LocalDate) -> ReportRange
    public func contains(_ d: LocalDate) -> Bool }
  public struct Totals: Hashable, Sendable {
    public var workMillis: Millis; public var paidBreakMillis: Millis
    public var unpaidBreakMillis: Millis     // unpaid breaks plus overruns
    public var earnings: Decimal             // exact; round only to display
    public static let zero: Totals }
  public enum ReportKey: Hashable, Sendable { case job(UUID), project(UUID?), subTask(UUID?) }
  public struct ReportNode: Hashable, Sendable, Identifiable {
    public var id: ReportKey; public var name: String?    // nil for "no project" or "no sub-task"
    public var totals: Totals; public var children: [ReportNode] }
  public struct NameBook: Hashable, Sendable { public var jobs: [UUID: String]; public var projects: [UUID: String]; public var subTasks: [UUID: String] }
  public struct Report: Hashable, Sendable { public var range: ReportRange; public var totals: Totals; public var jobs: [ReportNode]; public var pomodoros: Int }
  public enum ReportBuilder {
    public static func build(range: ReportRange, stretches: [Stretch], sessions: [Session], names: NameBook) -> Report
  }
  ```

Rules:
- Include live stretches whose `localDate` is in the range.
- Group by job, then project, then sub-task. Sort by name, with `nil` names last.
- Count Pomodoros from live sessions whose start, in the session's own zone, falls in the range.

- [ ] **Step 1: Write the failing tests**

- `specSampleTotals`: Job A has four work stretches totaling 245 minutes at $40, plus 35 minutes of unpaid breaks (a 20-minute unpaid break and a 15-minute overrun). Job B has 125 minutes of work at $24. Expect `totals.workMillis == 22_200_000`, `Money.csvString(totals.earnings) == "213.33"`, A's node earnings `"163.33"` with `unpaidBreakMillis == 2_100_000`, and B's `"50.00"`.
- `groupsByProjectThenSubTask`, with nil names last.
- `rangeUsesLocalDate`: a stretch at 2026-12-15 23:30 PST is left out of the Dec 16 day, though its UTC date is Dec 16.
- `tombstonesExcluded`.
- `endsAtMidnightCountsOnItsStartDay` (Review Focus 5): a stretch from 23:30 to 00:00 on Dec 16 counts in Dec 16's report and not in Dec 17's.
- `pomodorosFromSessions`: 6 on Dec 16 and 2 on Dec 17, so Dec 16 has 6.
- `paidBreaksEarn`.
- `emptyRangeIsZero`.
- `ranges`:
  - `week(containing: 2026-12-16, firstWeekday: 1)` is 12-13…12-19.
  - With `firstWeekday: 2` it is 12-14…12-20.
  - `month(containing: 2026-12-16)` is 12-01…12-31.
  - `month(containing: 2028-02-10)` is 02-01…02-29.

- [ ] **Step 2: Run the tests and see them fail.**
- [ ] **Step 3: Implement `ReportRange` and `ReportBuilder`.**
- [ ] **Step 4: Run the tests and see them pass.**
- [ ] **Step 5: Commit:** "Core: add report totals and date ranges"

---

### Task 13: Lint, license check, docs and check-off

**Files:**
- Modify: `CLAUDE.md` (the Status box for phase 1, the Architecture tree for `Packages/Core`, and any gotchas learned)

- [ ] **Step 1: Lint.** Run `swift format lint --recursive Packages`. Expected: no output. Fix what it reports, then run the tests again.
- [ ] **Step 2: Check the license headers.** Run `grep -L "SPDX-License-Identifier: AGPL-3.0-only" $(git ls-files '*.swift')`. Expected: no output.
- [ ] **Step 3: Check that Core never reads the clock or makes random IDs.** Run `grep -rnE "Date\(\)|Date\.now|timeIntervalSinceNow|UUID\(\)" Packages/Core/Sources`. Expected: no output.
- [ ] **Step 4: Run the whole suite.** Run `swift test --package-path Packages/Core 2>&1 | tail -3`. Expected: a line like `Test run with N tests passed`, with 0 failures. Paste it in the report to Drew.
- [ ] **Step 5: Update CLAUDE.md.** Tick phase 1, describe `Packages/Core` as built, and add a one-line gotcha for anything non-obvious that cost time.
- [ ] **Step 6: Commit:** "Phase 1 complete: Core engine". Then use superpowers:finishing-a-development-branch, and don't push unless Drew asks.
- [ ] **Step 7: Report to Drew.** Say what changed and how to try it (`swift test --package-path Packages/Core`), and list any of the five questions still unanswered.
