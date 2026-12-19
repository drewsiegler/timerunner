# Break-pay history: design

*Date: 2026-12-19. Status: approved by Drew on 2026-12-19 ("Approve, build it"), after he decided Q2 the same day ("let's build a real history"). A short design for a small change.*

## Intent

Each job has a switch for whether its breaks are paid. Today it is one yes/no on the job, and some edits work a stretch's paid flag out again from the switch as it is now. So if a job's switch is turned on today and an old break is then edited, that break can become paid (the decisions record's Q2 and Ruling 53). Drew wants the switch to have a history, like rates, so a break is judged by the setting that applied when it started.

## Goals

- A job's break-pay setting has a dated history. A stretch is judged by the setting in effect at its start, for its whole length.
- A change to the history never rewrites a saved stretch (CLAUDE.md: never change past amounts).
- The same rules as the rate history wherever they apply: the latest start wins, ties go to the later edit, deleted entries are ignored, and a nil start means "from the beginning". The two histories then behave alike and sync alike.

## Non-goals

- No re-pricing of saved stretches when the history changes, and no "re-price this date range" action. That would be a phase 2 feature if Drew wants it.
- No per-project override of the switch (spec §3 keeps it per job).
- No screens, Store or CloudKit code (phases 2 and 3). This change is in `Packages/Core`, the docs and the phase 2 plan.
- No change to the break cap's numbers, the 30-minute auto-end, or how the timer builds stretches.

## Anti-goals (a failure even if the tests pass)

- A way to price a break from today's switch by accident. The old `Bool` and `[UUID: Bool]` forms are removed, not kept beside the new one.
- Any change to a saved stretch's amount from adding or backdating an entry.

## Constraints

CLAUDE.md applies: tests first; `Core` imports only Foundation; no `Date()`; no force unwraps; every source file starts with the license header; money stays `Decimal`. The old tests keep their meaning: each switch value they used becomes an entry from the beginning.

## Approaches considered

1. **Keep the single switch** (today). The Q2 surprise stays. Ruled out by Drew's decision.
2. **Freeze the paid flag when a stretch is edited.** Cheaper, but an edit that moves a break to another day or job still needs a setting for the new date, and a frozen flag cannot say what the setting was. Half a fix.
3. **A list of changes inside the job record.** Two devices that each change the switch would overwrite each other's whole list when they sync.
4. **Fold the switch into the rate periods.** It ties the two together: a rate change would have to restate the switch, and a project's rate period has no switch.
5. **Separate dated entries per job, like rates (chosen).** Each change is its own record, so devices merge safely, and the lookup can copy `RateBook`.

## Design

**Model.** `BreaksPaidPeriod`: `id`, `jobID`, `effectiveFrom` (nil = from the beginning), `breaksPaid`, `meta`. Its stored key names are fixed, as `RatePeriod`'s are.

**Lookup.** `BreaksPaidBook(periods)` ignores deleted entries. `paysForBreaks(jobID:at:)` returns the `breaksPaid` of the entry for that job with the latest `effectiveFrom` on or before the instant. Ties go to the later `modifiedAt`, then to the greater `id.uuidString`. No entry in effect means `false`.

**Pricing.** `Pricing.price(..., breaksPaid: BreaksPaidBook)` asks the book at the stretch's `start`: a break is paid only if it has a rate and the job paid for breaks at that start. Work and overrun are unchanged.

**Timesheet.** `EditContext.breaksPaid` becomes a `BreaksPaidBook`. Every edit that re-prices a stretch asks the book at the stretch's start, which is the new start when the edit moves it: add, setTimes with a moved start (when the rate is not set by hand), move to another job or project, setKind, setRate and useRateBook. Edits that do not re-price (an end-only time edit, split, merge, delete, restore, undo) keep the stored flag. The break cap's paid part follows the stored flag, so it follows the history too.

**Job.** `Job.breaksPaid` is removed. Core never read it, nothing is stored yet, and a second source of truth would bring the old surprise back.

**Phase 2 and 3 (docs only now).** The Store gives each new job a first entry from the beginning, writes a new entry when the switch is flipped (today by default, an earlier date allowed), prices a settled timer segment with the book at its start, and builds the `EditContext` from the book. CloudKit gets one more record type in phase 3; its schema can only grow, so settling the shape now is cheap.

## Tests (written first)

- **Lookup:** no entry, from the beginning, before and at and after a start, the later start wins, same-start ties (`modifiedAt`, then id), deleted entries ignored, jobs independent, input order irrelevant, a future entry.
- **Pricing:** a break is paid only with a rate and the switch at its start; work and overrun are unaffected; the setting changes between two starts.
- **Timesheet:** each re-pricing edit uses the setting at the stretch's start. That includes the Q2 case in both directions: the switch turned on today and an old break edited stays unpaid, and the switch turned off today and an old paid break edited stays paid. Edits that do not re-price keep the stored flag. A break that starts before a change keeps the old setting for its whole length. The cap follows the history. A backdated entry leaves saved stretches alone.
- **Stored format:** the entry's JSON is pinned, and `Job` no longer has the field.

## Left to the builder (my calls, marked in the decisions record)

The names (`BreaksPaidPeriod`, `BreaksPaidBook`, `paysForBreaks(jobID:at:)`) and the JSON key names are the builder's calls. The decisions record gets Q2 answered and new Rulings from 75. The spec (§3 Job, §5.4), the phase 2 plan's Store parts and CLAUDE.md are updated to match.
