# TimeRunner

A free, private time tracker with a Pomodoro timer built in, for iPhone, Apple Watch and Mac, synced through the user's own iCloud. Open source under AGPL-3.0-only. Owner: Drew Siegler.

**The test for every decision: know what each job owes you without stopping work to manage a timer.**

The approved design is the source of truth: `docs/superpowers/specs/2026-12-17-timerunner-design.md`. Read the relevant section before you plan or change any behavior. In that document, **(Drew)** marks Drew's decisions; never change those without asking him. **(call)** marks defaults chosen during design; follow them, and ask before you change them.

## Status

Phase 1 is built and tested: `Packages/Core` exists. The app targets, `Store`, `Integrations` and `AppIntentsKit` don't exist yet, so the rest of the layout and commands below is still the plan. Update them as each part is built, and check off each phase here as it ships.

- [x] Design approved (2026-12-17)
- [x] Phase 0: Setup (Drew does this): app ID, iCloud container and App Group, App Store Connect record, public GitHub repo
- [x] Phase 1: `Core` engine with tests
- [ ] Phase 2: iPhone and Mac, on-device only (starts with the Mac activity-sensing spike)
- [ ] Phase 3: iCloud sync (CKSyncEngine)
- [ ] Phase 4: Hands-free: App Intents, the 10 App Shortcuts, Live Activity, controls, widgets
- [ ] Phase 5: Watch app
- [ ] Phase 6: Summaries and the forgotten-timer check
- [ ] Phase 7: Calendar feeds
- [ ] Phase 8: Todoist
- [ ] Phase 9: Release: tip jar, license files, privacy policy, App Store listing

## Workflow

- **Plans:** the plans for phases 1 and 2 are in `docs/superpowers/plans/`, and phase 1 is done. Phase 2 starts from its plan. Each later phase gets a plan from `superpowers:writing-plans` before it starts.
- Carry out plans with `superpowers:subagent-driven-development` (or `superpowers:executing-plans`), on a separate branch for each phase.
- Write the test first for `Core` and `Store` (`superpowers:test-driven-development`).
- Don't say something works until you've run it (`superpowers:verification-before-completion`), and show the test or build output.
- For bugs, use `superpowers:systematic-debugging` before you propose a fix.
- These steps rely on the superpowers plugin. If it isn't installed, follow the same steps by hand.
- Commit in small steps with sign-off (`git commit -s`). Don't push or open pull requests unless Drew asks.
- After each step, tell Drew what changed, how to try it, and what to check, with steps he can repeat himself.
- **Ask Drew before you:** change any (Drew) decision, add a dependency, add a network call, deploy the CloudKit schema to production, edit license text, or change any rule for how time or pay is counted (spec §5.3–5.4).

## Non-negotiables

- **No data collection.** No analytics, telemetry, crash-reporting SDKs or ads, and no dependency that makes network calls of its own. The App Store privacy label must stay "Data Not Collected."
- **No server.** The only network traffic allowed, all of it directly from the device, is: the CloudKit private database, calendar feed URLs the user adds, and the Todoist API if the user connects it.
- **Secrets.** Calendar feed URLs and the Todoist token go in the Keychain or in CloudKit encrypted fields. Never log or print them, and never put real ones in tests or fixtures.
- **Correct money.** Never silently put time on the wrong job, let stretches overlap (that's billing twice), mix up work and break, or change past amounts when a rate changes. Every change to time or pay calculations starts with a failing test.
- **Hands-free.** Everyday actions (start, switch, sub-task, break, pause, stop) must work without opening the app.
- **No tip links.** Never put Ko-fi or any other outside tip or donation link in the app or its App Store metadata. Tips go through the in-app tip jar only, because App Review rejects outside tip links, even in the US.
- **License.** Every source file starts with this header. Dependencies must have AGPL-compatible licenses (MIT, BSD, Apache-2.0, and so on).

  ```swift
  // SPDX-License-Identifier: AGPL-3.0-only
  // Copyright (c) 2026 Andrew Siegler and TimeRunner contributors
  ```

## Identity

| What | Value |
|---|---|
| Name on the icon and in Siri | `TimeRunner` |
| App Store listing name | `TimeRunner: Pomodoro & Pay` |
| Bundle ID (shared by iOS and macOS for a single purchase) | `io.github.drewsiegler.timerunner` |
| Watch app | `io.github.drewsiegler.timerunner.watchkitapp` |
| iCloud container | `iCloud.io.github.drewsiegler.timerunner` (permanent; never rename it) |
| App Group | `group.io.github.drewsiegler.timerunner` |
| Minimum OS | iOS 26, watchOS 26, macOS 26. Put availability checks around APIs specific to Siri AI (27.3+). |

## Architecture (planned; approach B in the spec)

```
TimeRunner.xcodeproj
TimeRunner/                # app targets: iOS, watchOS, macOS (share SwiftUI where it makes sense)
Extensions/                # widgets, Live Activity, controls (iOS, watchOS, macOS)
Packages/
  Core/                    # pure Swift, built in phase 1: Export (CSV), Model, Pay (rate and break-pay history,
                           #   pricing), Reports (totals, ranges), Support (time, money, stable IDs),
                           #   Sync (field merge, running-timer conflicts), Timer (engine, walk-away and
                           #   activity rules), Timesheet (edits, undo). Summaries come in phase 6.
  Store/                   # SQLite + migrations, CKSyncEngine sync, edit history, App Group container
  Integrations/            # iCalendar feed fetch/parse, Todoist client
  AppIntentsKit/           # App Intents, App Entities, the AppShortcutsProvider (exactly 10)
docs/superpowers/specs/    # approved design
docs/superpowers/plans/    # implementation plans
```

Update this tree to match what Xcode actually creates.

- `Core` imports only Foundation: no SwiftUI, UIKit, AppKit, CloudKit or GRDB. Everything else depends on `Core`, never the other way around.
- **The timer is timestamps.** Save start times, the Pomodoro plan and the user's recorded actions. Work out the current phase and stretches with a pure function of those plus "now." Never save a counter that ticks. For live displays, use SwiftUI `Text` that counts from a date.
- **Pass in the clock.** Don't call `Date()` or `Date.now` inside `Core`. Take a clock or a "now" value as a parameter so tests give the same result every time.
- **One running timer across all devices.** The conflict rules (spec §6) live in `Core` with tests:
  - When two timers start, the later start wins, and both stretches get flagged "needs review."
  - When the same stretch is edited on two devices, the last edit wins for each field, except that job, project, sub-task, work or break, rate, hand-set flag, paid flag and start time win together as one set. If the merged end then isn't after the start, the later device's set and end win and the stretch is flagged "needs review." The losing values stay in the edit history.
  - When a sync leaves neighboring stretches overlapping, both get flagged "needs review," and nothing is trimmed (phase 3).
  - A delete beats an edit, but the deleted stretch can still be restored.
- **Make the schema ready for sync from day one,** even before phase 3: UUIDs created on the device where the action happened, soft deletes (tombstones), and modification timestamps.
- **Watch and iPhone:** WatchConnectivity carries timer state instantly, and iCloud stays the source of truth. Because each change keeps the UUID from its original device, it can arrive by both routes without being duplicated.
- **SQLite layer:** try Point-Free's SQLiteData (MIT) first. Use it only if its CloudKit sync works on watchOS and lets us apply our own conflict rules. Otherwise, use GRDB with our own CKSyncEngine code.

## Commands (planned; fix the scheme names once the project exists)

| Command | What it does |
|---|---|
| `swift test --package-path Packages/Core` | Core unit tests. Fast; run them constantly. |
| `swift test --package-path Packages/Store` | Store tests: database, migrations, conflict scenarios (fake CloudKit). |
| `xcodebuild -scheme TimeRunner -destination 'generic/platform=iOS Simulator' build` | Build the iPhone app |
| `xcodebuild -scheme TimeRunner -destination 'platform=macOS' build` | Build the Mac app |
| `xcodebuild -scheme 'TimeRunner Watch App' -destination 'generic/platform=watchOS Simulator' build` | Build the Watch app |
| `xcodebuild -scheme TimeRunner -destination 'platform=iOS Simulator,name=<device>' test` | iPhone tests. Pick `<device>` from `xcrun simctl list devices available`. |
| `swift format lint --recursive Packages TimeRunner` | Lint (swift-format comes with the Swift 6 toolchain) |

If Xcode's MCP server is connected (`claude mcp add --transport stdio xcode -- xcrun mcpbridge`, after turning it on in Xcode › Settings › Intelligence), use its build and test tools, because they return errors in a structured form.

## Environment

- The current Xcode 27 release on a Mac. Sign with Drew's Apple Developer team using automatic signing. iCloud, App Groups and push notifications need the paid team, not a personal team.
- No API keys or environment variables in the repo. Users enter their own Todoist token in the app.

## Code style

- Swift 6 language mode with complete strict concurrency. Any `@unchecked Sendable` needs a comment explaining why it's safe.
- SwiftUI everywhere. Use AppKit or UIKit only where SwiftUI can't do the job (for example, sensing activity on the Mac).
- Use `@Observable`, not `ObservableObject`. Use async/await; no Combine in new code.
- **Money is `Decimal`, never `Double`.** Round only for display (to the cent) and for CSV (two decimals). Rates and the "breaks are paid" setting each have a history with start dates, and a stretch uses the rate and the setting in effect when it started.
- Store times as UTC instants plus the identifier of the time zone where they were recorded. Group reports by local date, and split stretches at local midnight.
- No force unwraps or `try!` outside tests.
- Logging: `os.Logger`, with `privacy: .private` for user data. Never log feed URLs or tokens.
- New tests use Swift Testing (`import Testing`, `@Test`, `#expect`), not XCTest.
- User-facing strings go in String Catalogs. English only for now, but keep them translatable.

## Testing

- `Core`: table-driven tests for every Pomodoro and break case in spec §5.3: Keep going, Back, overrun (including the 30-minute auto-end), breaks taken by hand, the walk-away prompt, switching jobs during a break, jobs with Pomodoro off, the midnight split, and daylight saving changes.
- Pay: rate and break-pay changes with backdated edits, project overrides, unpaid jobs, paid and unpaid breaks, and overrun never being paid.
- Sync: two simulated devices for each conflict rule.
- UI: a preview for every view; UI tests only where they're cheap.
- A manual QA checklist in `docs/qa-checklist.md` (create it in phase 2): Siri phrases on each device (including what happens when the Watch's Siri prompt is declined), one alert per chime, Live Activity buttons, going from offline to online, switching iCloud accounts, and Mac activity sensing in the sandbox.

## Gotchas (checked December 2026; details in spec §3)

- **App Shortcuts:** an app can have at most 10; more is a build error. Every phrase must include `\(.applicationName)`. Phrases can't contain `String` parameters, so Siri asks for a new sub-task's name as a follow-up. Call `updateAppShortcutParameters()` on the shortcuts provider whenever jobs, projects or sub-tasks change.
- **Siri AI (27.3+)** can run our App Intents from natural speech. Classic App Shortcuts are still the baseline everywhere else.
- **Siri on Watch** needs its own `AppShortcutsProvider` in the watch target. If the user declines the watch's Siri prompt, there's no obvious way to turn it back on, so test that path and document it.
- **CKSyncEngine** needs the iCloud (CloudKit) capability plus push: the Push Notifications capability, and on iOS the Remote notifications background mode. Use the private database and a custom zone only.
- **CloudKit's production schema can only grow.** Record types and fields can't be deleted once they're deployed to production. Get Drew's OK before the first production deploy.
- **Local notifications** are fixed when they're scheduled, and iOS allows only 64 pending per app. Reschedule the summaries and the forgotten-timer check whenever data or activity changes.
- **Live Activities** end after 8 hours, so start a fresh one for long sessions.
- **Mac sandbox:** reading the time since the last input (`CGEventSource.secondsSinceLastEventType`) has to be proven in the phase 2 spike. The fallback is the Input Monitoring permission.
- **macOS 26 can show the iPhone's Live Activity in the Mac menu bar.** Make sure that doesn't leave two timers up there.
- **Todoist:** its sign-in flow (OAuth) needs a client secret that an open-source app can't keep, so use only the user's personal API token (Todoist's unified API v1).
- **Calendar feeds:** handle RRULE, EXDATE, RECURRENCE-ID overrides, all-day events and TZID/VTIMEZONE. Feeds never log time on their own.
- **Core on 32-bit watches:** some watches are 32-bit, where `Int` can't hold a timestamp in milliseconds. `Millis` stays `Int64` and is never converted to `Int`.
- **CSV quoting:** Swift treats `"\r\n"` as one `Character`, and a combining mark fuses with a neighboring comma or quote, so the CSV writer scans Unicode scalars, not characters.
- **Decimal sums:** `Decimal` addition isn't associative, so reports add in one fixed order (stretches by start, then ID text; a parent adds its children in sorted order). Another order can change the last digits.
- **`swift test` warnings:** with only the Command Line Tools selected, it prints three harmless `ld` search-path warnings. Ignore them.

## Keeping this file useful

When something non-obvious costs you time, add a one-line gotcha here. Keep this file under about 200 lines, and put longer detail in `docs/`.
