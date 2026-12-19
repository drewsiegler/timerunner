# TimeRunner — Design

| | |
|---|---|
| Date | 2026-12-17 |
| Owner | Drew Siegler |
| Status | Approved by Drew, 2026-12-17 |
| Builder | Claude Code |
| Name | **TimeRunner** on the icon and in Siri. App Store listing: **TimeRunner: Pomodoro & Pay** |
| IDs | App: `io.github.drewsiegler.timerunner` · iCloud container: `iCloud.io.github.drewsiegler.timerunner` |

## 1. Intent

**The test for every decision:** *know what each job owes you without stopping work to manage a timer.*

TimeRunner is a free, private time tracker with a Pomodoro timer built in. It runs natively on Mac, iPhone and Apple Watch and syncs through the user's own iCloud. Drew is the first user. The app is free for anyone, collects no data, and accepts tips.

Time goes in hands-free: Siri, the Watch, the Lock Screen, the Mac menu bar. What comes out is rough and personal: hours and earnings per job, nightly, weekly and monthly summaries, and a CSV export the user takes into whatever they invoice with (Excel, Numbers, or something heavier). The app does not invoice.

## 2. Goals, non-goals, anti-goals

### Goals
1. **Hands-free control.** Start, switch jobs, add or switch sub-tasks, handle breaks, pause and stop, all without opening the app.
2. **Correct pay per job.** An hourly rate per job (with an optional per-project override), a per-job switch for whether breaks are paid (with a history, like rates), and rate changes that never rewrite past earnings.
3. **Pomodoro built in.** On by default per job, and easy to run without (meetings).
4. **A timesheet that's easy to fix.** Every edit can be undone and is visibly marked.
5. **Personal reporting.** Optional nightly, weekly and monthly summaries, full reports, and CSV export.
6. **Sync without a server.** iCloud across Mac, iPhone and Watch. Everything works offline.
7. **Calendar feeds as reference points.** Events show next to tracked time, and events linked to a job nudge when they start.
8. **Todoist (later phase).** Track time against Todoist tasks, and optionally write the time back.

### Non-goals (v1)
- Invoicing, client billing, pay-period locking, rounding rules.
- Multiple users, teams, sharing.
- Android, Windows, the web, or an iPad-specific layout (the iPhone app can simply run on iPad).
- Multiple currencies.
- Mirroring Todoist projects as jobs.
- Integrations with a specific calendar provider (Google or anyone else). Feeds are standard iCalendar links.
- Logging time automatically from calendar events.
- Languages other than English (keep strings localizable).

### Anti-goals (failures even if everything technically works)
- **Silent money errors.** Time on the wrong job, time counted twice, work logged as break (or the reverse), or past earnings changing because a rate changed, without the user being told.
- **Babysitting the timer.** Any routine action that requires opening the app.
- **Data leaving the user's control.** Analytics, telemetry, crash-reporting SDKs, ads, a server run by the developer, or any network call beyond iCloud and the integrations the user turns on.
- **Lock-in.** The user can't get all their data out, or can't delete all of it.

## 3. Constraints

### Platforms and distribution (decided)
- Native Swift and SwiftUI apps for iPhone, Apple Watch and Mac.
- Minimum OS: iOS 26, watchOS 26, macOS 26. Use Siri AI features where iOS or macOS 27.3 or later is installed (see 5.5).
- The iPhone and Watch apps ship through the App Store. The Mac app ships through the Mac App Store (sandboxed). Drew's Apple Developer Program membership is active.
- The source code is public on GitHub.
- **Names (Drew):** **TimeRunner** on the icon and in Siri. The App Store listing is **TimeRunner: Pomodoro & Pay**.
- **IDs (Drew: the same prefix as District Lookup):** prefix `io.github.drewsiegler`, app ID `io.github.drewsiegler.timerunner`, iCloud container `iCloud.io.github.drewsiegler.timerunner`, App Group `group.io.github.drewsiegler.timerunner`. The IDs for the Watch app and the extensions build on the app ID, and the builder names them. **(call: the App Group name)**
- **Universal purchase (call):** the iPhone and Mac apps share the app ID and one App Store record, so they share a listing and the tip jar. The Watch app ships with the iPhone app.

### License (decided)
- GNU AGPL version 3 (SPDX `AGPL-3.0-only` in each source file's header). **(call: "-only" matches "version 3" as Drew put it)**
- Plus an **App Store distribution permission, worded narrowly**: only the official app, published by Drew, may ship through Apple's stores. A broad exception would let anyone publish a copy of the app on the App Store.
- Outside contributions are accepted under AGPL-3.0 plus that same permission, as stated in CONTRIBUTING.md, with a DCO sign-off on each commit. This is what lets Drew ship code other people contribute.
- Draft wording is in Appendix A. **It is a draft, not legal advice.** Have someone who knows free-software licensing review it before the first public release.
- Every dependency must have a license compatible with AGPL (for example MIT, BSD or Apache-2.0).

### Money (decided)
- The app is free. Tips come through an **in-app tip jar**: consumable in-app purchases that unlock nothing.
- The Ko-fi link goes on the website and GitHub only. **It never appears in the app or in its App Store metadata**, because App Review has rejected outside tip links even on the US storefront.

### Privacy (decided)
- No analytics, telemetry, crash-reporting SDKs, ads, or third-party SDKs that make network calls. The target App Store privacy label is **Data Not Collected.**
- Allowed network traffic, all going directly from the device: Apple's CloudKit (the user's private database), the calendar feed hosts the user adds, and the Todoist API if the user connects it.
- Calendar feed links and the Todoist token are secrets. Store them encrypted (in the Keychain or in CloudKit encrypted fields), never log them, and never show them in full after they've been entered.
- The website has a short privacy policy that says all of the above.

### Platform facts this design depends on (checked December 2026)
- **App Shortcuts (built-in Siri phrases):** every phrase must include the app's name. A free-text value, like a brand-new sub-task name, can't be part of the phrase, so Siri asks for it as a follow-up. Values the app already knows (jobs, projects, saved sub-tasks) can be part of the phrase, as long as the app refreshes its shortcut parameters whenever they change. **The hard limit is 10 App Shortcuts per app.**
- **Siri AI (iOS and macOS 27.3+, on Apple Intelligence hardware):** can run the same App Intents from natural speech, often without the app's name. Classic App Shortcuts keep working on older systems and devices, so they're the baseline.
- **Siri on Watch:** the watch app needs its own App Shortcuts provider. If the user declines the watch's "Turn on TimeRunner shortcuts with Siri?" prompt, there's no obvious way to turn it back on. Test this path, and document the recovery steps for users.
- **CKSyncEngine:** available on iOS 17+, macOS 14+ and watchOS 10+. It needs the CloudKit and Remote Notifications entitlements, and it can send and fetch changes on demand.
- **CloudKit's production schema can only grow.** Record types and fields can't be removed once they're deployed, so design record types carefully before the first production deploy.
- **Local notifications:** their content is fixed when they're scheduled (no code runs when they're delivered), and iOS keeps at most 64 pending per app.
- **Live Activities** run for at most 8 hours before the system ends them, so long sessions need to start a fresh one.
- **Mac activity sensing:** the break logic that notices typing needs "seconds since the last keyboard or mouse input," and that has to work inside the Mac App Store sandbox. Check this early with a small throwaway test. The fallback is the Input Monitoring permission, which sandboxed Mac App Store apps can request.
- **macOS 26 can show iPhone Live Activities in the Mac menu bar.** Check that this doesn't put two timers in the menu bar alongside the Mac app's own.

## 4. Approaches considered

| | A. SwiftData + automatic iCloud sync | **B. Local SQLite + CKSyncEngine (chosen)** | C. Event log, built on B |
|---|---|---|---|
| How it works | Describe the data once, and Apple syncs it in the background | Each device keeps its own SQLite database, and the app tells iCloud exactly what changed and when | Every action is saved as a permanent entry, and timesheets are calculated from the log |
| Gains | Least code, fastest to a working app | Sync on demand, written conflict rules that can be tested, and a local schema that can change freely | Merges never lose anything, and history and undo come built in |
| Costs | No control over sync timing, the last save wins, the data model is tied to iCloud's grow-only schema, and sync bugs are hard to reproduce | More code up front (mapping between the database and iCloud records, plus the conflict rules) | The most design work, and it protects against conflicts that are rare with one person and one timer |

**Chosen: B** (Drew agreed). The app promises numbers you can trust across three devices, and B is the only option where sync follows written rules that can be tested. A's unpredictable timing and last-save-wins behavior hit exactly the cases where money is at stake (two timers running, edits on two devices). C's main benefit, history and edit marks, is covered in B by an edit-history table.

**Ruled out early:** cross-platform toolkits (they can't properly build the Watch app, Siri support, Live Activities or controls) and any server run by the developer (it contradicts "no data collected").

## 5. Behavior

Items marked **(Drew)** were decided by Drew in conversation. Items marked **(call)** are Claude's decisions, made to fit the goals, and Drew can change them.

### 5.1 What the user works with
- **Job:** where pay lives. It has a name, a color or icon, an hourly rate (optional: a job with no rate is "unpaid," for example volunteer work), whether breaks are paid (a history of dated entries, like the rate history; see §5.4), and whether Pomodoro is on by default. **(Drew: per-job rates and a break-pay switch)** **(Drew, 2026-12-19: the switch has a history)** **(call: the switch and the Pomodoro default are per job)**
- **Project:** optional. It belongs to a job and can override the job's rate. **(call)**
- **Sub-task:** optional. It belongs to a project, or directly to a job that has no projects. It's created by voice or in the app and saved for reuse, and it can be linked to a Todoist task. **(Drew: sub-sections by Siri)** **(call: saved for reuse)**
- **Stretch:** one continuous piece of tracked time. It records start, end, job, project, sub-task, kind (work, break or break overrun), paid (yes or no), rate, amount, source (timer, manual or calendar nudge), and an edited mark.
- **Session:** the run from "start" to "stop." It groups stretches, counts Pomodoros, and continues across job switches.
- Jobs, projects and sub-tasks can be **archived**: hidden from pickers and from Siri, but kept in history and reports. **(call)**
- **Currency:** one for the whole app, defaulting to the device's region. **(call)**
- A stretch that crosses midnight is split in two at midnight when it's saved, so daily totals stay clean. **(call)**
- Times are stored in UTC, along with the time zone they were recorded in. Reports group by local date. **(call)**

### 5.2 Running the timer
- **Only one timer runs at a time,** across all devices. **(call)**
- **Starting:** by Siri, from the Watch, from the iPhone (app, Lock Screen Live Activity, Control Center, widget or Action button), or from the Mac (menu bar or a global keyboard shortcut). If no job is named, suggest the most recent one first. **(call)**
- **Switching** job, project or sub-task splits the current stretch at that moment. The Pomodoro rhythm keeps going instead of restarting. **(call)** A switch made during a break takes effect when work resumes, and the break belongs to the job that was active when it started. **(call)**
- **Pause and resume:** paused time isn't recorded. The session and the remaining Pomodoro time are kept. **(call)**
- **Stop** ends the session.
- **Timestamps, not a running counter.** The timer is stored as start times, the Pomodoro plan and the user's recorded actions. Every device calculates the current state from those, so each one shows the right time even before sync arrives. Displays use SwiftUI text that counts from a date, so they stay live without running in the background. **(call)**

### 5.3 Pomodoro and breaks
- **Per job:** Pomodoro is on or off by default for each job, and the session follows whichever job is active. Switching to a job with Pomodoro off pauses the rhythm, and switching back to a job with it on picks up where it left off. Starting a session "without Pomodoro" turns it off for the whole session. **(call)**
- **Defaults:** 25-minute work intervals, 5-minute short breaks, and a 15-minute long break after every fourth work interval. These are global settings. **(call)**
- **Break start (Drew):** at the chime, the break starts **unless the user is still working.**
  - **Mac:** if there was keyboard or mouse input within about 30 seconds of the chime, work keeps counting. The break starts at the first pause of about 60 seconds and is backdated to the last input. **(call: thresholds, configurable)**
  - **iPhone and Watch:** a **Keep going** action (on the notification, on the Live Activity, on the Watch, or by Siri) keeps work counting. Otherwise the break starts on the chime. Each Keep going adds 5 minutes to the work interval and then chimes again. **(call)**
- **Break end (call, the same rule in reverse):** at the break-end chime, work starts counting again **when the user is back.**
  - **Mac:** the first keyboard or mouse input after the chime.
  - **iPhone and Watch:** a **Back** action, or Siri "back to work."
  - Input *during* a break (before its chime) doesn't end the break, so personal browsing during a break stays a break. **Back** ends a break early.
- **Overrun:** break time past the scheduled length is recorded as a *break overrun* and is unpaid, even for jobs that pay for breaks. After 30 minutes of overrun with no activity, the session ends at the break's scheduled end. **(call)** A stop during an overrun drops the overrun the same way, so the session ends at the break's scheduled end. **(Drew, 2026-12-18)** An overrun that something else already closed (Back, a pause) keeps its unpaid stretch.
- **Breaks taken by hand** ("take a break," or a break in a session without Pomodoro) use the short-break length as their scheduled length, with the same chime and back-to-work rules. **(call)**
- **Walking away mid-work (Drew agreed):** if the Mac sees no input for 10 minutes (configurable) during a work stretch, it asks when the user returns: **keep it as work, make it a break, or drop it.** The app never decides on its own, because the user might have been on a call. Sleep and screen lock count as no input. This check exists only on the Mac, since phones and watches have no activity signal.
- **Forgotten timers (Drew agreed):** a daily check at the nightly summary time, which runs even if nightly summaries are turned off. If a timer is still running and there's been no activity for the past hour, a notification offers three choices: stop at the last activity (the last Mac input, or the last time the user touched the app on any device), stop at a time the user picks, or keep running. Because a notification can't run code when it's delivered, schedule it for the later of the summary time and one hour after the last activity, and push it back whenever there's new activity. The Mac app, which is always running, can also check directly. **(call: the one-hour rule)**
- **One alert per chime, not one per device.** Prefer the Watch (a haptic) when it's being worn and the Mac when it's in active use. Otherwise use the iPhone. The builder decides how to implement this. **(call)**

### 5.4 Pay rules (Drew: rates per job, and rates never rewrite the past)
- Each stretch uses the rate in effect when it starts: the project's override if there is one, otherwise the job's rate.
- **Rates have a history.** Changing a rate asks "starting when?" (default: now). Past stretches never change, and stretches added or moved later get the rate that applied on their date. **(call: this is how "never rewrite the past" works for backdated edits)** Editing a stretch's start time re-prices it at its new start; changing only its end keeps its rate. A rate set by hand stays through any change to the stretch's times. **(Drew, 2026-12-17)**
- Break stretches are paid only if the job paid for breaks when the break started, and only up to the scheduled break length.
- **The "breaks are paid" setting has a history, like rates.** Changing it asks "starting when?" (default: now). A break uses the setting in effect when it starts, and a change never rewrites a saved stretch. A saved stretch is judged again only when an edit prices it again (a new start time unless its rate was set by hand, a move to another job or project, work turned into a break or the reverse, a typed rate, or giving it back to the rate book), and then at its start. An edit that changes only a stretch's end, a split, a join, a delete, a restore and an undo keep the saved flag. A job with no entry in effect does not pay for breaks. **(Drew, 2026-12-19)** (built in `Core` on 2026-12-19)
- A break made by hand (its times edited by hand, work turned into a break, or a break added by hand) is paid for at most the short-break length (5 minutes by default, the length §5.3 already gives a break taken by hand on the timer), and only if the job paid for breaks when the break started (the break's saved flag records that). The rest of the break, up to 60 minutes in total from its start, is unpaid break overrun, and an overrun is never paid. A break never lasts past 60 minutes: the time after that is cut and not recorded, as if the session had ended at 60 minutes. Breaks the timer records keep their scheduled length, and the timer's 30-minute overrun auto-end does not change. **(Drew, 2026-12-18; corrected 2026-12-19)** (built in `Core`, commits c8adba2 and 236bd83; merged into `main` on 2026-12-19)
- Amount = rate × exact duration. **No rounding in the app (Drew).** Amounts are shown to the cent.

### 5.5 Siri and the other hands-free surfaces
One set of App Intents powers Siri, the Shortcuts app, widgets, Live Activity buttons, Control Center, the Action button and the Mac menu bar. **(call)**

**Built-in Siri phrases (Drew: no user-made Shortcut needed).** Use exactly the 10 App Shortcuts below. Every phrase includes the app's name, and each intent gets 2 to 4 phrasings. **(call: this set)**

| # | Intent | Example phrase |
|---|---|---|
| 1 | Start tracking [job, project or saved sub-task] | "Start Grant writing in TimeRunner" ("…without Pomodoro") |
| 2 | New sub-task (Siri asks for the name) | "New sub-task in TimeRunner" → "What's it called?" |
| 3 | Switch to [saved sub-task] | "Switch to Budget narrative in TimeRunner" |
| 4 | Keep going (put off the break) | "Keep going in TimeRunner" |
| 5 | Back to work (end the break) | "Back to work in TimeRunner" |
| 6 | Take a break now | "Take a break in TimeRunner" |
| 7 | Pause / resume (one toggle) | "Pause TimeRunner" / "Resume TimeRunner" |
| 8 | Stop tracking | "Stop tracking in TimeRunner" |
| 9 | What am I tracking? (spoken status) | "What am I tracking in TimeRunner?" |
| 10 | How much today? (hours and earnings by job) | "How much today in TimeRunner?" |

- Jobs, projects and saved sub-tasks are App Entities. Refresh the App Shortcut parameters whenever they change, so new names work in phrases. If there are many, register the most recently used ones.
- If a spoken name matches more than one item, Siri asks which one.
- Other intents that don't have built-in phrases can exist for the Shortcuts app and Siri AI.
- **Siri AI (27.3+):** make intents and entities easy for Siri to find (clear titles and descriptions, and entities indexed for Spotlight). Adopt an App Schema if one fits, but don't hold anything up waiting for one.
- **Live Activity** (on the iPhone Lock Screen and in the Dynamic Island, and also in the Watch's Smart Stack): shows the job, sub-task, phase and countdown, with **Keep going / Back / Stop** buttons.
- **Control Center control:** a start/stop toggle on iPhone, and on the Mac where macOS supports third-party controls.
- **Widgets:** the running timer and today's totals on iPhone and Mac, and a complication and Smart Stack widget on the Watch.
- **Action button** (iPhone and Apple Watch Ultra): the user can assign start/stop to it.
- **Mac:** a menu bar item showing the running time and phase, a global keyboard shortcut to start and stop, and "Open at login" so the menu bar timer and activity sensing are always running. **(call)**

### 5.6 Fixing the timesheet (Drew agreed)
- A **day timeline** shows tracked stretches next to calendar events.
- **Edits:** change a start or end time, split a stretch at a given time, merge two neighboring stretches, move a stretch to another job, project or sub-task, switch a stretch between work and break, set a stretch's rate by hand **(Drew, 2026-12-17)**, give a stretch back to the rate book (clears the hand-set rate, so the stretch is priced by the rate book at its start again) **(Drew, 2026-12-18)**, add a stretch by hand, or delete one.
- **No overlaps:** if an edit would overlap another stretch, the app trims the neighboring stretch and tells the user, so nothing is ever billed twice.
- **Undo** works for every edit, and each stretch keeps an edit history (what changed, when, and on which device).
- Edited stretches carry a visible **mark**, which also shows up as the `edited` column in the CSV.
- Moving a stretch to another job applies that job's rate as of the stretch's date.
- Editing happens on the Mac and iPhone. The Watch shows today's history, read-only.

### 5.7 Summaries and export (Drew: rough and personal, with CSV for invoicing elsewhere)
- **Summary notifications:** nightly, weekly and monthly, each of which can be turned on or off, at times the user can set (defaults: nightly at 9:00 pm, weekly on Sunday at 7:00 pm, monthly on the 1st at 9:00 am). They arrive on **one** device only (default: the iPhone, which the user can change) so there are no duplicates. **(call: the defaults and the single device)** Tapping a summary opens the full report.

  ```
  Tue · 6h 10m worked · $213
  Job A   4h 05m   $163   (+35m unpaid breaks)
  Job B   2h 05m    $50
  ```

- **Keeping summaries current:** a notification's content is fixed when it's scheduled, so reschedule the pending summary notifications with fresh totals whenever tracked data changes. If a timer is running, count it up to the summary time and note that it's still running. The forgotten-timer check (see 5.3) is a separate notification. **(call)**
- **Full report:** covers a day, week, month or custom range, with totals per job, then per project, then per sub-task. It shows hours, earnings, paid and unpaid breaks, and the Pomodoro count.
- **CSV export (Drew):** the user picks a date range and shares the file (to Files, Mail and so on). **One row per stretch, with exact minutes and no rounding.** **(Drew approved)**

  ```
  date,start,end,tz,job,project,subtask,kind,minutes,paid,rate,amount,edited,source,todoist_task
  2026-12-16,13:00,13:25,-08:00,Job A,Grant writing,Budget narrative,work,25.00,yes,40.00,16.67,no,timer,
  2026-12-16,13:25,13:30,-08:00,Job A,Grant writing,Budget narrative,break,5.00,no,40.00,0.00,no,timer,
  ```

  `kind` is `work`, `break` or `break_overrun`. `source` is `timer`, `manual` or `nudge`. Minutes and amounts have two decimal places. Text that starts with `=`, `+`, `-`, `@`, a tab or a carriage return (a job, project or sub-task name, or a Todoist task) gets an apostrophe in front, so a spreadsheet never reads it as a formula. **(Drew, 2026-12-18)**
- **The user owns their data:** "Export everything" (every table as a CSV, zipped together) and "Delete all my data" (local data and the iCloud zone, after confirmation). **(call)**

### 5.8 Calendar feeds (Drew: feed links as reference points, with the behavior below)
- The user adds one or more **iCalendar feed links** (https or webcal) from any provider.
- **Each feed is set to Work, Reference or Hidden.** Work feeds can nudge. Reference feeds show up but never nudge. Hidden feeds don't show. Individual events can be dismissed. **(call)**
- **Every visible event appears on the day timeline** next to tracked time. **(Drew)**
- **Linking events to jobs:** link a whole feed to a job in Settings; or, from the day timeline, link one event or every event with the same title; or answer a nudge with "Always use [job] for events named '[title]'." Title rules are exact matches, apply across all Work feeds, and can be edited in Settings. **(call)**
- **A nudge when a linked event starts (Drew):** "[Event]: switch to [Job]?" with **Switch** and **Not now** buttons. Only events on Work feeds that are linked to a job nudge. All-day events never nudge. **(call: all-day events)**
- **Switching from a nudge pauses Pomodoro until the event's scheduled end,** so no break chime goes off in the middle of a meeting. If no timer is running, **Switch** starts one. When the event ends, a second nudge offers to go back to what was running before (same job and sub-task, with Pomodoro resuming), or to stop if nothing was. **(call)**
- **Never logs time on its own. (Drew)**
- **Fetching:** directly from the device to the feed host, when the app launches or comes to the foreground, and periodically in the background. Parsed events are cached locally. The list of feeds (with the links encrypted) syncs through iCloud, and each iPhone and Mac fetches feeds on its own. The Watch doesn't fetch; it gets nudges through the iPhone's notification mirroring. **(call)**
- **Parsing** must handle recurring events (RRULE, EXDATE and RECURRENCE-ID overrides), all-day events, and time zones (TZID and VTIMEZONE). The builder picks a parser with an AGPL-compatible license, or writes one with tests.

### 5.9 Todoist (later phase; Drew chose options 1 and an optional 2)
- **Connecting:** the user pastes their **personal API token** (in Todoist: Settings → Integrations → Developer). Store it in the Keychain, synced through iCloud Keychain. Todoist's sign-in flow (OAuth) requires a client secret that an open-source app can't keep hidden, and a server to exchange tokens would contradict "no server."
- **Tracking against a task (Drew):** search or browse Todoist tasks and pick one. It becomes a sub-task linked to that Todoist task, so Siri can switch to it by name.
- **Writing time back (Drew: optional, off by default):** at the end of each session, add one comment to each Todoist task that was worked on, for example "Tracked 1h 25m on Dec 16 (Job A) — TimeRunner." **(call: once per session)**
- **Don't mirror Todoist projects as jobs (Drew).**
- Use Todoist's current unified API (v1). The builder checks the endpoints against Todoist's documentation.

### 5.10 What each device does (Drew agreed)
- **Watch:** start, switch and stop; see the job, sub-task and Pomodoro phase; feel a haptic at each chime; use Keep going and Back buttons; a complication and a Smart Stack widget; today's history, read-only. It works without the iPhone nearby (it has its own local database and syncs when it can), and it talks directly to the iPhone (through WatchConnectivity) for instant updates when the iPhone is nearby.
- **iPhone:** everything: jobs and rates, the timer, the Live Activity, widgets, Control Center, the Action button, editing, reports, export, calendar feeds, Todoist, settings and the tip jar.
- **Mac:** the menu bar timer, the break and walk-away logic that responds to activity, the global shortcut, and a full window for editing, reports, export, settings and the tip jar.

### 5.11 Tip jar (Drew)
- Three consumable in-app purchases (suggested: $1.99, $4.99 and $9.99) that unlock nothing and show a thank-you message. Available on iPhone and Mac. **(call: the amounts)**
- This requires the Paid Apps agreement, plus banking and tax setup in App Store Connect. Consider enrolling in the App Store Small Business Program, which has a lower commission.

### 5.12 Other defaults (calls)
- **No iCloud account:** the app works fully on the device with sync turned off, and shows a note explaining why.
- **Switching iCloud accounts:** never merge two people's data. Keep the previous account's data out of the new account, and ask the user what to do with it.
- **First run:** create a first job and rate, choose whether Pomodoro is on, and see the Siri phrases to try.
- **Accessibility:** VoiceOver labels, Dynamic Type, and sufficient contrast throughout.

## 6. Architecture (approach B)

### Repository layout
One Xcode project plus local Swift packages:
- **`Core`:** pure Swift, with no UI frameworks. It holds the models, time math, the Pomodoro and break engine, the walk-away rules, the pay rules with rate history, the sync conflict rules, the CSV writer and the summary builder. Everything in it can be unit-tested with an injected clock.
- **`Store`:** SQLite storage, migrations, the shared App Group container (so widgets and intents read the same database), the CKSyncEngine integration (private database, custom zone), and the edit history.
  - SQLite layer: evaluate Point-Free's **SQLiteData** first (MIT license; SQLite built on GRDB, with CloudKit sync built on CKSyncEngine). Adopt it only if its CloudKit sync supports watchOS and lets us apply our own conflict rules. Otherwise, use **GRDB** directly with our own CKSyncEngine code.
- **`Integrations`:** calendar feed fetching and parsing, and the Todoist client.
- **`AppIntentsKit`:** the intents, the entities and the App Shortcuts provider, shared by the apps and their extensions.
- **Targets:** the iOS app, the watchOS app, the macOS app, and extensions for iOS widgets, the Live Activity and controls; watchOS widgets and complications; and macOS widgets and controls.

### Timer engine
A deterministic function that takes the session plan, the recorded user actions and activity signals, and the current time, and returns the current phase and the stretches so far. Nothing that counts is ever stored.

### Sync rules (in `Core`, with unit tests)
- **One running timer:** if two devices start timers while offline, the later start wins. The earlier timer ends at the moment the later one started, and both stretches are flagged **needs review**.
- **The same stretch edited on two devices:** the last edit wins, field by field. The losing values stay in the edit history and can be restored. Job, project, sub-task, work or break, rate, hand-set flag, paid flag and start time win together as one set. If the merged end is then not after the start, the later device's version of that set and its end win together and the stretch is flagged **needs review**. **(Drew, 2026-12-17)**
- **Neighboring stretches edited on two devices:** if the merged result overlaps (each edit was valid on its own device, but together they bill the same time twice), both stretches are flagged **needs review** and nothing is trimmed. **(Drew, 2026-12-18)** (built in phase 3, as part of the merge)
- **Delete versus edit:** the delete wins. The deleted stretch stays in the history and can be restored.
- **Timing:** push timer actions (start, switch, break, stop) immediately, and batch everything else.

### Watch link
WatchConnectivity passes timer state between the Watch and the iPhone instantly when they're near each other. iCloud remains the source of truth. Every action and stretch gets an ID on the device where it happened, so the same change arriving through WatchConnectivity and through iCloud merges cleanly instead of being duplicated.

### Secrets
The Todoist token goes in the Keychain (synchronizable). Calendar feed links go in CloudKit encrypted fields (or the Keychain). Neither is ever logged.

### Testing
- Write tests first for `Core`, using Swift Testing.
- Write the sync conflict scenarios as tests with two simulated devices.
- Add UI tests only where they're cheap.
- Keep a manual QA checklist for each device: Siri phrases (including the Watch opt-in path), chimes and the one-alert rule, Live Activity buttons, going from offline to online, iCloud account changes, and Mac activity sensing in the sandbox.

## 7. Build order
Each phase ends with something Drew can use or test.

0. **Setup (Drew, on the Apple Developer site and in App Store Connect):** register the app ID and the iCloud container, and create the App Store Connect record. Creating the record reserves the name and confirms that Apple accepts "TimeRunner: Pomodoro & Pay." Create the public GitHub repository.
1. **Core engine** (package and tests): models, the Pomodoro, break and walk-away rules, pay rules with rate history, conflict rules, and CSV.
2. **iPhone and Mac, on the device only:** jobs, projects, sub-tasks, the timer, Pomodoro with activity-aware breaks on the Mac, timesheet editing, reports, CSV export, and the menu bar. Start this phase with the throwaway test of Mac activity sensing. Design the database for sync from the start (stable IDs, soft deletes, modification times), even though sync arrives in phase 3.
3. **iCloud sync** between iPhone and Mac (CKSyncEngine), including offline use and conflict handling.
4. **Hands-free:** App Intents and the 10 App Shortcuts, the Live Activity, Control Center, widgets, the Action button, the global shortcut, and making the app discoverable to Siri AI.
5. **The Watch app.**
6. **Summaries and the forgotten-timer check.**
7. **Calendar feeds.**
8. **Todoist.**
9. **Release:** the tip jar; license files (AGPL-3.0, the App Store permission and CONTRIBUTING.md); a privacy policy on the website; App Store listings and privacy labels; TestFlight; and submission.

## 8. Left to the builder
- Visual design, following current Apple platform conventions and using standard controls.
- Exact thresholds and defaults marked "configurable."
- The calendar parser and the SQLite layer, within the constraints above.
- Chime sounds and haptic patterns.
- Exact Siri phrasings within the 10 intents, and widget layouts.
- How to implement the one-alert-per-chime rule.
- The database and CloudKit record design (done carefully, because the CloudKit schema can only grow).

## 9. Open items
- **Website URL** for the privacy policy and the Ko-fi link (needed by phase 9). A GitHub Pages site (drewsiegler.github.io) would match the app's IDs.
- **Listing name check:** confirm that Apple accepts "TimeRunner: Pomodoro & Pay" when the App Store Connect record is created (phase 0). If it doesn't, Drew picks a variant; the icon and Siri name stay TimeRunner. **Done 2026-12-19:** Drew created the App Store Connect record with this name, so Apple's duplicate-name check passed. App Review can still object at submission; if it does, the variant rule above applies.

## Appendix A: App Store permission (draft, not legal advice)

To go in `LICENSE` after the AGPL-3.0 text, or in a separate `COPYING.AppStore` file referenced from the README:

> **Additional permission under GNU AGPL version 3, section 7**
>
> As an additional permission under section 7 of the GNU Affero General Public License, version 3, the copyright holders of TimeRunner grant **Andrew Siegler** (the "Official Publisher") permission to convey this program, including modified versions of it, in object code form through Apple's App Store, Mac App Store, TestFlight and their successors, under the terms those services require, even where those terms would otherwise conflict with this License, provided that the Corresponding Source of each version so conveyed is publicly available under this License.
>
> This permission is granted to the Official Publisher only and does not extend to anyone else. Anyone who conveys a copy of this program may remove this additional permission from that copy, as section 7 allows.

In `CONTRIBUTING.md`:

> By submitting a contribution, you agree that it is licensed under the GNU AGPL version 3 together with the additional permission in `LICENSE`, and you certify the Developer Certificate of Origin (https://developercertificate.org). Sign off each commit with `git commit -s`.
