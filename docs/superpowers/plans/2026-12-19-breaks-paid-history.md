# Break-pay history Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A job's "breaks are paid" setting gets a dated history, and everything that prices a stretch asks it at the stretch's start.

**Architecture:** A new record `BreaksPaidPeriod` and a lookup `BreaksPaidBook`, copied from `RatePeriod` and `RateBook`. `Pricing.price` and `EditContext` take the book instead of a `Bool` or a `[UUID: Bool]`. The `Timesheet` edits that re-price a stretch ask it at the stretch's start. `Job.breaksPaid` is removed. A change to the history never touches a saved stretch.

**Tech Stack:** Swift 6.2, Swift Testing, `Packages/Core` (Foundation only).

**Spec:** `docs/superpowers/specs/2026-12-19-breaks-paid-history-design.md` (approved by Drew, 2026-12-19). Task 4 also updates `docs/superpowers/specs/2026-12-17-timerunner-design.md` §3 and §5.4.

## Global Constraints

- "`Core` imports only Foundation: no SwiftUI, UIKit, AppKit, CloudKit or GRDB."
- "Pass in the clock. Don't call `Date()` or `Date.now` inside `Core`."
- "Money is `Decimal`, never `Double`."
- "No force unwraps or `try!` outside tests."
- "New tests use Swift Testing (`import Testing`, `@Test`, `#expect`), not XCTest."
- Every source file starts with `// SPDX-License-Identifier: AGPL-3.0-only`, then `// Copyright (c) 2026 Andrew Siegler and TimeRunner contributors`.
- "Correct money. Never silently put time on the wrong job, let stretches overlap (that's billing twice), mix up work and break, or change past amounts when a rate changes. Every change to time or pay calculations starts with a failing test."
- "Make the schema ready for sync from day one: UUIDs created on the device where the action happened, soft deletes (tombstones), and modification timestamps."
- "Commit in small steps with sign-off (`git commit -s`). Don't push or open pull requests unless Drew asks." Each commit message ends with `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.
- Committed docs contain no emails, machine paths or URLs.
- The 302 existing tests keep their meaning: each switch value they used becomes an entry from the beginning.
- Commands: `swift test --package-path Packages/Core`, `swift format lint --recursive Packages` (clean means no output).

## Review Focus

1. **A break that starts exactly when the setting changes:** the new setting applies from that instant, and one millisecond earlier the old one still applies. (Task 1 lookup tests; Task 2 tests 3 and 4.)
2. **Two devices add an entry for the same job at the same instant:** every device picks the same winner (the later edit, then the greater ID), whatever order the records arrive in. (Task 1.)
3. **A break typed in by hand across local midnight, where the setting changes at midnight:** its pieces share the flag judged at the break's start (one price per stretch, as Q15 keeps for rates), not two flags. (Task 2 test 13.)
4. **A stretch with a hand-set rate is moved across a change:** it keeps its stored rate and flag, as it keeps its rate today. (Task 2 test 12.)
5. **An entry backdated before saved stretches:** nothing in `apply` re-prices them, and a stretch edited later is judged by the backdated entry. (Task 2 tests 9 and 10.)

---

### Task 1: The entry and the book

**Files:**
- Create: `Packages/Core/Sources/Core/Model/BreaksPaidPeriod.swift`, `Packages/Core/Sources/Core/Pay/BreaksPaidBook.swift`
- Create (test): `Packages/Core/Tests/CoreTests/BreaksPaidBookTests.swift`
- Modify (test): `Packages/Core/Tests/CoreTests/StoredJSONTests.swift`, `Packages/Core/Tests/CoreTests/Support/Fixtures.swift`

**Interfaces:**
- Consumes: `RecordMeta`, `iso`, `testID`, `meta`, `jobA`, `jobB` (existing fixtures).
- Produces:
  - `public struct BreaksPaidPeriod: Identifiable, Hashable, Sendable, Codable` with `id: UUID`, `jobID: UUID`, `effectiveFrom: Date?` (nil = from the beginning), `breaksPaid: Bool`, `meta: RecordMeta`, and `init(id:jobID:effectiveFrom:breaksPaid:meta:)`. Private `CodingKeys` fix the stored names `id, jobID, effectiveFrom, breaksPaid, meta`.
  - `public struct BreaksPaidBook: Sendable` with `init(_ periods: [BreaksPaidPeriod])` (deleted entries ignored) and `func paysForBreaks(jobID: UUID, at instant: Date) -> Bool`. The winner is the entry for that job with the latest `effectiveFrom <= instant` (nil sorts earliest); ties go to the later `meta.modifiedAt`, then the greater `id.uuidString`; no entry in effect means `false`. It copies `RateBook.winningRate` and `RateBook.beats`.
  - Tests only, in `Fixtures.swift`: `func breaksPaidBook(paid jobs: UUID...) -> BreaksPaidBook`, a book where each listed job pays for breaks from the beginning and every other job does not.

- [ ] **Step 1: Write the failing lookup tests** in `BreaksPaidBookTests.swift`, with a local `entry(_ n: Int, _ job: UUID = jobA, from: String?, _ paid: Bool, modified: String = "2026-12-01T00:00:00Z", deleted: Bool = false) -> BreaksPaidPeriod` (as `PayTests.period` does):
  - `noEntryMeansBreaksAreUnpaid`: `BreaksPaidBook([])` gives `false` for job A at `2026-12-16T00:00:00Z`.
  - `anEntryFromTheBeginningAppliesAtEveryInstant`: `[entry(1, from: nil, true)]` gives `true` at `.distantPast`, at `2026-12-16T00:00:00Z` and at `.distantFuture`.
  - `anEntryAppliesFromItsStartInstant`: `[entry(1, from: "2026-12-10T17:00:00Z", true)]` gives `false` at `2026-12-10T16:59:59.999Z` and `true` at `2026-12-10T17:00:00Z` and later.
  - `theLatestStartInEffectWins`: entries `(1, nil, false)`, `(2, "2026-12-10T17:00:00Z", true)`, `(3, "2026-12-12T17:00:00Z", false)` give `false` on 12-09, `true` at 12-10T17:00 and on 12-11, `false` at 12-12T17:00 and on 12-20.
  - `entriesStartingTogetherGoToTheLaterEdit`: two entries for the same start, `true` modified 09:00 and `false` modified 10:00, give `false` in both input orders. With equal `modified`, the one whose `testID` string is greater wins (`entry(3)` over `entry(2)`).
  - `deletedEntriesAreIgnored`: `(1, nil, false)` and a deleted `(2, "2026-12-10T17:00:00Z", true)` give `false` on 12-11.
  - `jobsAreIndependent`: with one entry, job A paid from the beginning, job A gives `true` and job B `false`; the reverse holds for an entry on job B.
  - `theOrderOfTheEntriesDoesNotMatter`: every permutation of four entries (including a same-start pair) gives the same answer at five instants.
  - `aFutureEntryDoesNotApplyYet`: `(1, nil, false)`, `(2, "2027-01-01T08:00:00Z", true)` give `false` at `2026-12-16T21:00:00Z` and `true` at `2027-01-01T08:00:00Z`.
- [ ] **Step 2: Write the failing stored-format test** `aBreaksPaidPeriodNamesItsJobAndSetting` in `StoredJSONTests.swift`, under the "Rate periods" mark, using the file's `pin`, `t0`, `metaText` and `idA`:
  - `BreaksPaidPeriod(id: testID(0x79), jobID: jobA, effectiveFrom: t0, breaksPaid: true, meta: meta(t0))` pins `{"breaksPaid":true,"effectiveFrom":819133200,"id":"00000000-0000-4000-8000-000000000079","jobID":"\#(idA)","meta":\#(metaText)}`.
  - `BreaksPaidPeriod(id: testID(0x7A), jobID: jobA, effectiveFrom: nil, breaksPaid: false, meta: meta(t0))` pins `{"breaksPaid":false,"id":"00000000-0000-4000-8000-00000000007A","jobID":"\#(idA)","meta":\#(metaText)}`.
- [ ] **Step 3: Run to verify it fails.** Run `swift test --package-path Packages/Core --filter BreaksPaidBookTests`. Expected: the build fails with "cannot find 'BreaksPaidBook' in scope" (the types do not exist).
- [ ] **Step 4: Implement** `BreaksPaidPeriod` and `BreaksPaidBook` as specified above, and the `breaksPaidBook(paid:)` fixture (each listed job gets one entry from the beginning with `meta(iso("2026-01-01T00:00:00Z"))` and IDs `testID(0xB000 + n)`).
- [ ] **Step 5: Run to verify it passes.** Run `swift test --package-path Packages/Core`. Expected: every test passes, including the new ones. Run `swift format lint --recursive Packages`; fix with `swift format format --in-place <file>` until it prints nothing.
- [ ] **Step 6: Commit.** `git add` the four files, then `git commit -s` with the message "Core: a dated history of the breaks-paid switch" (body: the entry, the book, the tie rules copied from rates).

### Task 2: Price by the setting at the stretch's start

**Files:**
- Modify: `Packages/Core/Sources/Core/Pay/Pricing.swift`, `Packages/Core/Sources/Core/Timesheet/Timesheet.swift`
- Modify (test): `PayTests.swift`, `TimerEngineDayTests.swift`, `TimesheetTests.swift`, `BreakCapTests.swift`, `BreaksPaidBookTests.swift` (all under `Packages/Core/Tests/CoreTests/`)
- Create (test): `Packages/Core/Tests/CoreTests/BreaksPaidHistoryTests.swift`

**Interfaces:**
- Consumes: Task 1's `BreaksPaidBook`, `paysForBreaks(jobID:at:)` and the `breaksPaidBook(paid:)` fixture.
- Produces:
  - `Pricing.price(kind: Stretch.Kind, target: WorkTarget, start: Date, rates: RateBook, breaksPaid: BreaksPaidBook) -> Price`. A break is paid only if it has a rate and `breaksPaid.paysForBreaks(jobID: target.jobID, at: start)`. Work and overrun are unchanged.
  - `EditContext.breaksPaid: BreaksPaidBook` (replaces `[UUID: Bool]`) and the same type for the init parameter `breaksPaid:`. Its doc comment says: the break-pay history, looked up at a stretch's start; a job with no entry in effect counts as not paying for breaks.
  - In `Timesheet`'s private `EditSession`: `paysForBreaks(_ target: WorkTarget, at start: Date) -> Bool` replaces `breaksPaid(_:)`, and `isPaid(kind:hasRate:target:start:)` gains `start`. The `.setKind` and `.setRate` cases pass `stretch.start`; `price(kind:target:start:)` passes `context.breaksPaid`.

- [ ] **Step 1: Move the existing call sites to the new form** (they stop compiling, which is expected): in `PayTests.swift` the six `Pricing.price` calls around lines 62 to 79 (`breaksPaid: true` becomes `breaksPaidBook(paid: <the target's job>)`, `false` becomes `breaksPaidBook()`); in `TimerEngineDayTests.swift` the call near line 141 (`breaksPaidBook(paid: overrun.target.jobID)`); the `context` helpers of `TimesheetTests` and `BreakCapTests` (`breaksPaid: breaksPaidBook(paid: jobA)`, which keeps job B unpaid).
- [ ] **Step 2: Write the failing pricing tests** in `BreaksPaidBookTests.swift` (rates: job A 50 from the beginning, job B none):
  - `aBreakIsJudgedByTheSettingAtItsStart`: book `(1, nil, false)`, `(2, "2026-12-16T20:00:00Z", true)`; a `.breakTime` priced at `2026-12-16T19:59:59Z` is `Price(hourlyRate: 50, paid: false)`, and at `2026-12-16T20:00:00Z` is `Price(hourlyRate: 50, paid: true)`.
  - `aPaidSettingDoesNotPayABreakWithoutARate`: a paying book, target B: `Price(hourlyRate: nil, paid: false)`.
  - `workAndOverrunIgnoreTheSetting`: with a paying book and with an empty one, `.work` is `paid: true` and `.breakOverrun` is `paid: false`.
- [ ] **Step 3: Write the failing history tests** in `BreaksPaidHistoryTests.swift`. Fixture: `at("HH:mm")` and `now = 2026-12-17T20:00:00Z` as in `BreakCapTests`; rates job A 60 and job B 30, both from the beginning (a paid minute of A is worth 1); two histories for job A, `turnedOn` = `(nil, false)` then `(at("12:00"), true)`, and `turnedOff` = `(nil, true)` then `(at("12:00"), false)`; `context(_ book:)` with `shortBreak: 300`, device B and `sequentialIDs(from: 101)`; `saved(...)` builds a timer stretch with the given kind, start, minutes, `paid`, rate and `rateSetByHand`. Each row is one `@Test`; "head" is the first stretch of the change set.

| # | Test name | Setup | Edit | Expect |
|---|---|---|---|---|
| 1 | `turnedOnTodayAnOldBreakStaysUnpaidWhenItsStartMoves` | `turnedOn`; break A 09:00, 5 min, `paid: false` | `.setTimes` start 09:01, end 09:05 | head `paid == false`, `hourlyRate == 60` |
| 2 | `turnedOffTodayAnOldPaidBreakStaysPaidWhenItsStartMoves` | `turnedOff`; break A 09:00, 5 min, `paid: true` | same | head `paid == true` |
| 3 | `aBreakAddedUsesTheSettingAtItsStart` | `turnedOn`; empty day | four separate `.add` of a break A: 10:00 to 10:05, 11:55 to 12:00, 12:00 to 12:05, 13:00 to 13:05 | head `paid` is false, false, true, true |
| 4 | `aBreakStartingBeforeAChangeIsUnpaidForItsWholeLength` | `turnedOn` | `.add` break A 11:58 to 12:03 | one change, `paid == false`, `amount == 0` |
| 5 | `movingToAnotherJobUsesThatJobsSettingAtTheStart` | A pays from the beginning, B has no entry; break A 13:00, 5 min, rate 60, `paid: true` | `.move` to B; then a B break (rate 30, `paid: false`) `.move` to A | first: `hourlyRate == 30`, `paid == false`; second: `hourlyRate == 60`, `paid == true` |
| 6 | `turningWorkIntoABreakUsesTheSettingAtItsStart` | `turnedOn`; work A 09:00 and work A 13:00, 5 min each | `.setKind(.breakTime)` on each; `.setKind(.work)` on a break | `paid` false, true; the break turned to work is `paid == true` |
| 7 | `typingARateUsesTheSettingAtTheStart` | `turnedOn`; break A 09:00 and break A 13:00, 5 min each | `.setRate(id, 70)` on each; `.setRate(id, nil)` on the 13:00 one | `paid` false, true, then false; `rateSetByHand` true |
| 8 | `givingTheRateBookBackUsesTheSettingAtTheStart` | `turnedOn`; hand-set break A 13:00 (rate 99, `paid: false`) and hand-set break A 09:00 (rate 99, `paid: true`) | `.useRateBook` on each | 13:00: rate 60, `paid == true`; 09:00: rate 60, `paid == false`; `rateSetByHand` false |
| 9 | `editsThatDoNotRePriceKeepTheStoredFlag` | `turnedOff`; break A 13:00, 5 min, `paid: true` (the history now says unpaid there) | end-only `.setTimes` to 13:04; `.split` at 13:02; `.delete` then `.restore` | `paid == true` on every piece and after the restore |
| 10 | `aBackdatedEntryLeavesSavedStretchesAloneUntilTheyAreRePriced` | history `(nil, true)`, `(at("12:30"), false)`; work A 08:00 for 60 min; break A 13:00, 5 min, `paid: true` | `.setTimes` on the work stretch (end only); then `.setTimes` on the break to start 13:01 | the first change set holds only the work stretch; the second gives the break `paid == false` |
| 11 | `theCapFollowsTheHistory` | `turnedOn`; empty day | `.add` break A 10:00 to 10:20; `.add` break A 13:00 to 13:20 | the pieces' `amount`s sum to 0 for the 10:00 break and to 5 for the 13:00 break (5 paid minutes, then an unpaid overrun) |
| 12 | `aHandSetRateStretchMovedAcrossAChangeKeepsItsFlag` | `turnedOn`; break A 09:00, 5 min, rate 99, `rateSetByHand: true`, `paid: false` | `.setTimes` start 13:00, end 13:05 | `hourlyRate == 99`, `paid == false` |
| 13 | `aBreakAcrossMidnightKeepsOneFlag` | history `(nil, false)`, `(2026-12-17T08:00:00Z, true)`; empty day | `.add` break A 2026-12-17T07:58:00Z to 08:03:00Z with `timeZoneID: la` | two changes (23:58 to 00:00 and 00:00 to 00:03), both `paid == false` |

- [ ] **Step 4: Run to verify it fails.** Run `swift test --package-path Packages/Core`. Expected: the build fails with a type mismatch on `breaksPaid:` (a `BreaksPaidBook` where `Bool` or `[UUID: Bool]` is expected).
- [ ] **Step 5: Implement** `Pricing.price`, `EditContext` and the `EditSession` helpers with the signatures above. Update the doc comments of `EditContext.breaksPaid` and the `Timesheet` type (a stretch is priced by the rate and the break-pay setting in effect at its start).
- [ ] **Step 6: Run to verify it passes.** Run `swift test --package-path Packages/Core`. Expected: every test passes, the 302 old ones unchanged in meaning.
- [ ] **Step 7: Mutation checks** (each change is made, the named tests must fail, and then it is reverted with `git checkout -- <file>`): (a) in `paysForBreaks(_:at:)` look up at `context.now` instead of `start`: tests 1, 2, 3 and 4 fail; (b) in `Pricing.price` use `true` for the break case: the `aBreakIsJudgedByTheSettingAtItsStart` test fails; (c) in `.setRate` pass `stretch.end` instead of `stretch.start`: test 7 fails. Re-run the full suite after the last revert and confirm it passes.
- [ ] **Step 8: Lint, then commit.** `swift format lint --recursive Packages` prints nothing. Commit with "Core: price a break by the setting at its start" (body: Pricing, EditContext and the timesheet edits that re-price).

### Task 3: Remove the single switch from the job

**Files:**
- Modify: `Packages/Core/Sources/Core/Model/Catalog.swift`
- Modify (test): `Packages/Core/Tests/CoreTests/StoredJSONTests.swift`, and every other test that builds a `Job(...)` (find them with `grep -rn "Job(" Packages/Core/Tests`)

**Interfaces:**
- Consumes: nothing from earlier tasks.
- Produces: `Job.init(id:name:colorName:symbolName:pomodoroByDefault:archivedAt:meta:)`, with no `breaksPaid`.

- [ ] **Step 1: Write the failing change.** In `StoredJSONTests.jobProjectAndSubTaskKeys` drop `breaksPaid: true` from the `Job(...)` call and `"breaksPaid":true,` from both pinned texts; drop the argument from every other `Job(...)` in the tests.
- [ ] **Step 2: Run to verify it fails.** Run `swift test --package-path Packages/Core`. Expected: the build fails with "missing argument for parameter 'breaksPaid' in call".
- [ ] **Step 3: Remove** the `breaksPaid` property and init parameter from `Job` in `Catalog.swift`.
- [ ] **Step 4: Run to verify it passes.** Run the full suite and `swift format lint --recursive Packages`. Expected: all pass, lint prints nothing. Check `grep -rn "breaksPaid" Packages/Core/Sources` lists only `BreaksPaidBook`, `BreaksPaidPeriod`, `Pricing` and `Timesheet` uses of the new types.
- [ ] **Step 5: Commit** with "Core: a job no longer has a single breaks-paid switch".

### Task 4: Docs

**Files:**
- Modify: `docs/phase-1-decisions.md`, `docs/superpowers/specs/2026-12-17-timerunner-design.md`, `docs/superpowers/plans/2026-12-17-phase-2-iphone-and-mac.md`, `CLAUDE.md`

**Interfaces:**
- Consumes: the final names and the test count from Tasks 1 to 3.
- Produces: docs that say the same thing as the code. Write every status as a dated fact ("built in `Core` on 2026-12-19"), never as "not merged" or "on the branch", so a merge makes none of it stale.

- [ ] **Step 1: Decisions record.** Rewrite the Q2 section as answered by Drew on 2026-12-19 ("let's build a real history"), built in `Core`, with Rulings 75 to 79; keep the history of his two questions of 2026-12-18. Update the Q2 rows of the answers table and the status table, summary item 2, the wrinkle paragraph (typing a rate a stretch already has can flip a flag now only if the history changed after the stretch was saved), and the test-count line. Add Rulings 75 to 79 after Ruling 74: (75) the switch has a dated history copied from rates; (76) saved stretches never change when the history changes, and only the re-pricing edits read it; (77) no entry in effect means breaks are unpaid, and the Store gives each new job a first entry from the beginning; (78) `Job.breaksPaid` is removed and `EditContext` and `Pricing` take the book, with the names as my calls; (79) how it was tested (the tests of Tasks 1 and 2, the mutation checks, the review) and the limits (no re-price of a date range; midnight pieces share one flag, as for rates).
- [ ] **Step 2: Spec.** In §3 (Job) say the job has a history of whether breaks are paid, in dated entries like rates, and keep the `(call)` that it is per job. In §5.4 say a break is paid only if the job paid for breaks when the break started, and that a change never rewrites a saved stretch, marked `**(Drew, 2026-12-19)**`. In goal 2 add "with a history".
- [ ] **Step 3: Phase 2 plan.** Update the Store parts that name the old switch: the `job` table has no `breaksPaid` column and a new `breaksPaidPeriod` table mirrors `ratePeriod` (also its index and the table-list test); `createJob` and `updateJob` lose `breaksPaid` and a new call writes an entry (`effectiveFrom` nil for the first one, today by default and an earlier date allowed afterwards); a `breaksPaidPeriods(jobID:)` read mirrors `ratePeriods(jobID:)`; a settled timer segment is priced with the book at its start; the `EditContext` is built from the book; and note that CloudKit gets the new record type in phase 3. Find each place with `grep -n -i "breaksPaid\|breaks_paid\|ratePeriod" docs/superpowers/plans/2026-12-17-phase-2-iphone-and-mac.md`.
- [ ] **Step 4: CLAUDE.md.** Say the break-pay setting has a history too in the "Money is `Decimal`" bullet, the `Pay` line of the layout comment and the Pay testing bullet. Keep the file under about 200 lines.
- [ ] **Step 5: Check and commit.** `grep -rn -i "no history\|has no history" docs CLAUDE.md` finds only the history of Drew's question; no emails, machine paths or URLs in the added lines. Commit with "Docs: the breaks-paid switch has a history".

### Task 5: Final gates

- [ ] **Step 1:** Run the full suite and note the test and suite counts, run the lint, and check that every Swift file starts with the two header lines (`Package.swift` keeps its tools-version line first), that `grep -rn "Date()\|UUID()\|Date.now\|try!\| as! " Packages/Core/Sources` prints nothing, and that `Core` imports only Foundation.
- [ ] **Step 2:** Have a fresh reviewer read the branch diff against `main` for the pay logic (the lookup, the re-pricing edits, the cap, the stored format) and the docs. Fix what it finds in one round, each fix with its test first, and re-run the gates.
- [ ] **Step 3:** Report to Drew with the commit list, the counts, what to check and the finishing choices (merge locally, push and open a pull request, or keep the branch). Do not push.
