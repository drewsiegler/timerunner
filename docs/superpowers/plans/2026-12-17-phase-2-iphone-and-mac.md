# Phase 2: iPhone and Mac, On-Device Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Working iPhone and Mac apps that track time on the device:
- jobs, projects and sub-tasks with rate history
- the timer with Pomodoro, activity-aware on the Mac
- chime notifications with Keep going and Back
- timesheet editing with undo and history
- reports and CSV export
- the Mac menu bar

**Architecture:** A new `Store` package (GRDB 7 over SQLite, in the App Group container) saves the action log, stretches, the catalog and edit history. It wraps Core in four services. One multiplatform SwiftUI target serves iPhone and Mac with one bundle ID. An `@Observable` `AppModel` holds the services and the live `TimerSnapshot`. Mac-only pieces are the activity monitor, the walk-away prompt, the menu bar extra and open at login.

**Tech Stack:** Swift 6.4, Xcode 27.3, SwiftUI, GRDB 7 (MIT), UserNotifications, ServiceManagement and CoreGraphics idle time on the Mac, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-17-timerunner-design.md`: §5.1–5.7 (leaving out summaries and calendar events), §5.10 for iPhone and Mac, §5.12, §7 phase 2. This plan builds on `docs/superpowers/plans/2026-12-17-phase-1-core-engine.md`; read its **Decisions** first.

**Branch:** `phase-2-apps`, from `main` after phase 1 is merged. Don't push or open a pull request unless Drew asks.

## Before you start (Drew)

1. Point the command-line tools at Xcode 27.3: `sudo xcode-select -s <path to Xcode.app>/Contents/Developer`. Until then, prefix `xcodebuild` and `xcrun` commands with `DEVELOPER_DIR=<path to Xcode.app>/Contents/Developer`.
2. Install the iOS simulator runtime, which is several GB on the startup disk: `xcodebuild -downloadPlatform iOS`. Builds for the generic simulator work without it; running the app or its tests in a simulator does not.
3. Merge phase 1 into `main`.

Drew also takes part in Task 1 (five minutes of locking and sleeping the Mac), Task 2 (approving GRDB) and Task 4 (creating the Xcode project).

## Decisions this plan makes

- **P1. SQLite layer: GRDB 7.** SQLiteData has no public hook for our conflict rules as of 1.13.0 (9 Nov 2026): custom resolution is draft PR #370, and issue #354, a "last edit wins" violation, is open. Task 2 confirms this and gets Drew's OK to add GRDB.
- **P2. Schema rules.**
  - UUID primary keys stored as uppercase `TEXT` (GRDB's default for `UUID` is a blob, so convert explicitly).
  - Instants as `INTEGER` milliseconds since 1970 UTC.
  - `Decimal` as `TEXT` (`description`, parsed with `en_US_POSIX`).
  - Bools as `INTEGER`.
  - Every synced table has `createdAt`, `modifiedAt`, `modifiedBy` and `deletedAt`.
  - No SQL foreign keys and no `UNIQUE` constraints besides primary keys, because sync can't honor them across devices.
- **P3. Database location.** The database is `Library/Application Support/TimeRunner/timerunner.sqlite` inside the App Group container `group.io.github.drewsiegler.timerunner`, opened with a GRDB `DatabasePool` (WAL), so widgets and intents can share it in phase 4.
- **P4. Device ID.** Each install gets a random UUID string, stored under the key `deviceID` in the App Group's `UserDefaults` suite.
- **P5. Saving segments.** `TimerService` saves each settled segment it hasn't seen before, by ID and counting tombstones, and never updates a saved row. User edits and deletes therefore survive any later refresh.
- **P6. One multiplatform target.** On the Mac the app is a menu bar agent (`LSUIElement`). It switches to a regular app with a Dock icon and menus while its main window is open.
- **P7. Chimes.** The iPhone keeps exactly one pending local notification, `chime`, for the snapshot's `nextChime`, with Keep going or Back actions. The Mac posts notifications at the moment its activity loop decides, so the text can say whether the break was deferred.
- **P8. Settings.** Pomodoro lengths and currency live in the database (`appSettings`, which syncs in phase 3). Mac activity thresholds and open at login live in `UserDefaults`, because they belong to one device.
- **P9. Navigation.** iPhone: a `TabView` with Timer, Timesheet, Reports and Settings. Mac: the menu bar window, plus a main window whose sidebar lists Timer, Timesheet, Reports, Jobs and Settings.
- **P10. Starting while running switches the target**, keeping one timer. Pomodoro length steppers go down to 1 minute so the rules can be tried by hand.
- **P11. Out of scope:** sync, intents, widgets, Live Activity, the Watch, summaries, calendar feeds, Todoist and the tip jar. Export-everything and delete-all-my-data come in phase 3, since deleting must also clear iCloud. The global shortcut comes in phase 4.

## Global Constraints

- Everything in phase 1's Global Constraints applies, with one change: Store and the app's model code may read the clock, but only through `TimeSource`, and only `SystemTimeSource` calls `Date()`. Views may use `Date.now` for display defaults, such as a date picker's starting value.
- GRDB is the only new dependency, added after Drew approves it. No network: no outgoing-connections entitlement on the Mac and no analytics.
- Every user-facing string lives in `TimeRunner/TimeRunner/Localizable.xcstrings`. English only.
- Every view has a `#Preview`. Store tests use Swift Testing. UI tests only where cheap; this phase has none.
- Accessibility (spec §5.12): every control has a VoiceOver label (icon-only buttons get `.accessibilityLabel`), text uses Dynamic Type text styles, and color is never the only signal (kinds, needs-review and the timer phase also show text).
- Logging uses `Logger(subsystem: "io.github.drewsiegler.timerunner", category: …)`, with `privacy: .private` for names and times.
- The app target keeps Xcode 27's new-project defaults: Swift 6, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` and approachable concurrency. Packages stay nonisolated by default.
- Commands:
  - `swift test --package-path Packages/Core`
  - `swift test --package-path Packages/Store`
  - From Task 4 on, `xcodebuild -project TimeRunner/TimeRunner.xcodeproj -scheme TimeRunner` with `-destination 'generic/platform=iOS Simulator' build`, `-destination 'platform=macOS' build` or `-destination 'platform=macOS' test`
- Commit after each task with `git commit -s`. End each message with the `Co-Authored-By` line from your session's attribution instructions.

## Review Focus

1. **The app is killed mid-session and relaunched hours later.** A new `TimerService` on the same database gives the same snapshot and saves what settled in the meantime. *(Task 6)*
2. **Two refreshes at once**, such as a notification action arriving during a foreground refresh. Each settled segment is saved exactly once. *(Task 6)*
3. **The App Group container is unavailable** (missing entitlement in a debug build). The database opens in Application Support and logs a fault instead of crashing. *(Task 3)*
4. **The running job is archived.** The timer keeps running and saving to it, pickers hide it, and reports still show it. *(Task 6)*
5. **CSV export of an empty range.** The result is a header-only file, not an error. *(Task 8)*

## File map

```
spikes/mac-activity/                         Task 1 (kept so the check can be rerun on new macOS versions)
docs/spikes/2026-12-mac-activity-sensing.md  Task 1
docs/decisions/0001-sqlite-layer.md          Task 2
Packages/Store/Package.swift                 Task 3
Packages/Store/Sources/Store/
  AppDatabase.swift Schema.swift Records.swift Coding.swift DeviceIdentity.swift TimeSource.swift   Task 3
  CatalogService.swift AppSettings.swift      Task 5
  TimerService.swift                          Task 6
  TimesheetService.swift                      Task 7
  ReportService.swift                         Task 8
Packages/Store/Tests/StoreTests/              one file per service, plus Support/StoreFixtures.swift
Packages/Core/Sources/Core/Timer/LastInputTracker.swift   Task 14 (with a Core test)
TimeRunner/TimeRunner.xcodeproj               Task 4 (Drew creates it)
TimeRunner/TimeRunner/                        app sources (Xcode synchronized folder: new files join the target)
  TimeRunnerApp.swift AppDelegate.swift AppModel.swift PreviewData.swift Localizable.xcstrings
  Jobs/ Settings/ Timer/ Chimes/ Timesheet/ Reports/ Mac/
TimeRunner/TimeRunnerTests/                   app unit tests (Swift Testing), run on the macOS destination
docs/qa-checklist.md                          Task 15
```

---

### Task 1: Mac activity-sensing spike

**Files:**
- Create: `spikes/mac-activity/main.swift`, `Info.plist`, `Spike.entitlements`, `build.sh`, `README.md`
- Create: `docs/spikes/2026-12-mac-activity-sensing.md`

The question (spec §3, CLAUDE.md gotcha): can a sandboxed app read the time since the last keyboard or mouse input without the Input Monitoring permission, and how does that reading behave across screen lock and sleep? Outside the sandbox, `CGEventType(rawValue: ~0)` is non-nil on this Mac, and `CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType:)` returns sensible seconds.

- [ ] **Step 1: Create the branch.** Run `git switch -c phase-2-apps`.
- [ ] **Step 2: Write the spike.**
  - `main.swift`: an accessory `NSApplication`. Once a second it appends a line to `activity.log` in its container's Application Support folder, and prints the same line. Each line has the ISO time, idle seconds for `.combinedSessionState` and for `.hidSystemState`, and whether `APP_SANDBOX_CONTAINER_ID` is set.
  - It also logs these events: `NSWorkspace` `willSleep`, `didWake`, `screensDidSleep` and `screensDidWake`, and the distributed notifications `com.apple.screenIsLocked` and `com.apple.screenIsUnlocked`.
  - Get the event type with `guard let anyInput = CGEventType(rawValue: ~0) else { fatalError(...) }`. This is spike code, but there are still no force unwraps.
  - `Info.plist`: bundle ID `io.github.drewsiegler.timerunner.spike`, with `LSUIElement` set to true.
  - `Spike.entitlements`: `com.apple.security.app-sandbox` set to true, and nothing else.
  - `build.sh`: compiles with `swiftc` into `MacActivitySpike.app/Contents/MacOS/`, copies the plist in, and signs with `codesign --force --sign - --entitlements Spike.entitlements`.
- [ ] **Step 3: Build and confirm the sandbox.** Run `spikes/mac-activity/build.sh && codesign -d --entitlements - spikes/mac-activity/MacActivitySpike.app`. Expected: the output shows `com.apple.security.app-sandbox`. Launch it with `open`. Expected: `~/Library/Containers/io.github.drewsiegler.timerunner.spike` exists, and the log's sandbox column says yes.
- [ ] **Step 4: Drew's five minutes.** Ask Drew to do the following, in order, and note when each step starts:
  1. Type for 10 s.
  2. Leave the keyboard and mouse alone for 90 s.
  3. Lock the screen (Control-Command-Q) for 2 min, then unlock.
  4. Choose Apple menu › Sleep for 2 min, then wake.
  5. Report whether any permission prompt appeared.
- [ ] **Step 5: Read the log and write the findings.** In `docs/spikes/2026-12-mac-activity-sensing.md`, answer each question with the log lines that show it:
  - Does the call work in the sandbox with no prompt?
  - Which state ID to use? Prefer `.combinedSessionState`.
  - After unlock and after wake, does the counter reset, keep counting, or freeze?
  - Does Task 14's `LastInputTracker` rule ("the first sample after a wake or unlock is only a baseline") give correct results for what was seen?
  - Is Input Monitoring needed? (yes or no)

  If the call fails in the sandbox, stop and tell Drew. Task 14 then adds a step that requests Input Monitoring (`CGPreflightListenEventAccess` / `CGRequestListenEventAccess`) before the monitor starts.
- [ ] **Step 6: Quit the spike** by its PID (`pgrep -x MacActivitySpike`, then `kill <pid>`). Commit `spikes/` and the findings: "Spike: Mac activity sensing in the sandbox".

---

### Task 2: Confirm the SQLite layer and get the dependency approved

**Files:**
- Create: `docs/decisions/0001-sqlite-layer.md`

- [ ] **Step 1: Check SQLiteData as of today.** Read the latest release notes and whether PR #370 (custom conflict resolution) is merged. Note issue #354's state. The criteria come from CLAUDE.md: CloudKit sync works on watchOS, and the app can apply its own conflict rules (spec §6). Write the decision record: the criteria, what you found with links, the decision (GRDB `from: "7.11.1"`, MIT, makes no network calls), and the consequence (phase 3 writes CKSyncEngine code that applies Core's `FieldMerge` and `RunningTimerConflict`).
- [ ] **Step 2: Stop and ask Drew** to approve adding GRDB (CLAUDE.md: ask before adding a dependency). Wait for a clear yes. If SQLiteData now meets both criteria, tell Drew instead, because Tasks 3–8 would need rewriting for it.
- [ ] **Step 3: Commit:** "Decide the SQLite layer: GRDB"

---

### Task 3: Store package, schema v1 and record mapping

**Files:**
- Create: `Packages/Store/Package.swift`
- Create: `Packages/Store/Sources/Store/AppDatabase.swift`, `Schema.swift`, `Records.swift`, `Coding.swift`, `DeviceIdentity.swift`, `TimeSource.swift`
- Test: `Packages/Store/Tests/StoreTests/SchemaTests.swift`, `RecordTests.swift`, `Support/StoreFixtures.swift`

**Interfaces:**
- Consumes: every Core model (phase 1, Task 3) and `LocalTime.date(of:in:)`.
- Produces:
  ```swift
  public enum AppGroup { public static let identifier = "group.io.github.drewsiegler.timerunner" }
  public protocol TimeSource: Sendable { func now() -> Date }
  public struct SystemTimeSource: TimeSource { public init(); public func now() -> Date }   // Date(millis: Date().millis)
  public enum DeviceIdentity { public static func current(in defaults: UserDefaults) -> DeviceID }   // key "deviceID"
  public struct AppDatabase: Sendable {
    public let writer: any DatabaseWriter
    public init(_ writer: any DatabaseWriter) throws             // runs the migrator
    public static func inMemory() throws -> AppDatabase          // DatabaseQueue()
    public static func live(containerURL: URL?, fallbackDirectory: URL) throws -> AppDatabase   // DatabasePool
    public static func live() throws -> AppDatabase              // the App Group container, falling back to Application Support
  }
  public struct EditBatch: Hashable, Sendable, Identifiable {
    public var id: UUID; public var appliedAt: Date; public var deviceID: DeviceID
    public var undoes: UUID?; public var undoneAt: Date?; public var meta: RecordMeta }
  public struct StretchEditRecord: Hashable, Sendable, Identifiable {
    public var id: UUID; public var batchID: UUID; public var stretchID: UUID; public var editedAt: Date
    public var deviceID: DeviceID; public var before: Stretch?; public var after: Stretch; public var meta: RecordMeta }
  // FetchableRecord & PersistableRecord for Job, Project, SubTask, RatePeriod, BreaksPaidPeriod, Session, TimerAction, Stretch,
  // EditBatch and StretchEditRecord. Each has hand-written init(row:) and encode(to:), with no Codable record mapping.
  ```

**Schema v1** (migration `"v1"`). "meta" means the four columns `createdAt INTEGER, modifiedAt INTEGER, modifiedBy TEXT, deletedAt INTEGER NULL`. Columns are `NOT NULL` unless marked `NULL`.

| Table | Columns |
|---|---|
| `job` | `id TEXT PK, name TEXT, colorName TEXT, symbolName TEXT, pomodoroByDefault INTEGER, archivedAt INTEGER NULL`, meta |
| `project` | `id TEXT PK, jobID TEXT, name TEXT, archivedAt INTEGER NULL`, meta |
| `subTask` | `id TEXT PK, jobID TEXT, projectID TEXT NULL, name TEXT, todoistTaskID TEXT NULL, archivedAt INTEGER NULL, lastUsedAt INTEGER NULL`, meta |
| `ratePeriod` | `id TEXT PK, ownerKind TEXT ('job'/'project'), ownerID TEXT, effectiveFrom INTEGER NULL, hourlyRate TEXT NULL`, meta |
| `breaksPaidPeriod` | `id TEXT PK, jobID TEXT, effectiveFrom INTEGER NULL, breaksPaid INTEGER`, meta |
| `session` | `id TEXT PK, startedAt INTEGER, endedAt INTEGER NULL, timeZoneID TEXT, pomodorosCompleted INTEGER`, meta |
| `timerAction` | `id TEXT PK, sessionID TEXT, effectiveAt INTEGER, recordedAt INTEGER, deviceID TEXT, timeZoneID TEXT, kind TEXT (JSON of TimerAction.Kind)`, meta |
| `stretch` | `id TEXT PK, sessionID TEXT NULL, jobID TEXT, projectID TEXT NULL, subTaskID TEXT NULL, kind TEXT, startAt INTEGER, endAt INTEGER, timeZoneID TEXT, localDate TEXT, paid INTEGER, hourlyRate TEXT NULL, rateSetByHand INTEGER, source TEXT, edited INTEGER, needsReview INTEGER`, meta |
| `editBatch` | `id TEXT PK, appliedAt INTEGER, deviceID TEXT, undoes TEXT NULL, undoneAt INTEGER NULL`, meta |
| `stretchEdit` | `id TEXT PK, batchID TEXT, stretchID TEXT, editedAt INTEGER, deviceID TEXT, before TEXT NULL (JSON), after TEXT (JSON)`, meta |
| `appSettings` | `id TEXT PK (always "00000000-0000-0000-0000-000000000001"), pomodoro TEXT (JSON), currencyCode TEXT`, meta |

Indexes: `stretch(localDate)`, `stretch(startAt)`, `stretch(sessionID)`, `timerAction(sessionID, effectiveAt)`, `project(jobID)`, `subTask(jobID)`, `ratePeriod(ownerID)`, `breaksPaidPeriod(jobID)`, `stretchEdit(stretchID)`, `session(endedAt)`. `stretch.localDate` is written from `Stretch.localDate` on every save. JSON columns use one shared `JSONEncoder` with `.sortedKeys` and default date coding (in `Coding.swift`).

- [ ] **Step 1: Write the package manifest**

```swift
// swift-tools-version: 6.2
// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
import PackageDescription

let package = Package(
  name: "Store",
  platforms: [.iOS(.v26), .macOS(.v26), .watchOS(.v26)],
  products: [.library(name: "Store", targets: ["Store"])],
  dependencies: [
    .package(path: "../Core"),
    .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.11.1"),
  ],
  targets: [
    .target(name: "Store", dependencies: [
      .product(name: "Core", package: "Core"), .product(name: "GRDB", package: "GRDB.swift"),
    ]),
    .testTarget(name: "StoreTests", dependencies: ["Store"]),
  ]
)
```

- [ ] **Step 2: Write the failing tests**

`StoreFixtures.swift` defines:
- `iso(_:)`
- `t0 = iso("2026-12-16T17:00:00Z")`
- `deviceA`
- `final class FakeTimeSource: TimeSource`, holding a `Mutex<Date>` from Synchronization, with `advance(minutes:)`
- `func makeDatabase() throws -> AppDatabase` (in memory)

```swift
@Suite struct SchemaTests {
  @Test func migrationCreatesEveryTable() throws {
    let db = try makeDatabase()
    let tables = try db.writer.read { try String.fetchSet($0, sql: "SELECT name FROM sqlite_master WHERE type = 'table'") }
    #expect(tables.isSuperset(of: ["job", "project", "subTask", "ratePeriod", "breaksPaidPeriod", "session", "timerAction", "stretch", "editBatch", "stretchEdit", "appSettings"]))
    let stretchColumns = try db.writer.read { try $0.columns(in: "stretch").map(\.name) }
    #expect(stretchColumns.contains("localDate") && stretchColumns.contains("deletedAt"))
  }
  @Test func liveFallsBackWhenTheAppGroupIsMissing() throws {           // Review Focus 3
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    _ = try AppDatabase.live(containerURL: nil, fallbackDirectory: dir)
    #expect(FileManager.default.fileExists(atPath: dir.appending(path: "TimeRunner/timerunner.sqlite").path))
  }
}
```

`RecordTests`: for each record type, insert it and fetch it back, and expect equality. That covers:
- a `Stretch` with rate `33.333333` and millisecond instants
- a `RatePeriod` with a nil `effectiveFrom`
- a `BreaksPaidPeriod` with a nil `effectiveFrom`, and one with `breaksPaid` false
- a `TimerAction` whose `kind` is `.start(…)`
- a tombstoned `Job`

Also expect `SELECT typeof(id), localDate FROM stretch` to give `("text", "2026-12-16")`, and `DeviceIdentity.current(in:)` to return the same ID twice for one suite and different IDs for two suites.

- [ ] **Step 3: Run the tests and see them fail.** Run `swift test --package-path Packages/Store`. Expected: compile errors for the missing types. The first run also resolves GRDB, which needs the network once.
- [ ] **Step 4: Implement the Store files.** `live()` creates the directory, opens a `DatabasePool` and runs the migrator. If `containerURL` is nil it logs a `.fault` and uses `fallbackDirectory`.
- [ ] **Step 5: Run the tests and see them pass.** Commit `Packages/Store` (including `Package.resolved`): "Store: add schema v1 and record mapping"

---

### Task 4: Xcode project and app shell (Drew creates the project)

**Files:**
- Create (Drew, in Xcode): `TimeRunner/TimeRunner.xcodeproj`, `TimeRunner/TimeRunner/`, `TimeRunner/TimeRunnerTests/`, `TimeRunner/TimeRunnerUITests/`
- Modify: `TimeRunner/TimeRunner/TimeRunnerApp.swift`, `project.pbxproj` (one build setting), `CLAUDE.md` (commands and tree)

- [ ] **Step 1: Ask Drew to create the project in Xcode 27.3**, with exactly these settings:
  1. File › New › Project › **Multiplatform › App**. Product Name `TimeRunner`. Team: his paid team. Organization Identifier `io.github.drewsiegler`. Testing System: Swift Testing with XCTest UI Tests. Storage: None.
  2. Save into the repo folder, with **Create Git repository unticked**. Xcode makes `TimeRunner/` inside the repo; keep that layout.
  3. Target › General: Supported Destinations iPhone, iPad and Mac (remove Apple Vision). Minimum deployments iOS 26.0 and macOS 26.0.
  4. Target › Build Settings: set **Product Bundle Identifier** to `io.github.drewsiegler.timerunner`, all lowercase. Xcode proposes `…TimeRunner`, and that would not match the registered app ID.
  5. Signing & Capabilities: add **App Groups** with `group.io.github.drewsiegler.timerunner`. App Sandbox (Mac) stays on, with every box unchecked.
  6. File › Add Package Dependencies › Add Local…: add `Packages/Core`, then `Packages/Store`, and link both products to the TimeRunner target.
  7. Quit Xcode and tell Claude.
- [ ] **Step 2: Verify the project.** Run `xcodebuild -project TimeRunner/TimeRunner.xcodeproj -list`. Expected: a shared scheme named `TimeRunner`. Then run `xcodebuild -project TimeRunner/TimeRunner.xcodeproj -scheme TimeRunner -destination 'platform=macOS' -showBuildSettings | grep -E 'PRODUCT_BUNDLE_IDENTIFIER|SWIFT_VERSION|MACOSX_DEPLOYMENT_TARGET|IPHONEOS_DEPLOYMENT_TARGET|CODE_SIGN_ENTITLEMENTS'`. Expected: the lowercase bundle ID, Swift 6 and 26.0 targets. If `SWIFT_VERSION` isn't 6, set it in both target configurations.
- [ ] **Step 3: Make the Mac build an agent app.** Add `"INFOPLIST_KEY_LSUIElement[sdk=macosx*]" = YES;` to the TimeRunner target's Debug and Release build settings in `project.pbxproj`. Check it with `-showBuildSettings | grep LSUIElement`.
- [ ] **Step 4: Prove the App Group works on both platforms.** In `TimeRunnerApp.swift`, open `AppDatabase.live()` at launch and show a placeholder "TimeRunner" view. Build with `-destination 'generic/platform=iOS Simulator' build` and `-destination 'platform=macOS' build`. Expected: both end with `** BUILD SUCCEEDED **`. Run the Mac build and confirm `~/Library/Group Containers/group.io.github.drewsiegler.timerunner/Library/Application Support/TimeRunner/timerunner.sqlite` exists. If the iOS runtime is installed, launch in a simulator and check `xcrun simctl get_app_container booted io.github.drewsiegler.timerunner groups`.
- [ ] **Step 5: Update CLAUDE.md.** Fix the Commands table: add `-project TimeRunner/TimeRunner.xcodeproj` and a note about `DEVELOPER_DIR` when `xcode-select` points at Command Line Tools. Make the Architecture tree match what Xcode made.
- [ ] **Step 6: Commit** the project (without `xcuserdata`) and CLAUDE.md: "Add the multiplatform app project"

---

### Task 5: CatalogService: jobs, projects, sub-tasks, rates and settings

**Files:**
- Create: `Packages/Store/Sources/Store/CatalogService.swift`, `AppSettings.swift`
- Test: `Packages/Store/Tests/StoreTests/CatalogServiceTests.swift`

**Interfaces:**
- Consumes: `AppDatabase`, `TimeSource`, records (Task 3); `RateBook` (Core).
- Produces:
  ```swift
  public struct AppSettings: Hashable, Sendable, Codable {
    public var pomodoro: PomodoroSettings; public var currencyCode: String
    public static func defaults(locale: Locale) -> AppSettings }   // .standard, locale.currency?.identifier ?? "USD"
  public enum CatalogError: Error, Hashable, Sendable { case emptyName, notFound }
  public struct CatalogService: Sendable {
    public init(database: AppDatabase, clock: any TimeSource, device: DeviceID, locale: Locale = .current)
    public func createJob(name: String, hourlyRate: Decimal?, breaksPaid: Bool, pomodoroByDefault: Bool, colorName: String) throws -> Job   // hourlyRate and breaksPaid become the first rate and break-pay entries, from the beginning
    public func updateJob(id: UUID, name: String, colorName: String, pomodoroByDefault: Bool) throws
    public func setJobRate(jobID: UUID, hourlyRate: Decimal?, startingAt: Date) throws
    public func setBreaksPaid(jobID: UUID, _ paid: Bool, startingAt: Date) throws   // adds a dated entry; an earlier date is allowed
    public func createProject(jobID: UUID, name: String, hourlyRate: Decimal?) throws -> Project
    public func setProjectRate(projectID: UUID, hourlyRate: Decimal?, startingAt: Date) throws   // nil = no override from then
    public func subTask(named: String, jobID: UUID, projectID: UUID?) throws -> SubTask          // reuses a match
    public func setArchived(jobID: UUID, _ archived: Bool) throws
    public func setArchived(projectID: UUID, _ archived: Bool) throws
    public func setArchived(subTaskID: UUID, _ archived: Bool) throws
    public func jobs(includeArchived: Bool) throws -> [Job]                 // by name
    public func projects(jobID: UUID, includeArchived: Bool) throws -> [Project]
    public func subTasks(jobID: UUID, projectID: UUID?, includeArchived: Bool) throws -> [SubTask]
    public func job(id: UUID) throws -> Job
    public func ratePeriods(jobID: UUID) throws -> [RatePeriod]             // the job's and its projects'
    public func rateBook() throws -> RateBook
    public func breaksPaidPeriods(jobID: UUID) throws -> [BreaksPaidPeriod]
    public func breaksPaidBook() throws -> BreaksPaidBook
    public func names() throws -> NameBook                                  // archived included
    public func recentTargets(limit: Int) throws -> [WorkTarget]
    public func settings() throws -> AppSettings                            // creates the defaults row on first read
    public func updateSettings(_ settings: AppSettings) throws
  }
  ```

Rules:
- Names are trimmed, and an empty name throws `.emptyName`.
- `createJob` adds a job rate period with `effectiveFrom: nil` (phase 1, D5) and `symbolName: "briefcase.fill"`.
- `createJob` also adds a break-pay entry with `effectiveFrom: nil` holding the `breaksPaid` it was given (phase 1, Ruling 77). `setBreaksPaid` adds an entry from the date it is given; an earlier date is allowed and changes no saved stretch (phase 1, Ruling 76).
- `createProject` with a rate adds a project period from the beginning.
- `subTask(named:)` reuses a live, unarchived sub-task under the same job and project whose trimmed name matches case-insensitively. Otherwise it creates one.
- Every write touches `meta` with the clock and the device.
- `recentTargets`: distinct targets, newest first, from the running session's target and the latest 200 live stretches, skipping archived jobs, projects and sub-tasks.

- [ ] **Step 1: Write the failing tests.** Each test uses an in-memory database and `FakeTimeSource` at `t0`:
  - `createJobStartsARateFromTheBeginning`: `rateBook().rate(for:at: 2020-01-01)` is 40.
  - `rateChangeStartsWhenAsked`: `setJobRate(50, startingAt: t0 + 1 day)` gives 40 just before and 50 at that instant.
  - `createJobStartsABreakSettingFromTheBeginning`: `breaksPaidBook().paysForBreaks(jobID:at: 2020-01-01)` is the value `createJob` was given.
  - `breakSettingChangeStartsWhenAsked`: `setBreaksPaid(true, startingAt: t0 + 1 day)` gives false just before and true at that instant, and a backdated entry changes no saved stretch.
  - `projectOverrideAndRemoval`: 60, then `setProjectRate(nil, startingAt: T)` falls back to the job's rate from T.
  - `subTaskIsReusedByName`: `" Budget narrative "` and `"budget narrative"` give the same ID, and a different project gives a new one.
  - `archivedJobsAreHiddenButNamed`: hidden from `jobs(includeArchived: false)` and `recentTargets`, present in `names()`.
  - `recentTargetsNewestFirst`.
  - `settingsDefaultsFollowTheLocale`: `en_US` gives USD, `de_DE` gives EUR, and an update round-trips.
  - `emptyNameThrows`.
- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run them and see them pass.** Commit: "Store: add the catalog service"

---

### Task 6: TimerService: record actions, save settled segments, auto-stop

**Files:**
- Create: `Packages/Store/Sources/Store/TimerService.swift`
- Test: `Packages/Store/Tests/StoreTests/TimerServiceTests.swift`

**Interfaces:**
- Consumes: `TimerEngine.snapshot`, `TimerEngine.clamp`, `Stretch(settled:price:now:device:)`, `Pricing`, `StableID` (Core); `CatalogService` (Task 5).
- Produces:
  ```swift
  public enum TimerError: Error, Hashable, Sendable { case notRunning, unknownTarget }
  public final class TimerService: Sendable {
    public init(database: AppDatabase, catalog: CatalogService, clock: any TimeSource, device: DeviceID,
                timeZoneID: @escaping @Sendable () -> String)
    public func current() throws -> TimerSnapshot                       // reads only; .idle when nothing runs
    @discardableResult public func refresh() throws -> TimerSnapshot    // saves settled segments; idempotent
    @discardableResult public func start(_ target: WorkTarget, withoutPomodoro: Bool = false) throws -> TimerSnapshot
    @discardableResult public func switchTo(_ target: WorkTarget) throws -> TimerSnapshot
    @discardableResult public func keepGoing() throws -> TimerSnapshot
    @discardableResult public func back() throws -> TimerSnapshot
    @discardableResult public func takeBreak() throws -> TimerSnapshot
    @discardableResult public func togglePause() throws -> TimerSnapshot
    @discardableResult public func stop() throws -> TimerSnapshot
    @discardableResult public func resolveWalkAway(_ choice: TimerAction.WalkAwayChoice) throws -> TimerSnapshot
    @discardableResult public func record(_ kind: TimerAction.Kind, effectiveAt proposed: Date) throws -> TimerSnapshot  // Mac activity
    public func lockedFrom() throws -> Date?      // the running snapshot's lockedFrom; nil when idle
  }
  ```

Rules (phase 1 D3, D4; P5, P10):
- Each call is one `writer.write` transaction:
  1. Find the running session (`endedAt IS NULL AND deletedAt IS NULL`).
  2. Take a snapshot at `now`.
  3. Clamp the effective time.
  4. Insert the action (new `UUID()`, `recordedAt = now`, the device, `timeZoneID()`).
  5. Settle.
- **Start.** When idle, create a `Session` and record `.start` with `targetPomodoro = job.pomodoroByDefault`, `sessionPomodoro = !withoutPomodoro` and `settings().pomodoro`. When running, behave as `switchTo`. Validate the target: the job exists and isn't archived, and the project and sub-task belong to it. Otherwise throw `.unknownTarget`. Starting or switching sets the sub-task's `lastUsedAt`.
- Actions other than start throw `.notRunning` when idle.
- **Settle.**
  - For every settled segment with no `stretch` row of that ID (tombstones included), price it with `rateBook()` and `breaksPaidBook()` at its start (phase 1, Ruling 76), then insert it with `insert(db, onConflict: .ignore)`.
  - Update the session's `pomodorosCompleted` and `endedAt`.
  - If the snapshot ended with no stop action in the log (the overrun auto-end), insert `stop(reason: .overrunTimeout)` effective at `endedAt`, with ID `StableID.derive(from: sessionID, purpose: .syntheticAction, index: 0)`, ignoring conflicts.

- [ ] **Step 1: Write the failing tests**

```swift
@Suite struct TimerServiceTests {
  @Test func settledSegmentsAreSavedOnceAndEditsSurvive() throws {
    let env = try TestEnvironment(at: t0)                  // db, FakeTimeSource, catalog, timer; job A $40
    try env.timer.start(env.targetA)
    env.clock.advance(minutes: 27)
    try env.timer.refresh(); try env.timer.refresh()
    var rows = try env.stretches()
    #expect(rows.map(\.kind) == [.work] && rows[0].millis == 1_500_000 && rows[0].hourlyRate == 40)
    try env.tombstone(rows[0].id)                          // as if the user deleted it
    try env.timer.refresh()
    rows = try env.stretches(includeDeleted: true)
    #expect(rows.count == 1 && rows[0].meta.isDeleted)
  }
  @Test func backdatedActionsAreClampedToSettledTime() throws {
    let env = try TestEnvironment(at: t0)
    try env.timer.start(env.targetA)
    env.clock.advance(minutes: 27)                         // work 0–25 has settled
    try env.timer.record(.startBreak, effectiveAt: t0.addingTimeInterval(20 * 60))
    #expect(try env.actions().last?.effectiveAt == t0.addingTimeInterval(25 * 60))
  }
  @Test func overrunTimeoutStopsTheSessionOnce() throws {
    let env = try TestEnvironment(at: t0)
    try env.timer.start(env.targetA)
    env.clock.advance(minutes: 61)
    try env.timer.refresh(); try env.timer.refresh()
    #expect(try env.sessions().first?.endedAt == t0.addingTimeInterval(30 * 60))
    #expect(try env.actions().filter { $0.kind == .stop(reason: .overrunTimeout) }.count == 1)
    #expect(try env.stretches().map(\.kind) == [.work, .breakTime])
    #expect(try env.timer.current() == .idle)
  }
}
```

`TestEnvironment` lives in `StoreFixtures.swift`. Also write these:
- `startWhileRunningSwitches`: one session, and the last action is `switchTarget`.
- `pomodoroDefaultIsCapturedAtStart`: start on a Pomodoro-off job, then turn its default on; `phaseEndsAt` stays nil.
- `rateChangesNeverRewriteSavedStretches`: after a save, `setJobRate(99, startingAt: 2020-01-01)` leaves the row's rate at 40.
- `stopSavesEverything`.
- `backWhenIdleThrows` (`.notRunning`).
- `archivedTargetCannotStart` (`.unknownTarget`).
- `relaunchRebuildsTheSameState` (Review Focus 1): a new `TimerService` on the same database three hours later gives the same session's settled stretches, plus the ones that settled meanwhile.
- `concurrentRefreshesSaveOnce` (Review Focus 2): `async let` two `refresh()` calls, then each segment ID appears once.
- `archivingTheRunningJobKeepsTiming` (Review Focus 4): archive mid-session, advance, refresh; the stretches are saved to that job.

- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run them and see them pass.** Commit: "Store: add the timer service"

---

### Task 7: TimesheetService: apply edits, keep history, undo

**Files:**
- Create: `Packages/Store/Sources/Store/TimesheetService.swift`
- Test: `Packages/Store/Tests/StoreTests/TimesheetServiceTests.swift`

**Interfaces:**
- Consumes: `Timesheet.apply`, `Timesheet.undo`, `TimesheetEdit`, `ChangeSet`, `EditContext`, `FieldDiff` (Core); `TimerService.lockedFrom()` (Task 6); `CatalogService.rateBook()`, `jobs(includeArchived: true)` (Task 5).
- Produces:
  ```swift
  public struct StretchHistoryEntry: Hashable, Sendable {
    public var editedAt: Date; public var deviceID: DeviceID; public var diffs: [FieldDiff] }
  public struct TimesheetService: Sendable {
    public init(database: AppDatabase, catalog: CatalogService, timer: TimerService, clock: any TimeSource,
                device: DeviceID, makeID: @escaping @Sendable () -> UUID = { UUID() })
    public func stretches(on date: LocalDate) throws -> [Stretch]       // live, by start
    @discardableResult public func apply(_ edit: TimesheetEdit) throws -> ChangeSet
    @discardableResult public func undoLast() throws -> ChangeSet?       // nil when nothing to undo
    public func canUndo() throws -> Bool
    public func history(of stretchID: UUID) throws -> [StretchHistoryEntry]   // newest first
  }
  ```

Rules:
- `apply` works in one transaction. It loads the stretches overlapping the edit's old and new ranges, including deleted ones for `restore`. It builds an `EditContext` from the rate book, the break-pay history (`breaksPaidBook()`), `lockedFrom()`, now, the device and `makeID`. Then it runs Core, upserts every `after` (recomputing `localDate`), and writes one `editBatch` plus one `stretchEdit` per change.
- `undoLast` takes this device's newest batch where `undoneAt IS NULL AND undoes IS NULL`. It runs `Timesheet.undo` against the current rows and saves the result as a new batch with `undoes` set, then sets the original's `undoneAt`.

- [ ] **Step 1: Write the failing tests:**
  - `editTrimsNeighborAndRecordsOneBatch`: two `stretchEdit` rows with before and after JSON, and diffs that include `.end`.
  - `undoRestoresAndMarksTheBatch`.
  - `undoIsAStack`: two edits, then two undos, gives back the original rows.
  - `historyShowsDeviceAndDiffs`.
  - `editIntoTheRunningTimerIsRefused` (`.overlapsRunningTimer`).
  - `midnightPiecesGetTheirOwnLocalDate`.
- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run them and see them pass.** Commit: "Store: add timesheet edits, history and undo"

---

### Task 8: ReportService and CSV export

**Files:**
- Create: `Packages/Store/Sources/Store/ReportService.swift`
- Test: `Packages/Store/Tests/StoreTests/ReportServiceTests.swift`

**Interfaces:**
- Consumes: `ReportBuilder`, `ReportRange`, `CSVWriter`, `CSVRow`, `Pricing` (Core); `TimerService.current()` (Task 6); `CatalogService.names()`, `rateBook()` (Task 5).
- Produces:
  ```swift
  public struct ReportService: Sendable {
    public init(database: AppDatabase, catalog: CatalogService, timer: TimerService, clock: any TimeSource)
    public func report(_ range: ReportRange) throws -> Report     // saved stretches + the running session's unsaved time up to now
    public func csvData(_ range: ReportRange) throws -> Data      // saved stretches only
    public func csvFilename(_ range: ReportRange) -> String       // "TimeRunner 2026-12-16.csv" / "TimeRunner 2026-12-01 to 2026-12-31.csv"
  }
  ```

Rules:
- Query stretches with `localDate BETWEEN first AND last`, as ISO text. Sessions start within the range's span widened by a day, then filter by their own zone.
- Unsaved segments become transient stretches (an open one ends at `now`), priced with the same rules.
- CSV rows take the sub-task's `todoistTaskID` for the last column.

- [ ] **Step 1: Write the failing tests:**
  - `reportMatchesTheBuilder`.
  - `runningTimeCountsUpToNow`.
  - `archivedJobStillReported`.
  - `tombstonesLeftOut`.
  - `emptyExportIsHeaderOnly` (Review Focus 5): the data equals the BOM plus the header plus `"\r\n"`.
  - `filenames`.
- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run them and see them pass.** Commit: "Store: add reports and CSV export"

---

### Task 9: AppModel, first run, jobs and settings screens

**Files:**
- Create: `TimeRunner/TimeRunner/AppModel.swift`, `AppDelegate.swift`, `PreviewData.swift`, `Localizable.xcstrings`
- Create: `TimeRunner/TimeRunner/Jobs/JobsView.swift`, `JobEditor.swift`, `RateChangeSheet.swift`, `ProjectEditor.swift`, `FirstRunView.swift`, `JobColor.swift`
- Create: `TimeRunner/TimeRunner/Settings/SettingsView.swift`, `RootView.swift`
- Modify: `TimeRunner/TimeRunner/TimeRunnerApp.swift`
- Test: `TimeRunner/TimeRunnerTests/AppModelTests.swift`

**Interfaces:**
- Consumes: every Store service (Tasks 5–8).
- Produces:
  ```swift
  @Observable final class AppModel {          // MainActor by the target's default isolation
    let catalog: CatalogService; let timer: TimerService; let timesheet: TimesheetService; let reports: ReportService
    private(set) var snapshot: TimerSnapshot
    private(set) var jobs: [Job]; private(set) var archivedJobs: [Job]; private(set) var settings: AppSettings
    var alert: AppAlert?                       // shown by RootView
    init(database: AppDatabase, clock: any TimeSource, device: DeviceID, timeZoneID: @escaping @Sendable () -> String)
    static func live() -> AppModel
    static func preview(_ state: PreviewState = .idle) -> AppModel     // in-memory, sample jobs "Studio work" ($40, Pomodoro on) and "Volunteering" (unpaid, Pomodoro off)
    func perform(_ action: (TimerService) throws -> TimerSnapshot)     // updates snapshot; errors become alert
    func refresh()
    func observe() async     // GRDB ValueObservation of the catalog tables; reruns refresh() at snapshot.nextTransitionAt
  }
  enum PreviewState { case idle, working, onBreak, overrun, paused }
  struct AppAlert: Identifiable { let id = UUID(); var title: String; var message: String }
  ```
- `AppDelegate` (`UIApplicationDelegate` on iOS, `NSApplicationDelegate` on macOS) owns `let model = AppModel.live()`. `TimeRunnerApp` uses the adaptor and passes `delegate.model` down through `.environment`.

Screens (spec §5.1, §5.4, §5.12):
- **RootView.** iOS: a `TabView` with Timer, Timesheet, Reports and Settings, using placeholders until Tasks 10, 12 and 13. Runs `.task { await model.observe() }` and refreshes when `scenePhase` becomes `.active`. Shows `FirstRunView` as a sheet when `jobs` is empty.
- **FirstRunView.** Name, an optional hourly rate (`TextField(value:format: .currency(code:))` on a `Decimal?`), and a "Use Pomodoro" toggle that defaults on. Creates the job. Spec §5.12 also shows the Siri phrases to try; that page comes in phase 4, with the App Shortcuts.
- **JobsView.** Active jobs, then a collapsed Archived section. Swipe or context menu to archive and unarchive.
- **JobEditor.** Name, color (`JobColor`: blue, green, orange, purple, red, teal, yellow, pink, gray), "Breaks are paid", "Pomodoro by default", and the current rate with a rate-history list. Changing the rate opens **RateChangeSheet**: the new rate plus "Starting" (a date-and-time picker, default now). Changing "Breaks are paid" on an existing job opens the same kind of sheet and adds a dated entry (`setBreaksPaid`), and the editor lists that history too; on a new job it sets the first entry. Projects section: add a project with an optional override rate, and view its sub-tasks.
- **SettingsView.** Pomodoro lengths as steppers: work 1–90 min, short break 1–30, long break 1–60, long break every 2–8. Currency (a picker of `Locale.commonISOCurrencyCodes`). The Mac section comes in Task 14.

- [ ] **Step 1: Write the failing test** in `AppModelTests`: `previewModelsBuildEveryState`. `AppModel.preview(.onBreak).snapshot.phase == .onBreak`, and the same for each state. Run with `xcodebuild … -destination 'platform=macOS' test`. Expected: FAIL to compile.
- [ ] **Step 2: Implement the model and screens.** Give each view a `#Preview` using `AppModel.preview(...)`.
- [ ] **Step 3: Run the test and both builds.** Expected: the test passes, and both builds end with `** BUILD SUCCEEDED **`.
- [ ] **Step 4: Check by eye.** Launch on the Mac, and on a simulator if the runtime is installed: create a first job, change its rate starting tomorrow, add a project. Take a screenshot with whatever screenshot tool the session has. If there isn't one, list these exact steps for Drew and say the check is still open.
- [ ] **Step 5: Commit:** "App: add the app model, first run, jobs and settings"

---

### Task 10: Timer screen and start picker

**Files:**
- Create: `TimeRunner/TimeRunner/Timer/TimerView.swift`, `StartPicker.swift`, `TargetLabel.swift`, `TodayTotalsView.swift`
- Modify: `TimeRunner/TimeRunner/Settings/RootView.swift` (the Timer tab)

**Interfaces:**
- Consumes: `AppModel` (Task 9) and `TimerSnapshot` (Core).

Behavior (spec §5.2, §5.3):

| Phase | Shows | Buttons |
|---|---|---|
| idle or ended | "Not tracking" | Start |
| working | target, "Working", a countdown to `phaseEndsAt` (or elapsed time when nil), Pomodoro dots (`pomodorosCompleted % longBreakEvery`) | Switch, Take a break, Pause, Stop |
| onBreak | "Short break", "Long break" or "Break", and a countdown | Keep going (only when `breakKind` is short or long), Back, Pause, Stop |
| overrun | "Break's over" and elapsed time since `phaseStartedAt`, in red | Back, Stop |
| paused | "Paused" | Resume, Stop |

- A pending switch shows as "Next: …".
- Live times use `Text(timerInterval:countsDown:)` and nothing else. Never a stored counter.
- **StartPicker.** Recent targets first (`recentTargets(limit: 5)`, the most recent marked "Suggested"), then each job with its projects and sub-tasks. A "New sub-task…" field calls `subTask(named:)` and starts it. A "Without Pomodoro" toggle shows only when starting a new session.
- **TodayTotalsView.** Hours and earnings per job for today (`reports.report(.day(today))`), with currency from settings.
- The first start asks for notification permission (Task 11 provides the call; until then it's a no-op).

- [ ] **Step 1: Implement**, with a `#Preview` for each `PreviewState`.
- [ ] **Step 2: Build both platforms.** Expected: `** BUILD SUCCEEDED **` twice.
- [ ] **Step 3: Check by eye.** With work set to 1 minute in Settings, start a job and watch the countdown tick and reach "Short break". Tap Keep going, then let it reach overrun, then tap Back. Take screenshots, or list the steps for Drew as in Task 9.
- [ ] **Step 4: Commit:** "App: add the timer screen and start picker"

---

### Task 11: Chime notifications

**Files:**
- Create: `TimeRunner/TimeRunner/Chimes/ChimePlan.swift`, `ChimeScheduler.swift`
- Modify: `TimeRunner/TimeRunner/AppDelegate.swift`, `AppModel.swift`
- Test: `TimeRunner/TimeRunnerTests/ChimePlanTests.swift`

**Interfaces:**
- Consumes: `TimerSnapshot.nextChime`, `breakKind`, `PomodoroSettings` (Core); `AppModel.perform` (Task 9).
- Produces:
  ```swift
  struct ChimeRequest: Hashable { var fireAt: Date; var category: String; var title: String; var body: String }   // id is always "chime"
  enum ChimePlan { static func request(for snapshot: TimerSnapshot, settings: PomodoroSettings, now: Date) -> ChimeRequest? }
  @MainActor final class ChimeScheduler {
    static func registerCategories()                       // workEnd: KEEP_GOING; breakEnd: BACK; walkAway (Mac): KEEP_WORK, MAKE_BREAK, DROP
    func requestAuthorizationIfNeeded() async              // [.alert, .sound]
    func update(for snapshot: TimerSnapshot)               // iOS: replace pending "chime"; macOS: no-op
    func postNow(title: String, body: String, category: String?)   // macOS, used by Task 14
  }
  ```

Rules (P7):
- `ChimePlan` returns nil unless `nextChime` is after `now`.
- `workEnd` has category `workEnd`, title "Break time" and body "Your 5-minute break has started. Still working? Tap Keep going." The length is the long break when `pomodorosCompleted + 1` is a multiple of `longBreakEvery`, otherwise the short break.
- `breakEnd` has category `breakEnd`, title "Break's over" and body "Tap Back to work when you're back."
- Actions run in the background (no `.foreground` option). In `didReceive`, KEEP_GOING calls `keepGoing()` and BACK calls `back()`, through `delegate.model.perform`.
- `willPresent` shows a banner with sound.
- `AppModel` calls `scheduler.update(for:)` after every snapshot change.

- [ ] **Step 1: Write the failing tests** in `ChimePlanTests`:
  - `workEndCarriesKeepGoing`
  - `breakEndCarriesBack`
  - `nothingWhenIdlePausedOrInThePast`
  - `longBreakBodySays15Minutes`

  Run with `xcodebuild … -destination 'platform=macOS' test`. Expected: FAIL.
- [ ] **Step 2: Implement.**
- [ ] **Step 3: Run the tests and build iOS.** Expected: the tests pass and the build succeeds.
- [ ] **Step 4: Check on a simulator** if the runtime is installed. With a 1-minute work interval, background the app: the notification arrives with a Keep going action, and tapping it records `keepGoing`. Use the timer screen's state to confirm. Otherwise list the steps for Drew.
- [ ] **Step 5: Commit:** "App: add chime notifications"

---

### Task 12: Timesheet screen

**Files:**
- Create: `TimeRunner/TimeRunner/Timesheet/TimesheetView.swift`, `StretchRow.swift`, `StretchEditor.swift`, `AddStretchView.swift`, `StretchHistoryView.swift`
- Modify: `TimeRunner/TimeRunner/Settings/RootView.swift` (the Timesheet tab)

**Interfaces:**
- Consumes: `TimesheetService` (Task 7), `TimerSnapshot.segments` (Core), `AppModel` (Task 9).

Behavior (spec §5.6):
- **Day header.** Back and forward buttons, plus a date picker.
- **Rows.** The day's stretches merged with the running session's unsaved segments. Running rows are read-only and marked "Running".
- **Each row shows:**
  - the local time range and duration
  - a job color dot and "Job · Project · Sub-task"
  - a kind badge (Work, Break or Overrun)
  - a pencil mark when `edited`
  - an orange "Needs review" badge when `needsReview`
- **StretchEditor** sheet:
  - start and end pickers
  - a job, project and sub-task picker
  - Work or Break
  - "Split at…" with a time picker
  - "Merge with next", shown when the next row touches it
  - Delete
  - a history section from `history(of:)`, where each line reads "End 10:00 → 10:15 · Dec 16, 10:02 · this device/another device"
- **Toolbar.** Add a stretch, and Undo (enabled when `canUndo()`).
- After any edit with `notices`, alert "Also changed:" and list each trimmed, split or removed stretch. Errors appear as alerts with plain text, for example "That overlaps the running timer. Stop it or pick an earlier time."

- [ ] **Step 1: Implement**, with previews of a day containing an edited row, a needs-review row and a running row.
- [ ] **Step 2: Build both platforms.**
- [ ] **Step 3: Check by eye.** Add a manual stretch inside another and see the split notice. Undo it. Open the history. Take screenshots or list the steps.
- [ ] **Step 4: Commit:** "App: add the timesheet screen"

---

### Task 13: Reports screen and CSV export

**Files:**
- Create: `TimeRunner/TimeRunner/Reports/ReportsView.swift`, `ReportRangePicker.swift`, `CSVFile.swift`
- Modify: `TimeRunner/TimeRunner/Settings/RootView.swift` (the Reports tab)

**Interfaces:**
- Consumes: `ReportService` (Task 8), `ReportRange` (Core), `AppModel` (Task 9).

Behavior (spec §5.7):
- **Range.** A segmented control (Day, Week, Month, Custom) with back and forward buttons. Custom shows two date pickers. Weeks use `Calendar.current.firstWeekday`.
- **Totals.** Worked, Earnings, Paid breaks, Unpaid breaks and Pomodoros.
- **Breakdown.** Jobs expand to projects and then sub-tasks with `DisclosureGroup`. A nil name shows "No project" or "No sub-task".
- **Export.** `ShareLink` with `CSVFile: Transferable`, which uses a `FileRepresentation(exportedContentType: .commaSeparatedText)` to write `csvData` to a temp file named `csvFilename`. A "Save…" button uses `.fileExporter`. A footnote says the running stretch is included once it settles.
- Money is displayed with `.currency(code: settings.currencyCode)`. Durations use `Duration.formatted(.units(allowed: [.hours, .minutes], width: .narrow))`.

- [ ] **Step 1: Implement**, with a preview over a week of sample data.
- [ ] **Step 2: Build both platforms.**
- [ ] **Step 3: Check by eye.** Export a week, open the file in Numbers, and check that the columns match the spec header and the times match the timesheet. Take screenshots or list the steps.
- [ ] **Step 4: Commit:** "App: add reports and CSV export"

---

### Task 14: Mac: activity monitor, walk-away prompt, menu bar, main window, open at login

**Files:**
- Create: `Packages/Core/Sources/Core/Timer/LastInputTracker.swift`; Test: `Packages/Core/Tests/CoreTests/LastInputTrackerTests.swift`
- Create: `TimeRunner/TimeRunner/Mac/ActivityMonitor.swift`, `MenuBarLabel.swift`, `MenuBarContent.swift`, `WalkAwayPrompt.swift`, `MainWindow.swift`, `LoginItem.swift`, `ActivityDefaults.swift`
- Modify: `TimeRunnerApp.swift` (macOS scenes), `AppDelegate.swift`, `Settings/SettingsView.swift`

**Interfaces:**
- Consumes: `ActivityRules.decide`, `ActivitySettings` (Core, phase 1 Task 8); `TimerService.record`, `resolveWalkAway` (Task 6); `ChimeScheduler.postNow` (Task 11); the Tasks 1 spike findings.
- Produces:
  ```swift
  public struct LastInputTracker: Hashable, Sendable {      // Core: pure, no AppKit
    public init()
    public private(set) var lastInput: Date?
    public mutating func sample(now: Date, idleSeconds: TimeInterval)
    public mutating func suspend(at: Date)                  // sleep or screen lock
    public mutating func resume(at: Date)                   // wake or unlock: the next sample is only a baseline
  }
  ```

`LastInputTracker` rules. They hold whether the idle counter freezes or keeps counting during sleep, and Task 1 confirmed which happens.
- The first sample after `init` sets `lastInput = now − idle` and the baseline.
- The first sample after `resume` sets only the baseline.
- After that, a sample means new input when `idle + 1 < previousIdle + (now − previousSampleAt)`. Then `lastInput = max(lastInput, now − idle)`.
- Samples between `suspend` and `resume` are ignored.

Mac behavior (spec §5.3, §5.5, §5.10; P6):
- **ActivityMonitor** (`@MainActor`) runs every second while a session runs:
  1. Read idle seconds with the state ID chosen in Task 1, and feed the tracker.
  2. Call `ActivityRules.decide` with the thresholds from `ActivityDefaults`, which live in `UserDefaults` and default to 30 s, 60 s and 10 min.
  3. Record any decision through `model.perform { try $0.record(d.kind, effectiveAt: d.effectiveAt) }`.
  4. Post notifications when the snapshot changes:
     - deferred → "Break starts when you pause"
     - a chime break with no deferral, once the grace period has passed → "Break time"
     - onBreak to overrun → "Break's over. Start typing to resume."
     - a new `pendingWalkAway` → the walk-away notification with its three actions
- **Sleep and lock.** `NSWorkspace` sleep and wake, plus the `com.apple.screenIsLocked` and `com.apple.screenIsUnlocked` distributed notifications, map to `suspend` and `resume`.
- **Walk-away answers from the notification.** `AppDelegate`'s notification handler maps KEEP_WORK, MAKE_BREAK and DROP to `resolveWalkAway(.keepAsWork)`, `(.makeBreak)` and `(.drop)`.
- **MenuBarExtra** (`.menuBarExtraStyle(.window)`).
  - The label is the phase symbol plus `Text(timerInterval:)`: a countdown while working or on break, elapsed time in overrun, and the symbol alone when idle. If the label doesn't tick in the menu bar, wrap it in `TimelineView(.periodic(from: .now, by: 1))`.
  - The content has the target and phase, the Task 10 buttons, today's totals, and the **WalkAwayPrompt** whenever `pendingWalkAway` is set. The prompt reads "You were away 10:42–11:05" with buttons Keep as work, Make it a break and Drop it, which call `resolveWalkAway`.
  - It also has "Open TimeRunner…" and "Quit".
- **MainWindow.** `Window("TimeRunner", id: "main")` with a `NavigationSplitView` listing Timer, Timesheet, Reports, Jobs and Settings, reusing the views from Tasks 9–13. On appear, `NSApp.setActivationPolicy(.regular)` and `NSApp.activate()`. On disappear, `.accessory`.
- **Settings (Mac section).** Activity thresholds, plus "Open at login" through `SMAppService.mainApp.register()` and `unregister()`, with its status read on appear.

- [ ] **Step 1: Write the failing `LastInputTrackerTests`.** Times are seconds after `t`.
  - `typingRegisters`: samples (1 s, idle 0.2), (2 s, idle 0.1) give `lastInput == t + 1.9`.
  - `steadyIdleDoesNot`: idle 1, 2, 3 at 1 s steps keeps the first value.
  - `sleepWithAFrozenCounterFakesNothing`: suspend at 10, resume at 3610, sample (3611, idle 5) leaves `lastInput` unchanged; then (3612, idle 0.3) registers 3611.7.
  - `sleepWithACountingCounterFakesNothing`: the same, but with idle 3605.
  - `samplesWhileSuspendedAreIgnored`.

  Run `swift test --package-path Packages/Core --filter LastInputTracker`. Expected: FAIL.
- [ ] **Step 2: Implement `LastInputTracker`** and run the Core tests. Expected: all pass.
- [ ] **Step 3: Implement the Mac pieces**, with previews of the menu bar content in each phase and of the walk-away prompt.
- [ ] **Step 4: Build both platforms.**
- [ ] **Step 5: Check by eye, with work set to 1 minute and walk-away set to 1 minute.** Run the Mac app:
  - The menu bar item appears and ticks.
  - Typing through the chime defers the break, and the break starts about 60 s after typing stops, backdated.
  - The first keypress after the break ends the overrun.
  - One quiet minute of work shows the walk-away prompt on return.
  - "Open at login" shows up in System Settings › General › Login Items.

  Take screenshots of the menu bar and the prompt, or list the exact steps for Drew and say it's unverified.
- [ ] **Step 6: Commit:** "Mac: add activity sensing, walk-away, menu bar and main window"

---

### Task 15: QA checklist, docs and final verification

**Files:**
- Create: `docs/qa-checklist.md`
- Modify: `CLAUDE.md`

- [ ] **Step 1: Write `docs/qa-checklist.md`.** Use one section per device, with numbered steps and expected results Drew can repeat. Phase 2 items:
  - Chime notifications with Keep going and Back while the app is in the background.
  - One iPhone and one Mac each running their own timer; one alert per chime comes in phase 3.
  - Mac activity sensing in the sandbox: defer at the chime, the 60 s pause, overrun ending on the first input, the walk-away prompt, lock and sleep counting as no input.
  - Timesheet edits, undo and history.
  - CSV in Numbers and Excel: header, BOM, accented names.
  - Midnight and a time zone change.
  - The menu bar ticking; open at login.
  - VoiceOver on every screen, and the largest Dynamic Type size on iPhone.

  Add later-phase items from CLAUDE.md's Testing section (Siri phrases, declining the Watch's Siri prompt, Live Activity buttons, offline to online, switching iCloud accounts), each marked with its phase.
- [ ] **Step 2: Run every check:**
  - `swift test --package-path Packages/Core`
  - `swift test --package-path Packages/Store`
  - `xcodebuild … -destination 'platform=macOS' test`
  - both builds
  - `swift format lint --recursive Packages TimeRunner`
  - the license-header grep from phase 1, Task 13 (extended to `TimeRunner/`)

  Expected: all pass, lint prints nothing, and the grep prints nothing. Paste the summary lines in the report.
- [ ] **Step 3: Update CLAUDE.md.** Tick phase 2, fix the tree and commands, and add gotchas from the spike and the Xcode setup.
- [ ] **Step 4: Commit:** "Phase 2 complete: iPhone and Mac on device". Use superpowers:finishing-a-development-branch, and don't push unless Drew asks.
- [ ] **Step 5: Report to Drew.** Say what works, how to try it (the QA checklist sections to run), and what is still unverified (any check that needed a device or screenshot you didn't have).

---

## Carried forward from phase 1

Phase 1 (`Packages/Core`) is built and tested. Its reviews left these notes for the later phases. Where a note and Core's code disagree, the code is right.

### Drew's answers of 2026-12-18 (read these first)

- **The cap on hand-made breaks is built and merged; phase 2 must feed it and show it (Drew, 2026-12-18; corrected 2026-12-19).** Drew's rule (spec §5.4): a break made by hand (its times edited by hand, work turned into a break, or a break added by hand) is paid for at most the short-break length (5 minutes by default), and only if the job paid for breaks when the break started. The rest of the break, up to 60 minutes in total from its start, is unpaid break overrun, and time past 60 minutes is cut and not recorded. It was built in `Core` on the branch `core-break-cap` (commits c8adba2 and 236bd83) and merged into `main` on 2026-12-19 (pull request 1). The shape, which Drew has not confirmed (decisions record, Rulings 63 and 69 to 73): a break stretch of the paid length, then a separate unpaid `.breakOverrun` stretch right after it. `Timesheet` applies it in `add`, `setTimes` (when the times change), `setKind` (to a break) and `merge` (of two breaks); `move`, `split`, `setRate` and the other edits leave a break's length alone. The edit's result (`ChangeSet.cuts`) says when it cut a break, and undo takes it all back with the edit. Breaks the timer makes keep their scheduled length, and so does the timer's 30-minute overrun auto-end. **The Store must pass the Pomodoro short-break setting into `EditContext.shortBreak` (5 minutes if it does not) and the editor must show a cut.**
- **Overlaps after a sync flag both stretches, and nothing is trimmed** (spec §6). This is phase 3's merge applier. Core has no function for it yet.
- **Three of the answers are built in Core, and the Store and the screens must offer or honor them.** The CSV writer already puts an apostrophe in front of any text that starts with `=`, `+`, `-`, `@`, a tab or a carriage return, so the Store and the export screen add nothing. `TimesheetEdit.useRateBook(id:)` gives a hand-set rate back to the rate book, and the timesheet editor must offer it. A stop during an overrun drops the overrun and ends the session at the break's scheduled end, as the auto-end does, so the snapshot's `endedAt` is earlier than the stop action's time: keep taking `endedAt` from the snapshot, and expect no overrun stretch after such a stop.

### Phase 2 must do

- **Store the hand-set flag.** `Stretch` gained a stored `rateSetByHand`, and `Stretch.Field` has a 15th case for it. Task 3's stretch table has the column. Store rows are mapped by hand (`init(row:)` and `encode(to:)`), and `Stretch.init` has no default for the new parameter, so a forgotten mapping fails to compile instead of silently resetting every hand-set rate. `RecordTests` must round-trip a stretch with `rateSetByHand` true.
- **Give the new field a place in the timesheet screen.** The history view builds each line from a `FieldDiff`, so it needs a label for `rateSetByHand`. The editor needs a Rate control that sends `TimesheetEdit.setRate` (a nil rate means no rate, so the stretch becomes unpaid) and, for a stretch whose rate was set by hand, a way to send `TimesheetEdit.useRateBook` (Drew, 2026-12-18), which gives the stretch back to the rate book. Spec §5.6 lists "set a stretch's rate by hand" and giving it back to the rate book, and Task 12's control list has neither.
- **Keep instants whole milliseconds.** Core's instants are whole milliseconds, and `TimerAction` holds raw `Date`s. Keep `SystemTimeSource.now()` as `Date(millis: Date().millis)` and store instants in INTEGER columns. Read them as `Int64`, never `Int`: the Store package builds for watchOS, and some watches are 32-bit. If a sub-millisecond `Date` got in, a segment's `start.millis`, and the stable ID derived from it, could differ across reloads and devices.
- **Pin a date strategy for persisted JSON.** Task 3 says "default date coding", which writes each `Date` as a Double of seconds since 2001. Pick an explicit strategy that keeps whole milliseconds exact, use it for the `stretchEdit` before and after JSON and for any other JSON that holds an instant, and pin it with a round-trip test.
- **Lock edits with `lockedFrom`, not `settledThrough`.** `settledThrough` only bounds the time of new actions in `TimerEngine.clamp`. It is not a "nothing is pending before here" marker: it can pass an unanswered walk-away range. Task 7 feeds `EditContext.lockedFrom` from `TimerService.lockedFrom()`. Keep it that way.
- **Resolution actions skip `TimerEngine.clamp`.** `RunningTimerConflict.resolve` returns system actions: a `stop(.superseded)` effective at the cut and a `flagNeedsReview` at the winner's start. Either can be earlier than `settledThrough` on purpose. `clamp` would move the stop up to that boundary, and the loser would keep time after the cut. Whatever stores them, the `TimerService` or later the sync code, must store them as they are.
- **Three timers at once.** The loser's stop ID comes from the loser's session alone (`StableID`, index 1), whatever the cut. With timers A, B and C running at once, the pairs (A, B) and (A, C) give A stops with the same ID but different cuts, say 09:30 and 09:45. If the later cut survives the ID dedupe, A runs into B's time. Resolve each loser only against its next later start, or fold the cut into the ID.
- **Keep `targetPomodoro` a function of the job.** `switchTarget` compares the `WorkTarget` only, so a switch to the same target with a different `targetPomodoro` counts as no change. That is fine while the flag always comes from the job's `pomodoroByDefault`.
- **Decided by Drew, 2026-12-18: walk-away near midnight stays as built.** If idle time starts before local midnight and is detected after it, `TimerEngine.clamp` moves `markIdle` up to midnight, because the earlier day's piece has settled. Up to about 10 minutes of idle time before midnight then counts as work without asking. Phase 1 left it this way and Drew kept it, so phase 2 applies `clamp` as it is.
- **Prove the Mac sandbox spike (Task 1) before building on it.** `ActivityRules.decide` takes the last keyboard or mouse input as an optional `Date`, and it has been tested only with simulated input. Whether a sandboxed app can read that time without Input Monitoring, and what the reading does across lock and sleep, is still unproven.
- **Collapse the empty level in the report.** A `Report` is always a three-level tree: job, project, sub-task. A project with no sub-tasks still has one "no sub-task" child whose totals equal its own, and a job whose time is all outside projects has one "no project" child. The breakdown should collapse such a child instead of showing an expandable row that holds one identical row.
- **Qualify the report node IDs.** `ReportNode.id` (a `ReportKey`) is unique only among siblings. `.project(nil)` repeats under every job and `.subTask(nil)` under every project, so a `List(children:)` or `OutlineGroup` over the tree needs an ID that includes the parent path.
- **Undo can be refused.** `Timesheet.undo` now throws `.endInFuture` or `.overlapsRunningTimer`, because restoring an old range could overlap the running timer. Show "can't undo".
- **Round money in one place.** Every display of money goes through `Money.rounded`. CSV rows are rounded one by one, so the export screen should say the column can differ from the total by a few cents.
- **An overrun earns nothing.** `Stretch.amount` is 0 for an overrun whatever `paid` says.
- **Rate owners have an explicit coding.** `RatePeriod.Owner` is stored as `{kind, id}`, so the Store can map it to two columns.
- **Validate settings.** Settings are in seconds and must be validated: every duration positive, `longBreakEvery` at least 1.
- **One `isPaid`.** `isPaid` is written twice (in `Timesheet` and in `Pricing`). Make it one function so the two cannot drift.

### For the phase 3 plan

- **Stamp only what changed.** The Store must stamp exactly the fields whose canonical text (`Stretch.value(of:)`) changed. Stamping the whole record breaks "a delete beats an edit" and fills `lost` with noise. `modifiedAt` and `modifiedBy` are not fields: the Store re-stamps them after every merge, and the pull path merges (local, remote).
- **Treat `lost` as candidates.** Its entries are values for the edit history to offer, never a reason to drop something silently. Dedupe them by field, stamp and value. A field can be listed more than once, oldest stamp first, when the merge itself set it, as a crossing repair does with the needs-review flag.
- **Crossings can end differently by order.** The linked fields (spec §6) win as one set. If the merged end is then not after the start, the later device's set and end win and the stretch is flagged needs review. The repair works one pair at a time, so merging three copies in different orders can end differently until the devices exchange them.
- **One merge limit that real writes cannot reach.** A copy that already crosses can break the merge laws, so a merge can change what an earlier merge of the same copy left. Copies built from real writes and syncs never get there (610,000 crossed pairs tried, no failures). Only stamp patterns that no device can write do.
- **Decided by Drew, 2026-12-18: overlaps after sync (Q12 in phase 1's review) flag both stretches.** If two devices edit different neighboring stretches at once, each edit valid on its own device, the merged result can overlap, and overlapping stretches bill twice. Spec §6 now says the sync flags both stretches "needs review" and trims nothing (a hand edit on one device still trims its neighbor and tells the user, §5.6). It is not built: Core has no function for it yet, and it is phase 3's merge applier (see the first section above). Until it is built, treat a merged stretch as unchecked against its neighbors. Two more ways to get a bad merged result, which Drew's answer did not name: a merge can leave a stretch that crosses local midnight (the start from one device, the end from the other), which the report then counts wholly on its start day; and a stretch added by hand on one device can overlap a timer running on another, because `lockedFrom` only knows the local timer.
- **Decided by Drew, 2026-12-19: the "breaks are paid" switch has a history (Q2).** Built in `Core` (phase 1, Rulings 75 to 79). The Store keeps one `breaksPaidPeriod` row per entry, gives each new job a first entry from the beginning, writes a new entry when the setting is flipped, and prices with the history at a stretch's start. CloudKit gets one more record type for it in phase 3, and the schema only grows. Typing the rate a stretch already has still marks it hand-set and works `paid` out again, now from the setting in effect at the stretch's start, so a past break's pay can flip only if the history changed after the stretch was saved. **Open for Drew:** whether the same rate typed again should change nothing; if he says so, change `settingTheSameRateChangesNothing` first.
- **Decided by Drew, 2026-12-18: rounding in the export (Q14) stays as built.** The CSV rows are rounded one by one and the report total once, so the CSV amount column can differ from the total by a few cents. Three 1-minute stretches at $25/h give 1.26 in the CSV and 1.25 in the report. The CSV rate cell also shows two decimals. The report does not total the rounded rows.
- **Decided by Drew, 2026-12-18: pricing across midnight (Q15) stays as built.** A timer session that crosses midnight prices each piece at its own start, while a hand edit's pieces copy the first piece's price. They differ only when a rate changes exactly at a local midnight. Both paths stay as they are.
