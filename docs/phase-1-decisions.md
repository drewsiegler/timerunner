# Phase 1 decisions: what was decided for you, and what is still yours

This is the record of every call made on your behalf while phase 1 (`Packages/Core`) was built on the `phase-1-core` branch: the 41 commits after 35ee07e, up to 52f65a3, as of 2026-12-18. The record itself, the half-cent rounding fix (e99cb1f, Ruling 57) and the work done from your answers of 2026-12-18 come after those 41 and are not counted in them. Every commit after 3f1fe60 (the note that the rounding fix was applied) is: 335239d (the CSV formula guard), 48ab9a5 (the edit that gives a stretch back to the rate book), b51a094 (dropping the overrun on a stop), 834df93 (the docs that record your answers), bccc2c9 (the rate-book edit refuses a stretch that cannot be edited), 91f4ce2 (flagging the break when a sync conflict cuts a timer inside an overrun), 8a016ef (the docs for those two fixes), the commit that added Rulings 64 to 66 to this record, and the commit that corrected this record after the review of that work and added Ruling 67. The build ran under one rule: small decisions could be made for you, as long as each was written down. If anything here is wrong for you, say so and it gets reworked. Nothing has been pushed.

## Read this first

- **What phase 1 built:** `Core`, the part of TimeRunner with no screens, in pure Swift. It holds the timer and Pomodoro engine, the Mac walk-away rules, pay with rate history, timesheet edits with undo, the sync merge rules, the CSV writer and the report totals.
- **How well it is tested:** 280 tests in 19 suites pass (`swift test --package-path Packages/Core`).
- **Words used here:** a *stretch* is one saved piece of tracked time. A *chime* ends a work interval or a break. *Keep going* is the answer to a break chime that says you are still working. An *overrun* is time left running after a break should have ended; it is never paid. A *walk-away* is the Mac noticing that you have been away from the keyboard for 10 minutes or more and asking what that time was.
- **Six decisions touch your money or your time rules** (each names the section where it lives):
  1. **Half-cent rounding (Ruling 57).** A report of about 50 or more stretches could show a total one cent low. Done: applied at your word on 2026-12-18, by changing one number and adding a test (built in e99cb1f). Its entry stays under *Open questions for you*.
  2. **Pay for breaks (Q2, Q3).** The "breaks are paid" switch has no history (Q2, still open). Hand-edited breaks are not capped yet: you answered on 2026-12-18 that they are paid for at most 60 minutes (Q3), and that is built after the weekly usage reset on 2026-12-22. See *Answers from Drew on 2026-12-18* and *Open questions for you*.
  3. **When a stretch is re-priced (your Q8 and Q9 answers).** Moving a stretch's start re-prices it at its new date, and a rate you set by hand stays. A rate-book change never touches saved stretches. See *Decisions you already made*.
  4. **An overrun is never paid, and `Core` enforces it itself (Ruling 45).** See *Rulings: Overrun, breaks and switching*.
  5. **Undo can be refused (Rulings 44 and 54).** An undo that would put time back into the future, or on top of the running timer, stops with an error, because it would bill the same hours twice. See *Rulings: Edits, undo and overlaps*.
  6. **Two devices editing one stretch (your Q11 answer, "Group them").** Job, project, sub-task, work or break, rate, hand-set flag, paid flag and start time win together as one set. For overlaps after a sync (Q12) you answered that both stretches are flagged "needs review" and nothing is trimmed; phase 3 builds it. See *Decisions you already made* and *Answers from Drew on 2026-12-18*.
- **Later phases:** what phases 2 and 3 must remember is in the phase 2 plan (`docs/superpowers/plans/2026-12-17-phase-2-iphone-and-mac.md`), under "Carried forward from phase 1".
- **Status words:** *built in* plus a short commit ID on this branch; *parked* (decided to leave it, usually for a later phase); *open question* (waiting for you); *changed by Ruling N*.

## Answers from Drew on 2026-12-18

On 2026-12-18 you answered the open questions. Here is each answer, what happened to it, and where it stands. The full text of each question, with your answer added, is under *Open questions for you*.

| Item | Your answer | What happened | Status |
|---|---|---|---|
| Ruling 57 (half-cent rounding) | "Apply before merging" | The first rounding in `Money.rounded` is now to 24 places, and a new test builds reports of 200 and 500 stretches. | built in e99cb1f |
| Q1 (late Keep going) | "default" | Kept as built. | recorded; no change |
| Q4 (walk-away "make it a break") | "default" | Kept as built. | recorded; no change |
| Q6 (unanswered walk-aways) | "default" | Kept as built. | recorded; no change |
| N1 (walk-away near midnight) | "default" | Kept as built. | recorded; no change |
| Q14 (CSV rows and the report total) | "default" | Kept as built; the code comments say the two can differ by a few cents. | recorded; no change |
| Q15 (a rate that changes at midnight) | "default" | Kept as built. | recorded; no change |
| Q2 (the "breaks are paid" switch has no history) | "Tempted to say give switch a history", with two questions first (below) | Not decided. | open; waiting for you |
| Q3 (hand-edited breaks are not capped) | "cap at 60 minutes" | A break made by hand (its times edited by hand, work turned into a break, or a break added by hand) is paid for at most 60 minutes, and anything past that is unpaid overrun time. You then chose to build it after the weekly usage reset. The rule is in spec §5.4 and the phase 2 plan; the planned shape is Ruling 63. | recorded; waiting to be built after 2026-12-22 (7 PM Pacific) |
| Q5 (stop during an overrun) | "drop, too" | A stop during an overrun now drops the overrun, as the 30-minute auto-end does, so the session ends where the break was scheduled to end (Ruling 62). | built in b51a094 |
| Q10 ("use the rate book again") | "make the edit" | The new edit `TimesheetEdit.useRateBook` clears the hand-set flag and prices the stretch from the rate book at its start; undo brings the hand-set rate back (Ruling 61). Like `setRate`, it refuses a stretch that cannot be edited (Ruling 64). | built in 48ab9a5 and bccc2c9 |
| Q12 (overlaps after two devices sync) | "flag-both" | When a sync leaves neighboring stretches overlapping, both are flagged "needs review" and nothing is trimmed. It is written into spec §6, CLAUDE.md and the phase 2 plan. | recorded; waiting for phase 3 to build it |
| Q13 (a guard for CSV formulas) | "write prefix for applicable formulas" | The CSV writer puts an apostrophe in front of job, project, sub-task and Todoist task text that starts with `=`, `+`, `-`, `@`, a tab or a carriage return (Ruling 60). | built in 335239d |

**Your two questions on Q2, and the answers you were given in chat.** On whether same-day rates for different projects would clash with a history: they would not, because the "breaks are paid" switch belongs to the job while rates belong to a job or a project, so a history would be looked up by job and start date, separately from the rate. On the cost: a real history would take about 45 to 55 points of the 5-hour usage allowance (6 to 7% of the weekly one), freezing the paid flag when a stretch is edited would take about a quarter of that (10 to 15 points), and keeping today's behavior would take nothing; you have not chosen yet.

## Open questions for you

Most money-relevant first. Each gives the question in plain words, the default that is built now, and what changes if you answer differently. On 2026-12-18 you answered every question here except Q2 and the Q9 extras; each entry keeps its original text, with your answer added in brackets and in its status line.

| Item | Topic | State |
|---|---|---|
| Ruling 57 | Half-cent rounding on big reports | done: applied at your word (e99cb1f) |
| Q2 and its wrinkle | The "breaks are paid" switch has no history | open; default built (you asked two questions on 2026-12-18) |
| Q3 | Hand-edited breaks are not capped | answered 2026-12-18: cap at 60 minutes; not built yet (after 2026-12-22) |
| Q14 | CSV rows and the report total can differ by cents | answered 2026-12-18: keep the default |
| Q15 | A rate that changes exactly at midnight | answered 2026-12-18: keep the default |
| Q12 | Overlaps after two devices sync | answered 2026-12-18: flag both; to be built in phase 3 |
| Q1, Q4, Q5, Q6 | How time is counted: late Keep going, walk-away break, stop in an overrun, unanswered walk-away | answered 2026-12-18: Q1, Q4 and Q6 keep the defaults; Q5 drops the overrun (built in b51a094) |
| N1 | Walk-away near midnight | answered 2026-12-18: keep the default |
| Q10 | An edit to "use the rate book again" | answered 2026-12-18: make the edit (built in 48ab9a5) |
| Q13 | A guard for CSV formulas | answered 2026-12-18: write the prefix (built in 335239d) |
| Q9 extras | Three rules that went beyond your Q9 answer | told in chat; no reply yet (see *Notes*) |

### Ruling 57: a long report could show a total one cent low (fixed)

**Ruling 57: Half-cent rounding gap on large reports.** *The question:* apply a one-number fix now, or leave it? The app adds amounts up exactly and rounds to the cent only for display. The exact-decimal number type it uses keeps 38 digits, so a long sum of repeating amounts can land a hair under an exact half cent, and the cent then rounds down instead of up. The last round of fixes handled the case a review found (three stretches of about 8 minutes at $25/h that add up to exactly $10.005, shown as $10.00) by rounding to 30 decimal places first. A later check found that on bigger reports the drift is larger than 30 places allow. With $100/h and a total set exactly on a half cent, 30 trials each came out wrong 0 times at 3, 10 and 20 stretches, 4 times at 50 stretches, 22 at 100, and 30 at 200 and 500.

*How often:* only when a report's exact total lands exactly on a half cent (roughly 1 report in several hundred to 1,500 at round-number rates) and the report has about 50 or more stretches. The old code failed in the same cases, so this is not new. No screen shows money yet.

*The fix:* in the rounding function (`Money.rounded`), change the 30 to 24; correct the comment above it, which overclaims for large sums; and add a test that builds a report from 100 or more stretches. It was tried in a scratch copy and every test passed (263 with the new probes). Anything up to 24 places is safe, because a real pay amount that is not exactly on a half cent sits at least about 3 hundred-billionths of a dollar from one, for rates with up to four decimals.

*What you decided:* on 2026-12-18 you said to apply the fix. It was found after the one planned round of fixes, so it was done as a follow-up you asked for, not as a second round, and before merging, as recommended.

*What was built:* in `Money.rounded` the 30 became 24, so the first rounding is to 24 places (or to the scale asked for, if that is more). The comment above the function was rewritten so it is true: it says what the first rounding is for and why 24, where the old one overclaimed for large sums. A new test, `aLongReportOnAHalfCentRoundsUp`, builds one report from 200 and one from 500 paid stretches at $100/h, back to back, with the exact total on a half cent. It failed at 30 places for both sizes, one cent low, and passes at 24. No existing test was changed.

*Status:* built in e99cb1f.

### Q2 and its wrinkle: the "breaks are paid" switch has no history

**Q2: The "breaks are paid" switch has no history.** *The question:* each job has a switch for whether its breaks are paid. A saved stretch keeps its paid flag. But some edits work the flag out again from the switch as it is today: an edit that re-prices the stretch (a new start time, or a move to another job or project), a change between work and break, or typing a rate by hand. So if you turn a job's switch on today and then edit an old break, that break can become paid. *Default built:* use today's switch (Task 9, a7b5c68). *If you answer differently:* the alternative is to give the switch a history like rates, so each stretch uses the setting in effect on its date. That means saving the switch's changes with dates and pricing against them.

**The Q2 wrinkle (Ruling 53, and the whole-branch review's M4).** Typing a rate a stretch already has still counts as setting the rate by hand. So the paid flag of an old break is worked out again from today's switch and can flip, and its amount changes with it. The one exception is a stretch already set by hand at that exact rate: that changes nothing. This follows Q2 as written, but it is surprising, because you typed the number the stretch already had. If you answer "the switch has a history" or "the same rate should change nothing", the test named `settingTheSameRateChangesNothing` is changed first.

*Status:* open question Q2; default built. On 2026-12-18 you asked two questions instead of answering; see *Answers from Drew on 2026-12-18*.

### Q3: hand-edited breaks are not capped

**Q3: Hand edits skip the break cap.** *The question:* breaks the timer records are paid only up to their scheduled length (spec §5.4), and the rest is unpaid overrun. A break whose times you edit by hand, or work you turn into a break, is not capped: the whole stretch is paid if the job pays for breaks. *Default built:* no cap on hand edits (Task 9, a7b5c68) (answered by Drew 2026-12-18: cap at 60 minutes, so a break made by hand is paid for at most 60 minutes and the rest is unpaid overrun time; the 60 minutes is the length the timesheet edits use in place of a scheduled one). *If you answer differently:* the plan names no alternative. A cap needs a length to cap at, and a hand-made break has no scheduled length, so the timesheet edits would have to invent one.

*Status:* answered by Drew 2026-12-18: cap at 60 minutes. Not built yet: it is built after the weekly usage reset on 2026-12-22 (7 PM Pacific), as the first job of the next batch. The rule is recorded in spec §5.4 and the phase 2 plan; the planned shape is Ruling 63. Until then the default above (no cap) stays in place.

### Q14: CSV rows and the report total can differ by cents

**Q14: Rounding in the export.** *The question:* the report total is rounded once, but each CSV row is rounded on its own, so adding up the CSV's amount column can differ from the report's total by a few cents. Example: three 1-minute stretches at $25/h come to 1.26 in the CSV (0.42 three times) and 1.25 in the report. The CSV's rate column also shows two decimals, so a $12.345 rate prints as 12.35 while its amounts used 12.345. *Default built:* leave it as it is (the spec says round only for display and CSV, one row per stretch); the code comments now say so (22b2b3f). *If you answer differently:* the report would add up the rounded rows, so its total would match the CSV but could differ from the exact amount by a few cents, and the rate column could print the stored rate in full.

*Status:* answered by Drew 2026-12-18: keep the default; built as described. (Recorded by Ruling 53; the whole-branch review's M1 is the rate-column part.)

### Q15: a rate that changes exactly at midnight

**Q15: Pricing across midnight.** *The question:* a timer session that runs across local midnight is saved in two pieces, and each piece is priced at the rate in effect at its own start. A hand edit that crosses midnight is also split, but both pieces copy the first piece's price. The two differ only when a rate changes exactly at a local midnight (a raise on 1 January): the timer pays the after-midnight piece at the new rate, while the hand edit pays both pieces at the old one. Which is right? *Default built:* both behave as just described. *If you answer differently:* one of the two paths changes so that they agree.

*Status:* answered by Drew 2026-12-18: keep the default; built as described. (Recorded by Ruling 53; the whole-branch review's M5.)

### Q12: overlaps after two devices sync

**Q12: Two devices edit neighboring stretches at once.** *The question:* each edit is valid on its own device, but the synced result can overlap, and overlapping stretches bill twice. The spec is silent. A hand edit trims the neighbor and tells you (spec §5.6). Should sync do the same, or only flag both stretches "needs review"? Two more ways to the same problem (added by Ruling 53 and the whole-branch review's M9): a sync merge can leave a stretch that crosses local midnight (the start from one device, the end from the other), which a report then counts wholly on its start day; and a stretch you add by hand on one device can overlap a timer running on another, because the edit lock only knows the local timer. *Default built:* nothing. A merged stretch is not checked against its neighbors until phase 3 decides. *If you answer:* phase 3 builds the trim-and-tell, or the flag-both, after every merge. (Answered by Drew 2026-12-18: flag both stretches "needs review" and trim nothing.)

*Status:* answered by Drew 2026-12-18: flag both. Recorded in spec §6, CLAUDE.md and the phase 2 plan. Not built: it is a phase 3 item, and `Core` has no function for it yet.

### Q1, Q4, Q5, Q6: how time is counted

These four come from the plan, with Q2 and Q3 above. The plan uses the default until you answer. If you answer differently, the named test changes first.

**Q1: Late Keep going.** *The question:* Keep going comes after the chime but before the break's scheduled end. *Default built:* the break is cancelled, and the time since the chime counts as work. After the break's scheduled end, Keep going acts like Back (the button that ends a break and returns to work). *If you answer differently:* the plan names no alternative; the "late keep going" test cases change first, and then the engine rule behind them.

*Status:* answered by Drew 2026-12-18: keep the default; built (Task 5, a5a7ccd).

**Q4: Walk-away "make it a break".** *The question:* when you come back from a Mac walk-away and say "make it a break", how is the idle time split? *Default built:* it becomes a break up to the short-break length (paid if the job pays for breaks), and the rest becomes unpaid overrun. *If you answer differently:* that split rule and its tests change.

*Status:* answered by Drew 2026-12-18: keep the default; built (Task 8, 0d8dd33).

**Q5: Stop during an overrun.** *The question:* what happens to overrun time when you stop by hand? *Default built:* a manual stop keeps the overrun (unpaid) up to the stop. The 30-minute auto-end drops it, as the spec says (answered by Drew 2026-12-18: drop it on a manual stop too, like the auto-end). *If you answer differently:* the plan names no alternative; the obvious one is to drop the overrun on a manual stop too, so that time would vanish from the timesheet instead of showing as unpaid break time.

*Status:* answered by Drew 2026-12-18: drop the overrun on a manual stop too; built in b51a094 (the default above was built in Task 5, a5a7ccd, and replaced).

**Q6: Unanswered walk-aways.** *The question:* the spec says the app never decides on its own, so what if the session ends, or a second walk-away starts, before you answer? *Default built:* the idle time is kept as work and flagged "needs review", so it waits in the timesheet for your decision instead of vanishing. *If you answer differently:* the plan's alternative is to carry the question into the next session.

*Status:* answered by Drew 2026-12-18: keep the default; built (Task 8, 0d8dd33).

### N1: walk-away near midnight

**Note N1: Walk-away near midnight.** *The question:* if the Mac's idle time starts before local midnight and is noticed after it, the rule that a new action cannot take effect before time that is already settled (the engine's clamp, which phase 2 applies) moves the idle marker up to midnight, because the earlier day's piece has already settled. Up to about 10 minutes of pre-midnight idle time then counts as work without asking. *Default in place:* phase 1 left it this way. You kept it on 2026-12-18, and the phase 2 plan now says "Decided by Drew, 2026-12-18". *If you want it to ask instead:* phase 2 would need to handle idle time that crosses midnight differently from the usual rule.

*Status:* answered by Drew 2026-12-18: keep the default; in place.

### Q10: an edit to "use the rate book again"

**Q10: Clearing a hand-set rate.** *The question:* once a stretch's rate is set by hand, only undo, or moving the stretch to another job or project (and back), returns it to the rate book. Should there be an edit that says "use the rate book again"? Phase 2's timesheet screen would need it. *Default built:* no such edit. *If yes:* one new edit in `Core` with its test, before phase 2's screen. (Answered by Drew 2026-12-18: yes, make the edit.)

*Status:* answered by Drew 2026-12-18: make the edit; built in 48ab9a5 as `TimesheetEdit.useRateBook` (Ruling 61). Like `setRate`, it refuses a stretch that cannot be edited, with the same error (bccc2c9, Ruling 64).

### Q13: a guard for CSV formulas

**Q13: Names that start like a formula.** *The question:* Excel and Numbers read a cell that starts with `=`, `+`, `-` or `@` as a formula. A job, project or sub-task name that starts that way would be read as one when the CSV is opened. The usual guard puts a single quote in front, which changes the exported text. *Default built:* none; names go out exactly as typed (the spec says raw names). *If you answer differently:* the writer would add a prefix only for those four leading characters. (Answered by Drew 2026-12-18: write the prefix; built for those four characters and also a leading tab or carriage return.)

*Status:* answered by Drew 2026-12-18: write the prefix; built in 335239d (Ruling 60).

## Decisions you already made

Four questions were answered by you. Each is built.

**Q7: Keep going on a break that was paused and resumed.** *The question:* a break starts at the chime, you pause it, resume it, then press Keep going. What counts as work? *Built:* the part of the break before the pause stays a break (finished time is final); the part after you resumed becomes work, and that Pomodoro is un-counted. That is the plan's Keep going rule read literally. The alternative was to treat it like Back (work counts from the tap). It affects at most the remaining break minutes in a rare sequence. *You said:* "this seems correct". *Status:* built in 8a774a9; no change.

**Q8: Does a times edit re-price a stretch?** *The question:* the spec (§5.4) says stretches added or moved later get the rate that applied on their date, but the plan's rule kept the stored rate on a times edit. So dragging a stretch to another day across a rate change would have kept its old rate. The alternative, re-pricing whenever the start moves, means even a small trim of an old stretch's start picks up a backdated rate. *You said:* "let's stick with the spec, since the rate should be manually editable, anyway." *Built (Ruling 17):* a start-time edit re-prices at the new start; an end-only edit keeps the stored rate; a new "set the rate by hand" edit exists. Two lines in spec §5.4 and §5.6 carry your answer. *Status:* built in 4642a7b.

**Q9: What happens to a hand-set rate when the start moves?** *The question:* with Q8 as built, a rate you set by hand would be replaced by the rate book's rate when the start is edited, and a start moved to a date with no rate would turn the stretch unpaid. The alternative was a stored "rate set by hand" flag that start edits respect. *You said:* "yes, since the rate set by hand would be matching the task/set of tasks within a stretch". *Built (Ruling 18):* the flag exists, and start edits keep a hand-set rate and its paid flag. Three parts went beyond your literal answer: see *Notes* ("Q9 parts beyond your answer"). *Status:* built in 3218aff.

**Q11: Should the pay fields merge together?** *The question:* the spec's sync rule said "the last edit wins, field by field." That let the pay fields come from different devices. Example: you hand-set a rate of 55 on a work stretch on one device while another device turns the same stretch into a break on a job whose breaks are unpaid; the merge was a paid break at 55 an hour. A review found a second impossible result (a start and an end from different devices giving a negative length), and a third by analysis (a sub-task that belongs to another job). (This was first raised as note N2.) The options were: settle the pay fields as one group (recommended); keep per-field merging but flag the stretch when a merge mixes pay fields from both devices; or keep it as built. The recommendation was then widened to the full set below. *You said:* "Group them". *Built (Rulings 28, 32 and 39):* job, project, sub-task, work or break, paid flag, rate, hand-set flag and start time win together; the end time stays on its own; if the merged end is not after the start, the later device's set and its end win together and the stretch is flagged "needs review", and the losing values stay in the edit history. Spec §6 and CLAUDE.md carry your rule. *Status:* built in 991be3b and 2509bb8. Its known limit is note N4 below.

## Rulings

Numbered 0 to 67 in the order they were made, grouped here by theme: money and time rules first, plan and process last. Rulings 59 to 67 were made after this record was first written and sit together after the plan and process group. Where a later ruling changed an earlier one, both entries say so. Words used below: a stretch is one saved piece of tracked time; the timer's history is cut into pieces, and a piece is *settled* (final) once nothing later can change it; a *stamp* records when a field was last changed and on which device.

### Calls the plan itself made (D1 to D11)

These were in the plan, under "Decisions this plan makes", before the build began. The ones your answers or later rulings changed are marked.

- **D1:** time is counted in whole milliseconds; amount = rate x milliseconds / 3,600,000, multiplied before dividing; round only for display and CSV, half away from zero, to the cent. (The rounding was refined by Ruling 46 and again by Ruling 57.)
- **D2:** the timer's pieces are cut at local midnight in the zone of the action that opened them, and each piece gets an ID worked out from its session and start time, so every device computes the same IDs and saving twice never duplicates.
- **D3:** a timer piece is *settled* (final) once it is closed and no later action may change it; phase 2 makes each new action take effect no earlier than the last settled time. Hand edits must end by the start of the earliest unsettled piece (`lockedFrom`), so a hand-made stretch never overlaps time the timer has not saved, such as an unanswered walk-away. The one deliberate exception is the stop that settles two overlapping timers (a sync conflict's superseded stop).
- **D4:** a start records the Pomodoro settings and the job's Pomodoro flag, and a job switch records the new job's flag, so changing settings later never rewrites a session.
- **D5:** a job's first rate applies "from the beginning", so a backdated manual stretch still gets a rate; a project rate period with no rate means "no override from here on".
- **D6:** a stretch keeps its own rate, paid flag and hand-set flag; changing a rate in the rate book never rewrites a saved stretch. (Rewritten as built after your Q8 and Q9 answers; see Rulings 14, 17 and 18.)
- **D7:** Keep going at or after the chime splits the work at the chime.
- **D8:** a Mac walk-away range waits for your answer; if the session ends unanswered it stays work and is flagged "needs review" (this is Q6's default).
- **D9:** timesheet edits and reports are built and tested in `Core` now, although the spec lists them under phase 2, because their logic is money-critical.
- **D10:** sync merge: per field, the last writer wins; a delete beats an edit; a later restore beats the delete. (Changed in part by your Q11 answer; see Rulings 28 and 39.)
- **D11:** a manual "take a break" abandons the work interval in progress (it does not count toward the long break, and the next interval starts fresh), and a switch made during a break or a pause applies when work resumes. Starting a session while one runs counts as a switch (phase 2 enforces it).

### Rulings: Pay and rounding

**Ruling 17: Editing a start time re-prices the stretch, and you can set a rate by hand.** (Implements your Q8.) Changing a stretch's start re-prices it like a new stretch at the new start: the rate in effect for its job or project on that date, with the paid flag worked out again (work is paid if there is a rate, a break only if the job also pays for breaks, an overrun never). Changing only the end keeps the stored rate and paid flag. Midnight pieces made by the same edit inherit the new price, and a split keeps the stored rate. A new edit, "set the rate by hand", stores the rate you type (empty means no rate), works the paid flag out again and marks the stretch edited. *Why:* your answer to Q8. *If wrong:* one pricing branch and its test. *Status:* built in 4642a7b; changed by Ruling 18 (a hand-set rate now survives start edits).

**Ruling 18: A hand-set rate is remembered and survives start-time edits.** (Implements your Q9.) A stretch now stores whether its rate was set by hand. A hand-set rate, and its paid flag, stay when the start changes. Around that: moving a stretch to another job or project re-prices it at the new job's rate as of its date and clears the flag (spec §5.6); moving it to another sub-task only keeps everything; split halves and midnight pieces keep the flag; merging two stretches keeps it if either had it; a new stretch starts without it; switching between work and break leaves it alone; typing a rate a stretch already has marks it hand-set. Spec §5.4 got one more sentence. *Why:* your answer to Q9, plus spec §5.6 for moves. *If wrong:* one branch and its test. *Status:* built in 3218aff. The parts beyond your literal answer are in *Notes*; Q10 asks whether an edit should clear the flag (answered by Drew 2026-12-18: yes; built in 48ab9a5).

**Ruling 14: Moving a stretch re-prices it only if its job or project changes.** A move that changes only the sub-task keeps the stored rate and paid flag. *Why:* the plan's own pay rule (D6) says so, and re-pricing an old stretch could quietly pick up a backdated rate. *If wrong:* none. *Status:* built in d2966e4; refined by Rulings 17 and 18.

**Ruling 51: The hand-set flag has no default value.** When the code builds a stretch it must now say whether the rate was set by hand; four places were changed to do so. *Why:* with a default, phase 2's database code could forget the flag, still compile, and silently reset hand-set rates. *If wrong:* none; had it needed more than about 12 edits, the default would have stayed, with a phase 2 warning. *Status:* built in ae83935.

**Ruling 46: Money is rounded in two steps.** The exact amount is first rounded to 30 decimal places (narrowed to 24 places by Ruling 57), then to the cent, half away from zero. *Why:* the number type keeps 38 digits, so a sum of repeating amounts can end a hair under an exact half cent (an exact $10.005 came out as 10.00499... and showed $10.00), and the 30-place step stops that last digit from deciding the cent. The code comments were corrected too: each CSV row is rounded on its own and can differ from the report total by a few cents (Q14). *If wrong:* as first stated, nothing; a later check found that big reports can still drift past 30 places, which is Ruling 57. *Status:* built in 22b2b3f; the gap that remained was closed by Ruling 57.

**Ruling 57: Half-cent rounding gap on large reports.** Done at your word on 2026-12-18: the first rounding is now to 24 places, not 30. See the entry under *Open questions for you*. *Status:* built in e99cb1f.

**Ruling 52: Two headline pay and time rules got tests.** The whole-branch review found two rules with no test: (a) adding a backdated rate period leaves a saved stretch's amount alone, and a later start edit then re-prices it; (b) a timer session across local midnight on a 23- or 25-hour daylight-saving day splits at the real midnight. Also added: a test that an overrun stays unpaid from the timer all the way to the saved stretch, and that typing a rate on an overrun leaves it unpaid. The ruling said that if either new test failed, stop and report instead of fixing. Both passed at once. *Why:* these are the headline rules of the spec ("rates never rewrite the past", clean daily totals), and nothing pinned them. *If wrong:* none. *Status:* built in 9fbae41 (the overrun tests in c011d1f).

### Rulings: Overrun, breaks and switching

**Ruling 45: An overrun is never paid, and `Core` enforces it itself.** A stretch's amount is 0 when its kind is overrun, whatever its paid flag says, and building a saved stretch from a finished timer piece forces "not paid" for an overrun. Before this, only the callers kept the rule, so a wrong price passed in would have paid an overrun, and a report test even pinned that (a paid overrun earned its amount); that test now expects 0. If you turn an overrun into work or a break by hand, the result can be paid, because you chose to change its kind. *Why:* spec §5.3 says an overrun is unpaid even for jobs that pay for breaks. *If wrong:* none for correct callers. *Status:* built in c011d1f. This changes how Ruling 37's earnings rule plays out: earnings add each stretch's own amount, which is now always 0 for an overrun.

**Ruling 11: A job switch made during a break waits, and the timer reports it only while it can still apply.** If you switch jobs during a break or a pause, the switch waits until work resumes. The timer's state shows that waiting switch until work starts on it, until you switch back to the current job, or until the session ends (a stop, or the 30-minute auto-end). *Why:* the plan's wording is "a switch made during a break or a pause", and an ended session has nothing left to apply. *If wrong:* none; no stretch depends on it. *Status:* built in 5079137.

Ruling 37 (how reports count overrun time) is under *CSV and reports*.

### Rulings: Midnight, time zones and daylight saving

**Ruling 12: Splitting at midnight does not restart the timer's phase.** The engine cuts stretches at local midnight as a last step. The "working for 2 h" label and the phase's end time keep describing the whole stretch, while the "settled through" and "locked from" times come from the pieces. *Why:* a phase does not restart at midnight, and a live label must not reset. *If wrong:* one UI label. *Status:* built in b500b85.

**Ruling 13: A walk-away range uses the zone of the walk-away action.** The idle range the Mac reports takes the time zone of that report, not the zone of the stretch it interrupted. *Why:* the plan's rule is explicit that a stretch uses the zone of the action that opened it, and this governs every other such stretch. *If wrong:* an idle range spanning a zone change lands on the other local date. *Status:* built in 4c2bb37.

The daylight-saving midnight test is in Ruling 52. Q15 and N1 (questions about midnight, both answered on 2026-12-18) are under *Open questions for you*.

### Rulings: Edits, undo and overlaps

**Ruling 4: The edit lock is worked out, not stored.** The point from which hand edits are blocked (the start of the earliest piece the timer has not settled yet, `lockedFrom`) is computed from the pieces each time. Hand edits must end before it, so a hand-made stretch can never overlap time the timer has not saved. *Why:* the plan lists it among the timer's outputs, and a later task checks it against the settling rules. *If wrong:* none. *Status:* built in a5a7ccd; checked in b500b85.

**Ruling 6: A midnight-edit test also checks the stretch it swallows.** In the test where a stretch's end is moved past midnight, the move also covers the next stretch, which the no-overlap rule deletes. The plan's text did not mention that, so the test now asserts it is deleted, with a "removed" notice. *If wrong:* none. *Status:* built in a7b5c68.

**Ruling 15: Undo puts each changed stretch back as it was, then clears neighbors around it.** Stretches the edit created are deleted; anything now overlapping a restored stretch is trimmed, split or removed with the usual notices, so undo itself never creates an overlap. *Why:* never bill twice. *If wrong:* an undo after later edits trims those later edits (shown as notices; undoing the undo brings them back). *Status:* built in d2966e4; changed by Rulings 44 and 54 (undo can now refuse).

**Ruling 16: An edit that changes nothing returns no changes.** Moving a stretch to the job, project and sub-task it already has, or setting its kind to the kind it already has, does nothing and records nothing. *Why:* a same-kind change would work the paid flag out again from the job's current breaks switch and could flip a past break's pay. *If wrong:* none. *Status:* built in d2966e4. (The case this ruling did not cover is typing the same rate: the Q2 wrinkle.)

**Ruling 44: Undo is refused when it would double-bill.** Undo now checks each stretch it puts back with the same rules as an edit: the end may not be in the future, and the stretch may not reach into time the running timer has not saved. If a check fails, undo stops with an error and changes nothing. The review's case: shrink a 09:00 to 17:00 stretch to 09:00 to 10:00, start the timer at 10:30, then undo at 11:00. The stretch came back as 09:00 to 17:00, six hours in the future and over the running timer, and the same hours would have been billed twice. *Why:* CLAUDE.md's rule that stretches never overlap. *If wrong:* an undo that used to succeed now fails in that edge case; phase 2 shows "can't undo". No rule about how time or pay is counted changes. *Status:* built in b97710e; refined by Ruling 54.

**Ruling 54: Undo checks every live stretch it changes, including one it brings back from deleted.** The checks run in the same order as for an edit, so a future end is reported before a clash with the running timer; the order only decides which of the two errors shows. *Why:* a stretch revived over the running timer is the same double billing as an edit into it. *If wrong:* an undo of a delete is refused when its old range is now taken, where you might prefer to restore it and flag it for review. *Status:* built in b97710e.

### Rulings: Timer and walk-away behavior

**Ruling 3: One plan test was rewritten so that it can fail.** The test "an action dated after now is ignored" could not fail as the plan wrote it: the test harness hid the future-dated action from the engine, so it passed whatever the engine did. Now the stop is recorded at minute 5 but takes effect at minute 12, with "now" at minute 10, so the engine's own check that ignores future-dated actions is what makes it pass. *Why:* a test that cannot fail proves nothing. *If wrong:* none; the new test is strictly stronger. *Status:* built in a5a7ccd.

The walk-away zone is Ruling 13; absurd action dates are Ruling 47; late Keep going and the other time-counting defaults are Q1 to Q6, under *Open questions for you* (answered 2026-12-18: Q1, Q4 and Q6 keep their defaults, Q3 and Q5 change them, Q2 is still open).

### Rulings: Sync and conflicts

#### Two timers running at once

**Ruling 21: Which timer loses when two overlap.** The later start wins (spec §6). If both start at the same instant, the session whose ID text is smaller loses. They overlap if the loser has no end, or ends after the winner's start (ending exactly at the winner's start is not an overlap). The same session on both sides is not a conflict. *Why:* the plan left ties and edge cases open. *If wrong:* one comparison and its test. *Status:* built in a5cc2b7.

**Ruling 8: What the two resolution actions record.** Settling two timers produces two system actions: a stop in the loser, effective at the cut (the winner's start), and a "needs review" flag in the winner, effective at its start. Both are stamped as recorded now, on the resolving device, in the time zone passed in. *Why:* the plan did not say, and recording the flag "now" also sorted it after the winner's own start at the same instant. *If wrong:* none. *Status:* built in a5cc2b7; refined by Ruling 49.

**Ruling 7: A superseded stop flags the stretch it cuts, even if that stretch vanishes.** The loser's stop at the cut flags the piece it closes "needs review". If the cut leaves a zero-length piece that is dropped, the flag goes to the latest remaining piece that ends exactly at the cut. *Why:* it matches how saved stretches are updated and what the plan's test expects. *If wrong:* one flag rule to revisit. *Status:* built in a5cc2b7.

**Ruling 22: How the loser's saved stretches are updated.** Stretches are matched by session; deleted ones are ignored. A stretch that starts at or after the cut is deleted and flagged; one that spans the cut ends at the cut and is flagged; one that ends exactly at the cut is flagged; the winner's earliest stretch is flagged too. These are system changes, so they are not marked "edited". Only stretches that really change are returned, ordered by start time and then ID. *Why:* spec §6 says both timers' stretches are flagged, and the plan left the details open. *If wrong:* the filtering code. *Status:* built in a5cc2b7.

**Ruling 9: What "a 09:20 to 09:45 variant" means.** The plan's test text was ambiguous. It is now a second stretch list for the losing device (work from 09:00 to 09:20 and from 09:20 to 09:45) against a winner that starts at 09:30. That pins the rule that the stretch spanning the cut ends at 09:30 and is flagged. *If wrong:* none. *Status:* built in a5cc2b7.

**Ruling 19: A review flag never changes the timer's zone or "last action" time.** The flag is only a note on a stretch. If it set the zone, the resolving device's zone would leak into the next stretch the timer opens by itself, against the rule that such a stretch uses the zone of the last real action. *If wrong:* one zone line and its test. *Status:* built in a5cc2b7.

**Ruling 27: The engine flags more pieces than the saved-stretch update does.** If a stretch crosses local midnight and is cut after midnight, the engine's replay flags every piece of it before the cut (the stop flags the whole segment, and the midnight split copies the flag), while the update of saved stretches flags only the stretch at the cut and leaves settled ones as saved. It needs a stretch crossing midnight and a cut after midnight, it only adds a review flag to an extra piece, and no money changes. *If wrong:* one flag rule. *Status:* parked. It was left as it is, and the final review judged no action needed: the flagged stretch is the one at the cut, as spec §6 says. It is also listed under *Deferred minors*.

**Ruling 49: A hand merge keeps review flags, and a flag sorts after other actions at the same instant.** Merging two stretches by hand used to drop the second one's "needs review" flag; now the result is flagged if either was. Separately, when two devices' clocks disagree, the winner's flag action could sort before the winner's start and be ignored, so the flag vanished; a flag action now sorts after every other kind of action that takes effect at the same instant. The merge's time-zone check (the first stretch's zone only) stays parked as rare. *Why:* spec §6 says both timers get flagged, and a flag should never vanish silently. *If wrong:* none; no money is involved. *Status:* built in 5b52ee2; side effect in Ruling 58.

**Ruling 58: A review flag at the exact instant its session stops is now always ignored.** (A side effect of Ruling 49.) Flags sort after everything else at the same instant, and an ended session drops them. Before, such a flag applied if it had been recorded earlier than the stop. Resolution flags and superseded stops live in different sessions, so the case is a coincidence, and it was accepted. *If wrong:* one review flag is dropped in that exact tie. *Status:* built in 5b52ee2.

#### The same stretch edited on two devices

**Ruling 20: How two copies of a stretch merge when stamps are missing or tie.** The newer stamp wins, field by field. If both sides have no stamp for a field, that counts as a tie and the merged stamp stays missing. "No value" sorts below any value. The merged copy starts from the side with the newest stamp anywhere on it; if that ties, from the side whose field texts compare greater, so merging A with B always gives the same answer as merging B with A. The two bookkeeping times on a record are not fields; phase 3's database re-stamps them after a merge. *Why:* the plan left these cases open, and the merge must give one answer however it is called. *If wrong:* the code that picks the starting copy. *Status:* built in a5cc2b7; extended by Rulings 28, 32 and 39.

**Ruling 23: The "lost values" list shows only real conflicts.** (Provisional when made.) When two copies merge, the values that lose are listed so the edit history can offer them back. A losing value is listed only if it carries a stamp the winning copy does not hold on any field, meaning it was a concurrent edit and not an old value the winner replaced. The plan's literal rule ("the values differ, so list it") contradicted its own tests, which say nothing should be listed in that case. *Why:* the spec means conflicts between concurrent edits. *If wrong:* one filter in the merge. *Status:* built in a5cc2b7; confirmed by Ruling 24.

**Ruling 24: Keep that list's rule, fix what it overclaimed, and write down the stamping contract.** Testing showed the rule is sound (it missed none of 1,537 real conflicts) but imprecise (36% of its entries were not real conflicts), and its comments and one test name claimed more than it does. The comment and the test name were corrected; a test now pins the single-field limit; stamp times are rounded to whole milliseconds when created or read (the plan's D1); and the merge's documentation now says the phase 3 database must stamp exactly the fields that changed. Phase 3 treats the list as candidates for the history and removes duplicates by field, stamp and value. *If wrong:* none. *Status:* built in f10fea9.

**Ruling 25: Per-field merging can build a stretch no single edit made, and that was your call.** The review showed it: a hand-set rate of 55 on one device and a switch to an unpaid-break job's break on another gave a paid break at 55 an hour, and a start and an end from different devices could give a negative length. Changing the merge changes a spec rule about how pay is counted, so it was asked as Q11; meanwhile only a "known limit" comment was added. The proposal you accepted: settle job, project, sub-task, kind, paid, rate, hand-set flag and start as one unit, keep the end separate, and when the merged end is not after the start keep the later device's start and end as a pair and flag it. *If wrong:* a follow-up like the ones Q8 and Q9 needed. *Status:* built in f10fea9 (the comment only); changed by Ruling 28.

**Ruling 26: No per-record version tracking for now.** A review suggested keeping a causal history of edits per record, so the merge knows which edit saw which. It was not adopted: the "lost" list is only candidates for the edit history and never a source of silent loss, and version tracking would change the merge's data shape and the phase 3 database's stamp table. Revisit in phase 3 only if the noise from the lost list matters. *If wrong:* the merge's data shape changes later. *Status:* parked.

**Ruling 28: Linked pay fields merge as one set.** (Implements your Q11, "Group them".) Job, project, sub-task, work or break, paid flag, rate, hand-set flag and start time win together: the side whose newest edit among them is later takes all of them, with its stamps. The end time and the other fields (zone, source, session, edited mark, review flag, deleted) still merge one by one, and a delete still beats an edit. If the merged end is then not after the start, the stretch takes the set and the end from the side with the newest edit among all of them, the other side's values go to the lost list, and the stretch is flagged "needs review". Spec §6's sync line and CLAUDE.md's conflict bullet carry your rule. *Why:* your answer to Q11; it makes a paid break at 55 an hour, a negative-length stretch and a sub-task under another job impossible to build by syncing. *If wrong:* the merge's plug-in design would need rework, with its tests. *Status:* built in 991be3b (CLAUDE.md in dd0ed61); amended by Ruling 39; its known limit is note N4.

**Ruling 32: Three choices the Q11 build made where Ruling 28 was silent were accepted.** (a) A third tie-break (compare each field's stamp in field order) when texts and newest stamps tie; without it, merging A with B can differ from merging B with A. (b) A review flag that both sides lose is listed once in the lost list, oldest first, so the list is the same either way round. (c) Merging an already-crossed copy with itself raises the flag. *Why:* each is needed for the merge to give one answer however it is called; without (a), the merge fails its own consistency checks. *If wrong:* small, tested and documented. *Status:* built in 991be3b.

**Ruling 39: A repaired stretch outranks the writes it replaced.** After a crossing is repaired, every field the repair took (the linked set and the end) is stamped with the newest stamp found among those fields on either side. The values still come from the winning side as before, and the flag rule is unchanged. *Why:* otherwise a stale copy that still holds a replaced write could later undo your review or bring the replaced edit back, which is a silent change after you reviewed (53 of 90,000 simulated histories, 0.06%); documenting it and asking was rejected for that reason. *If wrong:* one statement in the merge, plus tests. Costs accepted: repaired stamps no longer say "from that side"; for copies that already cross (which real edits cannot produce) a merge can change what an earlier merge left; and a third device's set edit stamped between the old and the new stamp now loses to the repaired set and shows up in the lost list. *Status:* built in 2509bb8. It changes Ruling 28's stamping; spec §6 needed no change.

### Rulings: CSV and reports

**Ruling 29: The CSV never includes a deleted stretch.** The writer skips every deleted stretch even if the caller forgot to filter; if all rows are deleted or the input is empty, the file is just the header line. *Why:* a deleted stretch is not time anyone worked and must not reach an invoice. *If wrong:* a caller cannot export deleted stretches through the writer (none is planned; phase 3's "Export everything" is separate). *Status:* built in c48e0e8.

**Ruling 30: CSV rows come out in a fixed order.** Rows sort by start time, ties by the stretch's ID text, so the output never depends on the order the caller passed them in. *Why:* the plan said only "sorted by start". *If wrong:* none. *Status:* built in c48e0e8.

**Ruling 31: The CSV writer only formats.** Minutes, amount and date come from the stretch itself, and every number goes through the one money formatter; the writer never works out pay again and never uses floating-point numbers for money. *Why:* one source of truth for money. *If wrong:* none; it only avoids a second copy of the pay math. *Status:* built in c48e0e8.

**Ruling 33: Report rows sort by name.** Siblings in a report sort by name, ignoring case and reading numbers as numbers ("Job 2" before "Job 10"), the same on every device whatever its language setting. Rows with no name go last, and ties break by ID text. *Why:* the order must not depend on the device. *If wrong:* only the order rows are listed in. *Status:* built in b761929.

**Ruling 34: A custom report range can be built, and an inverted range is empty.** A range of local dates can be made from any first and last date. If the last date is before the first, the range is empty and its report shows zero; the ends are never swapped. *Why:* the spec's report covers "a day, week, month or custom range". *If wrong:* a mistyped range shows an empty report instead of a swapped one. *Status:* built in b761929.

**Ruling 35: Any first-weekday setting maps to a real weekday.** Whatever whole number is given, it maps into 1 to 7 (1 is Sunday), so 0 means Saturday and 8 means Sunday, and nothing crashes. *If wrong:* a nonsense setting picks a different weekday instead of an error. *Status:* built in b761929 (the formula was adjusted so even the smallest whole number cannot overflow; it matched the plain formula on the 200,008 values checked).

**Ruling 36: Report totals are exact at every level.** A node's totals equal the sum of its children, and the report's total equals the sum of its jobs; no stretch is counted twice or dropped. Addition in the exact-decimal number type (`Decimal`) is not associative (adding in a different order can change the last digits), so stretches are added in a fixed order (by start, then ID text) and parents add their children in sorted order. *Why:* so the numbers on screen add up and never depend on the input order. *If wrong:* none. *Status:* built in b761929; the ID-text tie-break got its own test in a2b975c.

**Ruling 37: How a report counts each kind of time.** Work counts as work time, paid or not. A paid break counts as paid-break time. An unpaid break, and every overrun, counts as unpaid-break time. Earnings add each stretch's own amount for every kind (it is 0 for anything unpaid), so a report and the CSV can never disagree about a stretch. The report classifies and adds up; it never works out pay itself. *If wrong:* it only decides which total a stretch's minutes appear under; the money comes from each stretch's own amount. *Status:* built in b761929. Ruling 45 later made a stretch's amount 0 for an overrun, so this rule can no longer pay one.

**Ruling 38: A missing name is blank, never a made-up word.** If a job, project or sub-task ID has no name, the report gives it no name (the screen decides what to call it); it never crashes and never invents text. A stretch with no project and a stretch whose project is missing from the name list are different rows. *If wrong:* none. *Status:* built in b761929.

**Ruling 55: The Pomodoro count in a report stays a plain addition.** A saturating addition (one that stops at the largest number instead of crashing) is not a one-line change, so by the fix wave's brief it was skipped. *If wrong:* one corrupt synced record with a Pomodoro count near the largest number would crash the report screen; phase 3 should check records when they arrive. *Status:* parked.

### Rulings: Stored data formats and bad data

**Ruling 10: The stable-ID index is a 64-bit number, for 32-bit watches.** Each timer piece gets an ID worked out from its session and start time, so every device agrees (`StableID`). The plan used a plain `Int` for the start time in milliseconds. On some Apple Watches (Series 6 to 8, SE 2, Ultra 1) `Int` is 32-bit and cannot hold a 2026 time in milliseconds, so the watch app would crash. The index is now a 64-bit number with a bound just under 2^48, and a test pins the exact IDs it produces, because they are stored and must match across devices. *Why:* checked by compiling for the watch: the compiler rejects the value as an `Int`. *If wrong:* none; the derived bytes are identical for the same values. *Status:* built in bd5a80a; the bound was relaxed by Ruling 47; CLAUDE.md has a gotcha line for it.

**Ruling 47: Bad dates and settings can no longer crash every device.** The date-to-milliseconds conversion clamps out-of-range dates (a not-a-number date becomes 0), and subtracting two times clamps too. The engine ignores any action dated outside 1970 to the end of 9999. The stable-ID function accepts any index (one outside its range wraps and could repeat another ID, which the engine's date filter never lets happen). A "long break every N" setting below 1 acts as 1, so every Pomodoro break is a long one. *Why:* the action log is replayed on every device at every refresh, so one bad synced record would crash everywhere, with no screen to delete it. *If wrong:* an action with an absurd date is silently ignored instead of crashing. *Status:* built in 839d9c4; the report's Pomodoro count is left as Ruling 55.

**Ruling 48: The stored text of every saved type is pinned by a test.** The exact saved form (key names, case names, raw strings) of every type phases 2 and 3 will store is pinned by 14 tests, along with the list of stretch field names. A rate period's owner (a job or a project) gets a hand-written form, a `kind` plus an `id`, instead of the automatic `{"job":{"_0": ...}}` shape. Nothing is stored yet, so changing that now was free. Dates still use Swift's default form (seconds since 2001); the phase 2 plan says to pick a date format on purpose. *Why:* phase 2 stores this JSON and phase 3 keys its edit stamps by field name, so a quiet rename would break stored data. *If wrong:* renaming a pinned key later becomes a deliberate, test-visible act, which is the point. *Status:* built in c43bc48.

### Rulings: Plan and process

**Ruling 0: Work on the `phase-1-core` branch in the main checkout, with no separate worktree.** CLAUDE.md asks for one branch per phase, and nothing else was in flight. *If wrong:* none; the work can move to a worktree later. *Status:* in effect (all the commits are on `phase-1-core`, from 35ee07e).

**Ruling 1: Task 1 does not create the branch.** The plan's first step creates `phase-1-core`; it already existed, so the step only checks that it is on that branch. *If wrong:* none. *Status:* in effect.

**Ruling 2: Task 1's expected test count is 5, not 4.** The plan said 4, but the file has 5 test functions, and Swift's test tool counts each one. *If wrong:* none. *Status:* built in 9a7adff.

**Ruling 5: Test fixtures live inside the one test file that uses them.** Only the shared `Support/` files hold shared fixtures. *Why:* it avoids name clashes between test files that would otherwise declare the same names (`s1`, `day` and so on). *If wrong:* none. *Status:* in effect.

**Ruling 40: The last task changes no behavior.** It did only the formatter pass, the cleanups routed to it, the docs and the CLAUDE.md check-off. The test count could only go up and no test could be weakened; nothing was pushed; its last commit is "Phase 1 complete: Core engine". *If wrong:* none. *Status:* built across a7e5b0b to dd0ed61.

**Ruling 41: The lint gate is the formatter's own default.** The check is CLAUDE.md's `swift format lint` with default settings and no settings file; lines over 100 characters that the formatter leaves alone are fine; a comment that trips the clock and random-ID search is reworded, never the search. Four capital-letter test fixture names (A, AX, B, AY) kept their names and carry a formatter exemption instead of being renamed in about 350 places; that was a judgment call, and the review accepted it. *If wrong:* none. *Status:* built in a7e5b0b and 7068dfb.

**Ruling 42: All notes for phases 2 and 3 live in one place.** A new section at the end of the phase 2 plan, "Carried forward from phase 1", in two parts ("Phase 2 must do" and "For the phase 3 plan"); no phase 3 plan exists yet. *If wrong:* none. *Status:* built in 8b6290d; extended in 52f65a3.

**Ruling 43: CLAUDE.md gets only four kinds of edit.** The phase 1 check-off, the Core folder comment, your linked-set sentence in the conflict bullet, and four one-line gotchas (watch numbers are 32-bit; the CSV writer reads text in its smallest Unicode pieces; decimal sums depend on order; the harmless linker warnings). Nothing that was marked (Drew) was changed. *If wrong:* none. *Status:* built in dd0ed61; changed by Ruling 50 for two lines. (One more sentence was added to the conflict bullet on 2026-12-18: the overlap rule from your Q12 answer.)

**Ruling 50: The fix wave may edit two stale CLAUDE.md lines and some stale plan text.** It overrides Ruling 43 for these lines only: CLAUDE.md's stale Status paragraph and its "Next step: a plan" line (neither is your text); "superseded by Q11" pointers in the phase 1 plan's D10, the Task 10 interface and merge rule, and the Task 9 test list; the phase 2 plan's carried-forward section (relabel the walk-away item "Open for Drew", trim the crossings bullet, add notes); and renaming an over-claiming test to `stretchesThatStartTogetherAddUpTheSameInAnyInputOrder`. *If wrong:* none. *Status:* built in 52f65a3.

**Ruling 53: Three new questions were recorded, not decided.** The Q2 wrinkle (typing the same rate again can flip a past break's pay), Q14 (CSV rows and the report total can differ by cents) and Q15 (how midnight pieces are priced); and Q12 gained two cases. *Why:* each touches how time or pay is counted, which is your call. *If wrong:* none. *Status:* recorded in the phase 2 plan (52f65a3); all open when written, see *Open questions for you* (answered by Drew 2026-12-18: Q14 and Q15 keep the defaults and Q12 flags both stretches; the Q2 wrinkle is still open).

**Ruling 56: Four stale lines in the phase 1 plan stay as they are.** They still describe the pre-review code: the stretch constructor's default for the hand-set flag, undo without an error, the money-rounding comment, and the stable-ID precondition snippet. Three more lines of the same plan went stale on 2026-12-18, when you changed the Q5 rule so that a stop during an overrun drops the overrun: item 5 under its *Questions for Drew* (about line 47), its stop rule R7 (about line 608) and its test-table case "stop during overrun keeps it up to the stop (Q5)" (about line 660) still say that a manual stop keeps the overrun up to the stop. They are left alone like the other four, and Ruling 62, the code and its tests are the authority for the Q5 rule. *Why:* the fix wave was told to rewrite nothing else there, and the code and the phase 2 plan are the authority. *If wrong:* someone reading the old plan meets stale snippets, and the compiler shows the difference at once. *Status:* parked.

### Rulings made after this record was first written

These nine came after the record was written, while your answers of 2026-12-18 were being built and checked.

**Ruling 59: The rounding fix was checked without a new reviewer.** The fix to `Money.rounded` (e99cb1f, with the note in 3f1fe60) was checked by the session that runs the build instead of by a fresh reviewer. The whole suite passed (258 tests), the formatter check, the license headers and the clock search were clean, the change was read, and in a scratch copy with the old 30 put back the new test failed for both report sizes on both of its checks. *Why:* the fix is one number, and the earlier re-review had already verified it in a scratch copy. *If wrong:* a flaw in the new test or its comment goes unreviewed. *Status:* built in e99cb1f; checked as described.

**Ruling 60: The CSV formula guard covers the four text columns.** (Implements your Q13.) The CSV writer puts an apostrophe in front of the job, project, sub-task and Todoist task text when it starts with `=`, `+`, `-`, `@`, a tab or a carriage return. The number, date, kind and flag columns never get one. *Why:* a guard on a number column would corrupt a negative number, and those four columns are the only ones where you type the text. *If wrong:* a name that really should start with one of those characters exports with an extra apostrophe. *Status:* built in 335239d.

**Ruling 61: "Use the rate book again" on a stretch that is not set by hand changes nothing.** (Implements your Q10.) The new edit does nothing and raises no error when the stretch's rate was not set by hand. Like `setRate`, it first refuses a stretch that cannot be edited (one that ends in the future, reaches into the running timer or has no length), with the same error (Ruling 64), whether or not the rate was set by hand. *Why:* it matches how typing the rate a hand-set stretch already has behaves today, which also changes nothing, and how `setRate` checks the stretch first. *If wrong:* the screen may want a "nothing to change" message; the Store can check the flag first. *Status:* built in 48ab9a5; the refusal of a stretch that cannot be edited was added in bccc2c9.

**Ruling 62: Only a stop that arrives during an overrun drops it.** (Implements your Q5.) A stop that comes while the timer is in an overrun removes the overrun and ends the session where the break was scheduled to end, as the 30-minute auto-end does. An overrun that a pause or the start of work (Back) had already closed keeps its stretch, even if the session is stopped later. A job switch made during an overrun does not close it (the switch waits until work starts), so a stop after a switch still drops the overrun. The stop that settles two overlapping timers (a sync conflict's superseded stop) counts as a stop like any other, so it drops an overrun too. The cut timer's last stretch is then the break the overrun followed, and that break is flagged "needs review" whether the cut falls inside the overrun or exactly at the break's scheduled end, because spec section 6 flags both timers' stretches (the other timer's stretch is flagged too). This was first built the other way, with nothing flagged for a cut inside the overrun; Ruling 65 changed it, and the one assertion of the test `aSupersededStopDuringAnOverrunDropsItLikeAUserStop` that expected no flag was changed to expect the flag on the break (Ruling 66). No other existing test changed. *Why:* Q5 asked about a stop during an overrun, and the other overruns are not stops during one. *If wrong:* a paused overrun that is later stopped still shows as unpaid break time. *Status:* built in b51a094; the flag on the break for a cut inside the overrun was added in 91f4ce2 (Ruling 65).

**Ruling 63: The planned shape of the 60-minute cap on hand-made breaks (not built yet, and not confirmed by you).** (Your Q3.) A break made by hand (its times edited by hand, work turned into a break, or a break added by hand) is paid for at most 60 minutes. The plan: the first 60 minutes stay a paid break, and the excess becomes a separate unpaid overrun stretch right after it, the same shape the timer makes for a break that runs long. Every timesheet edit that can create or lengthen a break (add, setTimes, setKind, merge and move) applies it, undo takes it back, and breaks the timer makes keep their scheduled length. *Why:* the 60 minutes plays the part of the scheduled length that a hand-made break does not have; amount = rate x time stays true, the report's paid and unpaid break totals stay as they are, and an overrun can never be paid (Ruling 45). *If wrong:* the excess shows as an overrun stretch instead of part of the break, and one hand edit can create two stretches. You were told this shape in chat on 2026-12-18 and answered only the timing question, so you have neither confirmed nor corrected it; you can correct it before it is built. *Status:* planned; built after the weekly usage reset on 2026-12-22 (7 PM Pacific); recorded in the phase 2 plan.

**Ruling 64: The rate-book edit refuses a stretch that cannot be edited, like `setRate`.** (Follows your Q10 answer.) The edit that gives a stretch back to the rate book (`useRateBook`, Ruling 61) now checks the stretch's times first, as `setRate` does, before it looks at whether the rate was set by hand. A stretch that has no length, ends in the future or reaches into the running timer is refused with the same error, even when its rate was not set by hand and the edit would otherwise change nothing. *Why:* the edit is `setRate`'s sibling (it prices a stretch again without changing its times), and stretches must never overlap. *If wrong:* an edit that the Store could have shown as doing nothing throws for a stretch that is already invalid; that is rare, and it is what `setRate` does too. *Status:* built in bccc2c9.

**Ruling 65: A sync conflict that cuts a timer inside an overrun flags the break.** (Changes what Ruling 62 first built.) When a sync conflict stops a timer (a superseded stop) while it is in an overrun that has some length, the overrun is dropped (your Q5 answer) and the break at the overrun's start is flagged "needs review", so both timers still show a flag, as spec section 6 says. Before, nothing was flagged for a cut inside an overrun. A user's own stop flags nothing, as before. *Why:* spec section 6 says both stretches get flagged, and the other way left the cut timer unflagged. *If wrong:* in a rare conflict, the break before a dropped overrun shows "needs review" that you did not strictly need. *Status:* built in 91f4ce2.

**Ruling 66: One assertion of one test was changed, and no other existing test.** The test `aSupersededStopDuringAnOverrunDropsItLikeAUserStop` was added in this same stretch of work (b51a094) to document the behavior that Ruling 65 reverses, so it is not a phase 1 test and not a decision of yours. Its expected flags went from none to the break, and its comment was rewritten to say so. The session that runs the build allowed only that change, and every other existing test stayed as it was. *Why:* the test pinned the old behavior, so Ruling 65 could not be built without changing it. *If wrong:* one assertion of one test no longer pins the old behavior; the new tests pin the new one. *Status:* built in 91f4ce2.

**Ruling 67: The review of this wave found nothing serious, so there is no second round of code changes.** A reviewer checked the work built from your answers of 2026-12-18 (the notes call it wave A). It found no Critical or Important problem and five small errors in the documents. All five are fixed in one docs-only commit, the one that added this ruling, because this record goes to you and three of them said something false: a question shown as open after you had answered it (M5), a plan line described as "Open for Drew" that now says you decided it (N1), and a job switch said to close an overrun when it only waits (Ruling 62). The other two were wording slips in the spec: "a to-do title" in the CSV text where the column holds a Todoist task, and your 2026-12-18 mark on a sentence you did not say. Four small test gaps and two minor observations, each labelled "found by the wave A review", are listed under *Deferred minors* and may be picked up with the 60-minute cap after the weekly reset. Three stale lines in the phase 1 plan are added to Ruling 56 and left alone. *Why:* the process allows one fix wave and one scoped review, and every finding was minor. *If wrong:* a rare path (a stop in an overrun that crosses local midnight, a stop with the reason "overrun timeout", a job switch followed by a stop) has no test of its own, though the reviewer's probe found no defect there. *Status:* done in the commit that added this ruling.

### Smaller choices made while building (no ruling number)

These came up while building, were reviewed and were accepted without a numbered ruling. Each changes how time or edits behave a little, so they are listed here too.

- **A break counts as "started by the chime" only if a work piece ends exactly where it begins** (Task 8). A break you paused and resumed does not count. The Mac's activity rules use this.
- **Walk-away actions dated before the current stretch began are ignored** (Task 8).
- **Delete, the second stretch of a merge, and restore mark a stretch as edited** (Task 9). An edit made by hand is flagged as edited, and these three count.
- **A stretch cannot be added by hand as an overrun** (Task 9). Only the timer produces an overrun.
- **Splitting at a time outside the stretch is refused** (Task 9), with the "end is not after the start" error.
- **Restoring a stretch that is not deleted is refused** (Task 9); restoring runs the same future-end and running-timer checks as other edits.
- **Undo puts back a stretch that has since disappeared from the list** (Task 9), instead of skipping it, so an undo is never partial.

## Deferred minors

A "minor" is a small finding that a review chose not to fix on the spot. Every one is listed here, grouped by theme and tagged with the plan task it came from. *Fixed in* names the commit. *Parked* means it was decided to leave it, usually for a later phase. *Still open* means no fix is recorded. Where two findings were the same issue they share one entry and the entry says so. The findings of the whole-branch review (M1 to M10) and the things the last fixes noticed and left alone come at the end.

### Money and pay

- **Typing the same rate again can flip a past break's pay** (Task 9). Re-entering the rate a stretch already has works its paid flag out again from today's breaks switch. This is the Q2 wrinkle, and the whole-branch review's M4 is the same issue, so there is one entry. *Status:* parked with Q2 (see *Open questions for you*).
- **A negative rate is accepted** (Task 9). Setting a rate by hand takes any number, because no rule said otherwise. *Status:* parked. Phase 2's rate control should check it, and whether a negative rate means anything is your call.
- **No tests for negative amounts** (Task 1). The money text and the milliseconds conversion have no negative-number cases ("amounts and durations are never negative in practice"). *Status:* still open.
- **A stored rate with junk after the number is accepted** (Task 3). Reading a rate back ignores extra characters after the number. *Status:* parked. Core always writes the rate itself, so only a corrupt record could do it. Phase 3 hardens reading.
- **Small pieces with no tests** (Task 3): a record's "touched" time, the ordering of device IDs, a paid stretch with no rate (it pays 0), and the stored form of rate periods. *Status:* partly fixed. The stored form of rate periods is now pinned (c43bc48). The rest is still open.
- **Pricing corners with no tests** (Task 4): the tie-break by ID text when two rate periods start together, a deleted project rate period, a job whose only rate starts later, and a project override. *Status:* still open.
- **"From the beginning" is stored as the earliest possible date** (Task 4). A rate period that really started at that date would tie with it. *Status:* still open. Nothing does this today.
- **A zero-length piece would be accepted as a stretch** (Task 7). The timer never produces one. *Status:* still open.
- **Rate-edit corners with no tests** (Task 9): a rate set on a deleted stretch, under the running-timer lock, or on an overrun. *Status:* the overrun case is fixed (a test was added in c011d1f). The other two are still open.
- **The hand-set flag: stored form, small pins and doc wording** (Task 9). No test pinned how the flag is stored (a missing key reads as "not hand-set"), that switching work and break leaves it alone, or that an added stretch starts without it. Some doc comments and a test name were also loose. *Status:* partly fixed. The whole-stretch stored form is pinned (c43bc48), and "an added stretch starts without the flag" has a test (ae83935). For the missing-key case, the work-or-break case and the wording, status unclear: not rechecked.
- **The CSV "paid" column prints the stored flag** (noticed during the final fixes). A corrupt record with a paid overrun would read "yes" next to an amount of 0.00. *Status:* parked.
- **The 24-place rounding has a size limit** (the half-cent rounding fix, Ruling 57). The first rounding to 24 places hides the drift in a long sum with about 3.5 times of room at 20,000 stretches: the largest shortfall measured was 1.4e-25 of a dollar, against the 5e-25 it hides, and nothing bigger was measured. A report of roughly 70,000 stretches could outgrow it. *Status:* parked. If reports ever get that big, narrow the first rounding to 18 to 20 places; a real amount that is not exactly on a half cent stays at least 2.8e-11 dollars from one for rates with up to four decimals, so that is still safe.

### Time zones, midnight and dates

- **A date that is not a real date, or a stamp far in the future, crashed the milliseconds conversion** (Tasks 1 and 10; one entry because it is the same conversion). Task 1 noted a not-a-number or infinite date. Task 10 found that a corrupt synced timestamp far in the future crashed the same step. *Status:* fixed in 839d9c4 (Ruling 47).
- **Invalid calendar dates fall back silently** (Task 2). "Add days" returns the date unchanged and "weekday" returns 1 for a date built with the unchecked public constructor. *Status:* still open.
- **Time zone offsets with seconds are cut to whole minutes** (Task 2). This affects only very old "local mean time" offsets. *Status:* still open.
- **A test that cannot tell a zone conversion from none** (Task 3). The stretch's local-date test uses a time (21:00 UTC) where both give the same date. The time-zone tests cover zones elsewhere. *Status:* still open.
- **The daylight-saving test never crossed midnight through the timer** (Task 7). *Status:* fixed in 9fbae41 (Ruling 52).
- **Midnight edge paths with no tests** (Task 7): an open stretch that sits exactly on midnight, a break or overrun that crosses midnight, a stop exactly at midnight, a chime exactly at midnight, the next-transition time while paused, flag inheritance by pieces, and some stretch fields. *Status:* still open. Only the 23- and 25-hour day splits gained a test (Ruling 52).
- **A stretch spanning thousands of years would be slow to split** (noticed during the final fixes). Splitting at midnight loops once per local day. Only a corrupt record could cause it, and it is slow, not a crash. *Status:* parked.

### Timer and walk-away

- **The timer's "last action" time moved for actions it ignored** (Task 5). *Status:* fixed in db2c647.
- **A stored value that was written but never read** (Task 5): the time left when a pause begins. *Status:* resolved by Task 6, which reads it when the pause ends (8a774a9).
- **Timer cases with no tests** (Task 5): starting with the Pomodoro rhythm off, Keep going with the rhythm off, stopping during a break, Keep going on a long break, a second start, and Back while working. *Status:* still open.
- **A documentation comment that does not attach** (Task 5). In the test helper, a comment followed by a blank line does not belong to the step it describes. *Status:* still open.
- **Keep going on a break that was paused and resumed** (Task 6). This is Q7. *Status:* answered by you ("this seems correct"); built as is.
- **More Task 6 cases with no tests**: pausing while suspended, resuming when the rhythm flips through a waiting job switch, stopping while paused, pausing during a manual break, and taking a break on a Pomodoro-off job and then pressing Keep going. *Status:* still open.
- **A switch to the same job with a different Pomodoro setting counts as no change** (Task 6). That is fine while the setting always comes from the job. *Status:* parked. The phase 2 plan says to keep it that way.
- **Walk-away timing at the exact limits has no tests** (Task 8): exactly 60 seconds, 10 minutes, 30 seconds and the 5-second grace. The "at least" and "at most" choices rest on those numbers. *Status:* still open.
- **A misleading leftover** (Task 8). One routine still stores an "unsettled" value that the finished pieces always overwrite. *Status:* still open.
- **The settled-through time can pass an unanswered walk-away** (Task 8). That is acceptable, because the edit lock stays at the start of the unanswered range. It wants a test and a doc comment. *Status:* parked. The phase 2 plan says to lock edits with `lockedFrom`, not `settledThrough`. The test was not added.
- **One walk-away test half-checks nothing** (Task 8). In the test for "no overrun end from input before the overrun or while paused", the paused half hits a case that returns nothing by construction. *Status:* still open.
- **A "needs review" flag goes with a break that Keep going removes** (Task 10). Nothing produces such a flag today. *Status:* still open (a code comment says so).
- **A "needs review" flag can vanish under clock skew** (Task 10). If two devices' clocks disagree, the winner's flag could sort before its own start and be ignored. The whole-branch review's M10 is the same issue. *Status:* fixed in 5b52ee2 (Ruling 49).
- **Five test gaps, found by changing the code and watching the tests still pass** (Task 10): the merge's choice of base when one side has no stamps, the tie-break for the winner's earliest stretch, a flag on a break, a flag on an overrun, and flagging a positive-length overrun that a superseded stop closes (this one no longer applies: since your Q5 answer of 2026-12-18 a stop, a superseded one included, drops an overrun that is still open instead of closing it). *Status:* parked. Each needs one test, to be added with phase 3's sync work.
- **Three timers at once** (Task 10). The stop's ID depends only on the loser, so with timers A, B and C running, two pairs can give A stops with the same ID but different cut times. *Status:* parked. The phase 2 plan has the note and two ways to fix it.
- **The engine flags extra pieces of a cut stretch that crosses midnight** (Task 10). This is Ruling 27. *Status:* parked (no action needed; see Ruling 27).
- **No test stops a timer in an overrun that crosses local midnight** (found by the wave A review). The review's probe found no defect there, but no test pins it. *Status:* still open.
- **No test has a stop with the reason "overrun timeout" inside an overrun** (found by the wave A review). The review's probe showed it behaves like a user stop: the overrun is dropped and nothing is flagged. *Status:* still open.
- **No test has a job switch during an overrun followed by a stop** (found by the wave A review). The switch only waits (Ruling 11), so the stop should still drop the overrun, and the review's probe found no defect. *Status:* still open.
- **A sync-conflict stop dated at or after the 30-minute auto-end flags nothing** (found by the wave A review). By then the session has already ended at the break's scheduled end, so the stop reaches an ended session and changes nothing, and no overlap exists then. This is not new; the stop-in-an-overrun change left it as it was. *Status:* parked.
- **After a stop in an overrun, the timer's "last action" time is the stop's time, not the break's scheduled end** (found by the wave A review). The session ends at the break's scheduled end, as with the 30-minute auto-end, but the recorded last action time differs: after the auto-end it stays at the last action before. The review found nothing in Core that depends on the difference. *Status:* parked.

### Edits, undo and overlaps

- **Undo could restore a stretch into the running timer or into the future** (Task 9). Undo skipped the future-end and edit-lock checks, so it could put back a stretch that overlaps what the timer will save: double billing. *Status:* fixed in b97710e (Ruling 44).
- **Undoing the creation of an already-deleted stretch rewrites its deletion time** (Task 9). It was thought this might be covered by the rule that skips identical content. Checking the code, it is not, because the deletion time is part of the content compared. Nothing tests it. *Status:* still open (checked against the code).
- **A merge dropped the second stretch's review flag, and checked midnight only in the first stretch's zone** (Task 9; the whole-branch review's M3 is the same issue). *Status:* the flag is fixed in 5b52ee2 (Ruling 49). The zone check is parked as rare.
- **Edit checks mix raw dates and milliseconds** (Task 9). The end is compared with "now" and the edit lock as raw dates, and with the start in milliseconds, although the plan says milliseconds throughout. *Status:* still open.
- **Edit cases with no tests** (Task 9): an edge-touching neighbor staying unchanged, a partial trim on the start side, a deleted neighbor being ignored, a split tail that crosses midnight, undo of a delete, a merge or a removed neighbor, the restore edit refusing a future end or a clash with the running timer, and an edit that changes only the start. *Status:* still open. The last fixes added tests for undo being refused (b97710e).
- **Undo's earlier states that overlap each other would trim one another** (Task 9). That cannot happen from a valid state. *Status:* still open; no change planned.
- **Undo can also refuse with "the end is not after the start"** (found when the final fixes were re-checked), if the saved earlier state is itself invalid. The code comment and the phase 2 plan name only two refusal reasons. *Status:* parked (wording only).

### Sync and merge

- **A stamp's time can still be set below a millisecond after it is created** (Task 10). The stamp's time is a public variable, so a value with fractions of a millisecond could be assigned later and skip the rounding. Nothing does that today. *Status:* parked. Making it read-only was optional and was not done.
- **A code comment quoted the spec's merge rule in CLAUDE.md's wording** (Task 10). *Status:* fixed. The comment was replaced when your Q11 answer was built (991be3b), and Task 13 confirmed nothing like it is left.
- **Six follow-ups from the review of the Q11 merge** (Task 10; labeled Q11-M1 to Q11-M6 here, so they are not confused with the whole-branch review's M1 to M10).
  - *Q11-M1, the "known limit" paragraph was incomplete.* The end time can also differ between merge orders, and with four or more devices one more round can be needed. *Status:* the paragraph is fixed (2509bb8) and a four-device chain test was added. A test pinning an end-only difference was not added; still open.
  - *Q11-M2(a), a test where neither side has a stamp on the linked set.* *Status:* fixed in b95556e.
  - *Q11-M2(b), copies that already cross were not pinned by a test.* *Status:* fixed in 2509bb8 (that limit is now pinned).
  - *Q11-M2(c), the random tests build only consistent copies and up to three devices.* *Status:* parked to phase 3.
  - *Q11-M3, one test file had grown to 1,118 lines.* *Status:* fixed in 28fef84 (the linked-set, repair and property tests moved into their own files).
  - *Q11-M4 to Q11-M6, three doc gaps.* The rule "the repair's flag must not be one of the fields" is not enforced by code, and the doc now says so. For "a raised flag beats an unraised one at the same stamp" to hold, the raised flag's text must sort higher, and the doc now says so. The lost-values doc now says a field can be listed twice. The doc also now says that two copies which tie on every field and stamp can merge differently in their bookkeeping part, which is harmless while phase 3's store re-stamps it. *Status:* fixed in dc14245.
- **Two more points after the Q11 repair was reviewed again** (Task 10).
  - *Q11-M7, two comments said a merge "never leaves" a crossed copy.* That holds only when neither input crosses. *Status:* fixed in dc14245.
  - *Q11-M8, one local variable would make "one newest stamp for all" explicit.* It has no effect on behavior. *Status:* parked (skipped on purpose).
  - A related note: copies equal in fields and stamps but different in bookkeeping can merge differently in one bookkeeping field. That was already known (it is the last part of Q11-M4 to Q11-M6) and documented. *Status:* no action.

### CSV and reports

- **Decomposed accented text was not pinned at the byte level** (Task 11, T11-M1). A change that rewrote such text into the composed form would have passed every test. *Status:* fixed in 6987e93.
- **An import-order lint warning in the CSV tests** (Task 11, T11-M2). *Status:* fixed by the formatting pass (a7e5b0b).
- **Three linker warnings in test output** (Task 11, T11-M3). They are toolchain noise. *Status:* no action; CLAUDE.md says to ignore them.
- **The tie-break in the report's addition order was untested** (Task 12, T12-M1). A change that compared only start times would have passed. *Status:* fixed in a2b975c.
- **The Pomodoro total can overflow** (Task 12, T12-M2). It is a plain addition; a corrupt synced count near the largest number would crash the report. *Status:* parked (Ruling 55).
- **An import-order lint warning in the report tests** (Task 12, T12-M3). *Status:* fixed by the formatting pass (a7e5b0b).
- **Report totals use plain 64-bit additions** (found when the final fixes were re-checked). Two corrupt stretches in one report (an end of 1e300, a start in 2026) would still crash it. Not new; the old code crashed earlier. *Status:* parked. Phase 3 checks records when they arrive (see Ruling 55).
- **No CSV test has a name that starts with a byte-order mark or a combining mark and then an equals sign** (found by the wave A review). The guard looks only at the first character, and these names do not start with `=`, `+`, `-`, `@`, a tab or a carriage return, so they get no apostrophe; the review found them not a trigger by construction, but no test pins that. *Status:* still open.

### Stored data and bad data

- **The stored JSON was mostly unpinned** (Task 3). Only the "stop" and "keep going" actions were pinned, so a renamed key could have broken stored data in phase 2. *Status:* fixed in c43bc48 (Ruling 48).
- **The activity settings' stored form is not pinned, and the stamp text is only exercised when reading** (noticed during the final fixes). *Status:* parked. Pin both when phase 2 or 3 stores them.
- **Walk-away settings can crash the activity rules** (noticed during the final fixes). The rule that turns the settings' seconds into milliseconds crashes on a not-a-number or huge value, and a subtraction there can overflow now that the conversion clamps. These are the device's own settings, not synced. *Status:* parked. Phase 2 validates that settings are finite and positive.

### Tests, formatting and housekeeping

- **Lines over 100 columns** (Tasks 2, 3 and 7, and a part of Task 9's list; one entry, because it is the same lint issue). *Status:* settled by Ruling 41. The formatting pass (a7e5b0b, 7068dfb) fixed what the formatter reports, and longer lines the formatter leaves alone are fine.
- **A fixture helper uses `try!`** (Task 2). A bad fixture string would crash the whole test run instead of failing one test. *Status:* still open (tests only).
- **A stale comment in a test** (Task 4). A leftover "Review Focus 4" plan reference in the pay tests reads oddly. *Status:* still open.
- **One test class sits in another's file, with an import-order lint warning** (Task 10). *Status:* the lint warning is fixed (a7e5b0b). The placement is allowed by the plan and kept.
- **The formatter moved an import above the license header in 19 test files** (Task 13). The header check catches it. *Status:* no action; a fifth CLAUDE.md gotcha was judged low value.
- **Task 13's own docs and wording minors** (T13-M1 to T13-M7).
  - *T13-M1, the phase 2 plan's "Walk-away near midnight" bullet sat under "Phase 2 must do" but asks phase 2 to do nothing.* *Status:* fixed in 52f65a3 (relabeled "Open for Drew").
  - *T13-M2, some phase 2 bullets were too long.* *Status:* fixed in 52f65a3 (the crossings bullet was trimmed).
  - *T13-M3, a test name overclaimed what it checks.* *Status:* fixed in 52f65a3 (renamed to `stretchesThatStartTogetherAddUpTheSameInAnyInputOrder`).
  - *T13-M4, the phase 1 plan's merge text (D10, the Task 10 interface and rule) and the Task 9 test list were stale against your Q11 answer.* *Status:* fixed in 52f65a3 (pointers added).
  - *T13-M5, CLAUDE.md lines 11 and 27 were stale.* *Status:* fixed in 52f65a3 (Ruling 50).
  - *T13-M6, a lone line in a formatted list of keys.* *Status:* no action; cosmetic.
  - *T13-M7, three linker warnings in the test output.* *Status:* no action; documented in CLAUDE.md.
- **A comment in the rounding tests still said 30 places** (the half-cent rounding fix). In `SupportTests.swift`, the comment above the scale-33 check in `roundedKeepsTheScaleItIsAskedFor` named the old 30 places; the check itself does not depend on 30. *Status:* fixed in the commit that records your 2026-12-18 answers (the comment now says 24; no code and no check changed).

### The whole-branch review's minor findings, M1 to M10

- **M1, the CSV rate cell is rounded to two decimals.** A $12.345/h rate prints 12.35 while the amount used 12.345. *Status:* folded into Q14 (parked with it).
- **M2, time-zone details.** The CSV time-zone cell is the start's offset only, so on a daylight-saving night the end clock can read earlier than the start. An unknown zone name silently becomes GMT. Keep going reopens work in the zone of the Keep going action, not the break's. *Status:* parked.
- **M3, merge drops the second stretch's review flag and checks midnight only in the first stretch's zone.** *Status:* the flag is fixed in 5b52ee2 (Ruling 49); the zone check is parked. (Same issue as the Task 9 entry above.)
- **M4, a same-rate "set rate" flips the paid flag.** *Status:* the Q2 wrinkle, parked with Q2. (Same issue as the first entry under *Money and pay*.)
- **M5, midnight pieces are priced differently by the timer and by a hand edit.** *Status:* recorded as Q15 (Ruling 53); Q15 was answered by Drew 2026-12-18 (keep the default), so it stays as built.
- **M6, the hand-set flag had a default value in the stretch constructor.** *Status:* fixed in ae83935 (Ruling 51).
- **M7, the paid-or-not rule is written twice** (in the timesheet edits and in pricing). *Status:* parked. The phase 2 plan says to make it one function.
- **M8, settings are in seconds while the rest of Core uses milliseconds.** *Status:* parked. The phase 2 plan says to validate settings (every duration positive, the long-break count at least 1).
- **M9, two more ways to overlap after sync.** A merge can leave a stretch that crosses midnight, and a stretch added by hand on one device can overlap a timer running on another. *Status:* added to Q12 (Ruling 53); Q12 was answered by Drew 2026-12-18 (flag both), to be built in phase 3.
- **M10, a review flag can vanish under clock skew.** *Status:* fixed in 5b52ee2 (Ruling 49). (Same issue as the Task 10 entry above.)

The review also found three test gaps: no timer test across local midnight on a 23- or 25-hour day, no test that a backdated rate period leaves a saved stretch alone, and no test that an overrun stays unpaid from the timer through to the saved stretch. *Status:* all three fixed (Ruling 52; 9fbae41 and c011d1f).

### Noticed and left alone by the last fixes

These four are among the minors listed above, each in its theme: the activity-settings crash (*Stored data and bad data*), the CSV paid column (*Money and pay*), the unpinned activity-settings and stamp text (*Stored data and bad data*), and the day-by-day midnight split (*Time zones, midnight and dates*). All four are parked. The same list also named these, which are covered elsewhere:

- The Pomodoro total in a report is a plain addition: Ruling 55.
- Undo's check order: the edit checks look at the future before the edit lock, so a restored end in the future is reported before a clash with the running timer. The order only decides which error shows (Ruling 54).
- Four lines of the phase 1 plan that still describe the code before the review: Ruling 56.

## Notes

Things to know that are not decisions or questions. The reminders for phases 2 and 3 are in the phase 2 plan, not here.

**N1: Walk-away near midnight.** This was an open question; you answered it on 2026-12-18 (keep the default). See *Answers from Drew on 2026-12-18*.

**N2: Linked pay fields in sync.** This became Q11 once a review confirmed it. You answered it ("Group them"). See *Decisions you already made*.

**N4: A limit in the Q11 merge.** The repair for a crossing (a merged end that is not after the start) works one pair of copies at a time. So three copies of one stretch, merged in different orders, can end differently. Usually one order flags the stretch "needs review" and the other does not, or the end differs by one edit. In 60,000 simulated histories the two usual orders ended at different values 0.6 to 0.8% of the time. With copies built with no regard for how real devices write (arbitrary copies), 439 of 1,019 crossing triples differed; with copies a device can really make, 73 of 258. Fields outside the linked set never differ. Within one order the three devices end equal, and once devices exchange their results they converge. No order ever produced a paid break, a negative-length stretch or a sub-task under another job. Phase 3 should expect two devices to hold different merge results for a crossing until they exchange, because the server's record is the point where updates are put in one order. Two tests pin the limit, and the merge's docs state it. *Status:* known limit; built in 991be3b and 2509bb8.

**N5: A merge limit that real edits cannot reach.** If a copy of a stretch already crosses before it is merged, the merge can change what an earlier merge of the same copy left. Copies built by real edits and syncs never get there (610,000 crossed pairs were tried, with no failures). Only stamp patterns that no device can write do. *Status:* known limit; documented (Ruling 39 lists it as an accepted cost).

**Q9 parts beyond your answer (no reply yet).** Your Q9 answer covered start-time edits. Three more rules went with it, and you were told in chat. Moving a stretch to another job or project re-prices it and clears the hand-set flag, because spec §5.6 says a moved stretch gets the new job's rate. Merging two stretches keeps the flag if either had it. Split halves and midnight pieces keep it. *Default built:* as listed (Ruling 18). *If you disagree:* each is one branch in the timesheet edits, with its test.

**A build-tool glitch.** One test run (Task 9) hit a "disk I/O error" from SwiftPM (the Swift package build tool) in its build database. The results were unaffected. It is probably because the project folder sits in a folder that iCloud syncs, which can confuse build files.
