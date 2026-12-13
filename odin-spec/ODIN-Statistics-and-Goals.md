# ODIN — Statistics & Goals

## 0. Scope, baseline and source of truth

Incremental change to the existing ODIN Flutter application (Windows 11 / Android). This specification contains the requirements accumulated from the owner's message of 10 December, 22:35 (Moving average, streak flame, gallery height, Comparison, Calculate, etc.) and subsequent decisions. Do not reopen earlier stages or redesign other pages. Implement the delta, not a replacement application.

Before editing, inspect local HEAD, `git status`, uncommitted changes, `PROGRESS.md`, `ROADMAP.md`, `odin-spec/AGENTS.md`, `SPECIFICATION.md`, `DESIGN.md`, and the actual source/tests. Preserve user changes. The remote `PROGRESS.md` already describes Insights Widget Settings & Templates and Android Tracker UI (11 December; 156 passing tests reported, SQLite v12). Treat the current LOCAL working tree as authoritative. Do not assume the remote is identical to the user's build. The owner reports Combined sources already removed locally; the reviewed remote still contains `ComputedSource`, gallery and editor hooks. If absent locally, do not reimplement/remove twice; if any old combined-source features remain, finish the explicitly requested removal only. No new combined-source functionality.

Existing work to preserve: one top Add widget entry, gallery disclosure and Add–Added, 23 tracker templates before Text removal, template counts, separate Edit widget, no Advanced settings, no Key metrics, removal of Yes/No, existing tooltip interaction, Dashboard/Calendar unification, and repaired Android tracker rows. Do not add these as independent implementation projects. No new XP/progression economy, Journal tab, Recap, notifications, sync, backup or unrelated redesign. Goals replaces the obsolete Progress navigation slot; Recap is a later stage. Do not use this as an excuse to rewrite unrelated reward/database code. If an already implemented requirement is correct, leave it alone and add a focused assertion only if needed.

English UI, current Obsidian design, current accent, existing typography, density, accessibility, spacing, corner radii, adaptive workspace and header. Reuse actual current widgets, not a new design system or mock-up-specific dimensions/colors. Reference images in `references/stat-goals-*.png` are schematic examples of the DELTA, not pixel-perfect screenshots or source-of-truth values. Existing agreed interface takes precedence except for explicit changes below.

## 1. Statistics: navigation and gallery

- Rename user-visible Insights to **Statistics** everywhere, including navigation, title, empty state, relevant actions, descriptions and user-facing settings. Preserve IDs, routes or aliases, saved layouts and data where possible; do not rename internal symbols indiscriminately. The existing general `Statistics` model need not be renamed. Preserve the existing default dashboard (Task completion, Habit adherence, Perfect days, Completed tasks chart, Habit performance), including its actual chart. A standalone redundant Completed tasks *numeric KPI* was removed in the earlier stage; do not confuse it with the useful chart or remove that chart.
- Add widget opens the tracker template gallery. Create from scratch is a horizontal outlined action that opens New widget. Create confirms a new widget and Save changes confirms Edit widget.
- Preserve template disclosure, counts, Add/Added reversibility, Customize draft and Done/Cancel, archived trackers, preset identities, pins and platform layouts.
- Windows gallery: replace fixed 85% screen height with content-driven height capped to usable dialog/viewport height, with ordinary window insets. Compact if collapsed, expands on disclosure only as necessary; scroll when capped. No blank area merely because the window grows. Header/close remain available, preserve scrolling behavior and row geometry. Do not force the desktop dialog to be full-height; keep current Android fullscreen/modal presentation where appropriate and check keyboard / increased text. Reuse the same height policy for Goals gallery.

## 2. Remove only the agreed obsolete functionality

- Remove Text tracker as a product type: creation/edit UI, renderer, model kind, text-specific analytics/presets, fixtures, tests/docs and dependent routes. Remove Journal and History table visualizations completely. Do not implement a separate journal now. Do not remove ordinary text fields (task title, notes, review free text, optional goal names, etc.). Ordinary historical tracker records and ability to inspect/edit them through existing Calendar or tracker history mechanisms remain. Do not remove stored history of surviving trackers.
- Remove Calendar heatmap from the analytics constructor, gallery and renderer. Activity Board remains and is the only heatmap-style visualization. Do not remove the actual Calendar page or its date cells/markers, or the standard Today Activity Board.
- Combined sources: remove any remaining user-facing Create/Edit/Remove combined source, computed source groups, model/calculation/storage branches, presets and dependencies, only if still present in local code. Owner says already removed; skip finished parts. Independent additional chart series and Comparison are different features and MUST remain. Yes/No already removed; verify no regressions, never reintroduce it. Advanced settings and Key metrics already removed; no repeat tasks.
- Migrate incompatible saved definitions/placements safely. Prefer mapping existing heatmap to Activity Board of same source/period when compatible, and cumulative chart to Line chart + Running total; preserve original ID, title, grouping, period, placement and pin where sensible. Removed History/Journal/Text/computed-only definitions cannot be recreated as arbitrary analytics: remove their incompatible placements/definitions with documented migration, without touching unrelated source records. For removed Text tracker rows and dependent records use targeted cleanup with integrity checks; retain a pre-migration backup for QA. Do not drop entire databases or silently destroy other user's data. For a valid multi-row Comparison affected by removal, keep compatible rows and preserve ID if at least one valid source remains; otherwise remove incompatible definition. Never leave dangling references. Handle all saved layouts including hidden definitions and Today pins. Preserve old layout identifiers and version migration idempotence. No forced reset.

## 3. New widget: stable editor structure

What to track includes compatible user trackers and labels archived trackers. Built-in sources remain valid in existing definitions. Title is the first setting (`Widget title (optional)`); auto-generated title if blank, never overwrite a custom one. Then `What to track`, then `Display as`, followed by applicable period/grouping/calculation/settings. Preserve existing split editor Windows (form left, actual live preview right), Android preview above form and fixed actions. Reuse current source picker, schematic visualization tiles and real preview renderer. The six tiles always remain in the same order, dimensions and grid footprint at a given width. Incompatible tiles are muted/disabled, not removed; accessible reason via tooltip/semantics. Changing source does not rearrange the visualization grid; keep selected view if compatible. If incompatible, fall back to Single value and valid default measure, indicate clearly without an extra dialog. Changing visualization does not reset compatible source. Disabled tile cannot be selected by keyboard or tap. At usual Windows width 3×2; Android 2 or 3 columns based on actual room, but no source-dependent relayout. Do not substitute bare icons for existing miniatures.

Six choices (in this order): Single value, Line chart, Bar chart, Distribution, Period comparison, Activity Board. Running total is a mode of Line chart, not a seventh tile. Goal progress is no longer an analysis type selectable in this editor; goals have a separate creation route.

### 3.1 Tracker × visualization compatibility (approved)

| Tracker | Single value | Line chart | Bar chart | Distribution | Period comparison | Activity Board |
| --- | --- | --- | --- | --- | --- | --- |
| Daily habit | yes | no | no | no | yes | yes |
| Weekly habit | yes | no | no | no | yes | yes |
| Duration | yes | yes | yes | yes | yes | yes |
| Counter | yes | yes | yes | yes | yes | yes |
| Numeric | yes | yes | yes | yes | yes | yes |
| Rating | yes | yes | yes | yes | yes | yes |
| Time | yes | yes | no | no | no | no |
| Limit | yes | yes | yes | yes | yes | yes |

General sources: preserve existing meaningful non-tracker compatibility and existing standard panels; do not regress built-in Completed tasks chart or Task completion. In particular Completed tasks and task completion rate retain applicable chart and board behavior; preserve current general metric/Comparison calculations. No arbitrary new general source or unapproved chart. One shared compatibility policy used in editor, gallery, stored definitions, validation, snapshots and renderer. Archived surviving tracker sources remain inspectable; their historical data is not treated as live new data.

### 3.2 Calculate: source × view × effective Group by

Do not show controls that cannot change the result. Use the effective grouping resolved by the chart's current range and width, including Auto, not merely the literal selected enum. Group by precedes Calculate in the editor for charts. Changing grouping/period updates the live preview and valid Calculate options. Remember a valid previously selected coarse aggregate while Day temporarily suppresses the control; restore when applicable. If incompatible, select a documented meaningful default. Never silently show a measure label that doesn't match the data. Preserve existing independent period/placement overrides, Use page period, archived data and current valid manual widget behavior. No rolling date windows for goals (unrelated to the existing chart Moving average).

Single value allowed measures:

| Source | Calculate choices |
| --- | --- |
| Daily | Completion rate; Total completions; Current streak; Best streak |
| Weekly | Completion rate; Total completions (individual marks); Weekly goals met; Current streak; Best streak |
| Duration | Total; Average; Minimum; Maximum; Last recorded value; Number of records |
| Counter | Total; Average; Minimum; Maximum; Last recorded value; Number of records |
| Numeric | Average; Minimum; Maximum; Last recorded value; Number of records |
| Rating | Average; Minimum; Maximum; Last recorded value; Number of records |
| Time | Average time; Last recorded time |
| Limit | Total; Average; Minimum; Maximum; Last recorded value; Within limit; Limit violations; Current streak; Best streak |

For fixed Single value templates, preserve their fixed calculation in Edit widget. In manual Single value settings the allowed measure can be changed. Use explicit units and short meaningful explanation; no placeholder zero for missing data. Total completions for Weekly != Weekly goals met. Current streak looks back over necessary full history through min(period end, today), not cut off by period start; preserve as-of labels and existing Freeze semantics. Best streak for Limit is the longest compliant sequence in effective historical range using the same daily compliance rules as current streak; implement if missing. Current day without entry does not prematurely break a current streak. Missing completed past day or missing applicable limit breaks a Limit streak. Explicit 0 and equality are compliant; Freeze applies to habits, not Limit. Do not invent data for a future period. Time average remains circular. No Number of records for Time or Limit in the new selection (existing custom definitions using a removed but still mathematically valid calculation need explicit migration/disclosure, not silent semantic change; retain a read-only legacy value if needed until edited or deliberately remove with clear note).

Line/Bar allowed measures when effective Group by = Week, Month, Year:

| Source | Measures |
| --- | --- |
| Duration | Total, Average, Minimum, Maximum |
| Counter | Total, Average, Minimum, Maximum |
| Numeric | Average, Minimum, Maximum, Last recorded value |
| Rating | Average, Minimum, Maximum |
| Time (Line only) | Average time, Last recorded time |
| Limit | Total, Average, Minimum, Maximum |

For effective Day display recorded value directly; hide Calculate for ALL supported tracker trends, including Auto resolved to Day. Missing days stay missing; do not inject 0. No Count/streak/violation/etc. in chart Calculate. For Distribution and Activity Board there is no Calculate dropdown. Keep existing meaningful bin counts/scale and board interaction; fixed Rating value scale 1–10. For general chart measures follow existing semantics; if fixed, no dropdown. Preserve ability to browse full ranges using current board paging.

Running total: offer `Running total` toggle in Line chart only for additive Duration, Counter and Limit (and existing additive Completed tasks where appropriate). Enabled mode sums actual recorded values from effective period start cumulatively, independent of normal chart aggregate. Fixed total, hide Calculate; preserve units, missing vs explicit zero, and previously selected non-cumulative measure when toggling off. Existing cumulative charts migrate losslessly. Do not add a separate template. Suppress incompatible moving average/limit overlays while cumulative mode is enabled, preserving dormant preferences. Retain separate compatible additional series if both are additive; cumulative calculation must match them.

### 3.3 Period comparison

One stable `What to track` control at the same location as ordinary analysis. When Display as = Period comparison, the same control becomes multi-select (e.g. Study +2 more), opening the same source picker structure with checkboxes and confirmation. No separate large source section, no Add comparison metric / Add another statistic button. Preselect prior source when switching in, add/remove multiple valid trackers in one picker, preserve order, reject empty set, allow primary replacement. Time unavailable as approved. Per-source Calculate rows below Display as; each shows source/icon, applicable measure and its unit. Compare current and previous comparable elapsed periods; preserve existing comparison semantics and relative-change switch when meaningful. Avoid comparing incompatible units as a single total, and do not introduce computed sources. For current/best streak only enable a comparison if both period anchors and the measure semantics are correctly supported; otherwise exclude that measure from Comparison, still support Single value. On switching out in creation, use first selected source (if compatible), preserve other selected sources in in-memory draft if practical; no accidental data deletion. Existing Comparison settings can change its source set/calculations, exception to fixed primary source. Create vs Edit widget distinction remains: ordinary edit does not change fundamental source/view, only applicable params; Running total is a Line mode; additional series remain supported. Existing old goal widgets move to Goals (see below), not edited by New widget.

## 4. Statistics templates — existing catalogue minus Text

Do not recreate the existing 23-presets implementation. After removing Journal/Text, 22 tracker-preset variants remain. Confirm the current template count comes from actual catalog and matches the existing UI. Preserve order/stable keys/canonical Add/Added. No new General preset reorganization.

| Tracker | Templates |
| --- | --- |
| Daily habit | Completion rate; Total completions; Current streak |
| Weekly habit | Completion rate; Total completions; Current streak |
| Duration | Total duration; Duration over time (Bar); Average duration |
| Counter | Total count; Count over time (Bar); Average count |
| Numeric | Value over time (Line); Last recorded value; Average value |
| Rating | Rating over time (Line); Average rating |
| Time | Time over time (Line); Average time |
| Limit | Value over time (Line with historical limit enabled); Within limit; Current streak |

Templates are shortcuts, not the limit of New widget. Do not remove Last recorded value from Statistics; it is only excluded from Goals.

## 5. Chart semantic styles and streak flame

- Fix color collision (in Silver the current Moving average line blends into the main chart, and in Limit its color changes with extra series). Style by semantic role, not series index: primary recorded data = current accent solid; historical limit = neutral gray short-dashed; Moving average = amber/orange long-dashed, with a contrast-safe alternate (e.g. cyan) if active accent/other series collides. Additional independent series choose distinguishable solid colors. Resolve against actual theme/custom HEX and each other, not only named accent; use dash pattern and legend/tooltip markers as redundant cues. Keep historical threshold style independent of whether another overlay exists. Same styles for ordinary graph, Limit, Today pins and the editor preview. Preserve existing chart interaction and data values.
- Limit raw Day displays historical limit for each date, including version changes. For Week/Month/Year Average, average corresponding historical limits on exactly comparable recorded days, not a static current limit. No daily threshold against weekly/monthly Total or unrelated aggregations; suppress incompatible overlay, preserve stored toggle. Keep existing N/A behavior.
- Current streak statistic cards (Daily, Weekly, Limit; Best streak where offered) reuse actual existing animated flame component; about 28–32 logical px or appropriate existing large token, not new emoji/icon. Keep Dynamic/Classic and Reduced motion semantics, accent style, days/weeks label and historical date label; no new animation system. Reuse on streak goals if appropriate without repeatedly animating on every refresh.
- Existing `DataChart` hover/tap overhaul is already implemented: do not rewrite. Verify no initial fallback selection, no old footer/arrows, no change to height, tooltip near pointer with date and all visible series/units, no tooltip hit test, marker/tooltip clear on mouse exit and data change. On Android touch selection/drag and vertical page scroll remain correct. This is regression acceptance, not a second feature request.

## 6. Goals: standalone feature and shared design

- Separate main navigation tab **Goals**, replacing obsolete Progress slot at this stage: Today / Calendar / Trackers / Statistics / Goals. No Recap implementation now. Keep Windows sidebar geometry, Android bottom navigation usable at existing sizes; don't globally redesign nav. No XP, levels, rewards or obligations tied to goals.
- Goals shares the workspace and top controls with Statistics. Each goal has its own dates and appears in a full-width list. Customize orders active cards with arrows or the vertical grip and saves the order per platform. Show archived reveals archived goals below the active list.
- Add goal opens the same template gallery with compatible tracker templates and Create from scratch. What to track offers Search trackers and labels compatible archived trackers. Standard goal templates are available through Add standard panel in Customize and preselect the built-in source.
- Template click opens the same Create goal editor with source/calculation preselected and no invented target/schedule. User supplies target and dates, optionally title/direction/display. Unlike Add widget, never create a goal merely by clicking a template. Multiple goals using same template/source are intentional and independent; no unique preset key per goal blocking this. Prevent double submit, Cancel leaves no definition or placement. My goals manages saved goal definitions/placement via same affordances; adding existing goal never creates a clone. Provide Archive access on Goals page (e.g. existing disclosure style, not new nav or mandatory tabs); archived results visible read-only and not in active layout. Prefer reuse of current menu/customize components.
- Editor visual parity: same layout, control styling, previews, modal sizing, keyboard and actions as New widget. Title first, What to track, applicable goal Calculate (preselected for template), direction and Target with unit, start date, optional end date, only when applicable fixed maintenance period, Display as (Progress bar / Progress ring), optional Pin to Today. Custom goal is the same form with source/measure selectable. Do not design separate bespoke forms for each template, new floating-window UX, or new charts. Edit goal use same framework and applicable controls; Extend deadline edits end date without replacing the goal. Preserve edits, history and identity. Preview uses actual facts, not mock data.
- A goal is a persisted entity independent of a display placement. Its source is an existing tracker or supported general statistic. No manual progress, external target sources, subgoals, rewards or goal reminders in this stage. Multiple goals may use same tracker simultaneously. Pin to Today adds a placement of the same goal. Unpin from Today removes its placement. Automatic archival keeps the pin and freezes the result. Manual archival lets the user keep or remove the pin. Permanent deletion cleans up the goal and its placements. Deleting a tracker retains self-contained archived results and removes dependent active goals.

## 7. Goal templates and calculations (approved compact catalog)

20 templates total: 3 General and 17 tracker-template variants. They specify how to measure, not actual targets. All measures below also available to New goal as supported source/measure combinations. No Last recorded value in Goals, no Numeric target value, no Time goals yet. Numeric only Average value. Existing ordinary Statistics remain unchanged.

| Source | Templates | Meaning / units |
| --- | --- | --- |
| General | Completed tasks | Actual completed task instances; count |
| General | Task completion rate | Weighted actual/planned tasks over eligible dates; % |
| General | Perfect days | Actual perfect days; count |
| Daily habit | Total completions | Actual marked days; count |
| Daily habit | Completion rate | Eligible daily habit obligations met, existing freeze-aware denominator; % |
| Daily habit | Streak | Consecutive successful days; days |
| Weekly habit | Total completions | Individual marks, not successful weeks; count |
| Weekly habit | Weekly goals met | Weeks with actual weekly target reached; weeks |
| Weekly habit | Completion rate | Proportion of eligible weekly goals met; % |
| Weekly habit | Streak | Consecutive successful weeks; weeks |
| Duration | Total duration | Sum of durations; hours/minutes input, convert to existing minute storage |
| Duration | Average duration | Average recorded duration (not automatically per all calendar days); hours/minutes |
| Counter | Total count | Sum of recorded counts; count |
| Counter | Average count | Average recorded daily counts; count |
| Numeric | Average value | Mean recorded measurements; tracker unit |
| Rating | Average rating | Mean recorded ratings; 1–10 |
| Limit | Total consumption | Sum of recorded values; tracker unit |
| Limit | Average consumption | Mean recorded values; tracker unit |
| Limit | Within limit | % of recorded days with applicable historical limit and value ≤ limit |
| Limit | Within-limit streak | Consecutive days with recorded value ≤ historical limit; days |

For streak goal track contiguous success within the goal's own eligible time interval (not pre-start progress); use existing habit rules/Freeze without manufacturing completions, and Limit rules from §3.2. Respect week boundaries/eligible partial weeks as existing engine does; weekly goal success only when target actually reached. The same existing mark is never double counted. Explain current versus longest achieved streak as needed: one-off goal is achieved once a qualifying sequence reaches target, not lost just because a later day breaks the current streak; evaluate candidate against corrected history until archive. For percentages use existing Statistics units internally consistently, UI 0–100%. Missing is N/A, not 0 or success. Explicit zero counts where recorded. Average uses recorded values as existing analytics do; disclose that in editor (no filling unrecorded days with zeros). Finite rate denominators exclude future dates, preserve existing Freeze eligibility and no-plan exclusions; N/A if no applicable data. Limit denominator uses actual recorded dates with known applicable limits, equality/zero valid, missing not successful; for streak a missing past day breaks. Keep actual source history semantics; no goal-driven changes to trackers or Perfect day.

Validation: finite values only, valid unit/precision/range (e.g. integral positive count or streak target, 0–100% where appropriate, 1–10 rating; valid numeric unit incl. signed measurements if supported). Reject invalid date range; end optional, inclusive local calendar date, not UTC midnight. Future start = Upcoming, no progress before start. Allow same-day finite period when meaningful. Duration conversion consistent, don't round before calculation. For totals and averages direction At least / At most when meaningful. Default At least for accumulation/streak/completion; At most for Limit consumption; Within limit and completion-rate/streak target normally At least. Do not expose directions that have no useful interpretation (e.g. achieve at most N days of a streak). No new time-of-day goal, range/threshold mode for Numeric, or arbitrary formula builder. Existing saved Numeric-latest goals: do not convert to Average invisibly; preserve historical/legacy view read-only or archive explicitly with clear migration reason; do not offer Last recorded value in new editor.

## 8. Goal lifecycle and date semantics

Supported categories: Accumulation, Average, Consistency, Streak. Determine behavior by selected measure/direction/term, not by how it is rendered. Date logic local, deterministic/testable with injected clock, idempotent on startup/resume/data change/date change; no dependence on background network service. Future notifications are out of scope but persist dates/status transitions for later use.

- One-off accumulation At least and streak goals may complete early when actual data proves target reached. One-off goal without deadline can also achieve, then archive normally. On reaching target mark **Achieved**, preserve achievement date/time and result, show on Goals for **72 hours**, then automatically archive. No blocking celebration, XP, notification or immediate disappearance. If application closed, evaluate due transitions on next open. Use actual goal date when reconstructing a late evaluation where feasible; do not restart archive timer on every refresh.
- Finite Average, Consistency, or upper-limit total (At most) must remain active through end date; never mark achieved just because early average/rate is favorable or total is initially 0. Show On track / Below target or budget used while running, finalize after inclusive last day: Achieved if valid final value meets target, else Expired (including missing/no eligible data, explicitly N/A). An upper-bound goal's filled bar is consumption, not achievement. Do not prematurely archive on a temporary violation either; allow source edits while period open.
- When finite goal ends without reaching target: **Expired** stays in active Goals view with final measured value (or N/A), no further progress from dates beyond end. Owner can Extend deadline (new end date after old one, preserve start/ID/progress/history, recompute from original start to new end) or manually Archive. No automatic deletion. Expired remains until action. Past-data corrections may update result before archival; archived snapshot is immutable to subsequent source changes. Never turn a missing entry into success. If early Achieved data is corrected during the 72-hour grace period, recompute and return to Active/Expired if achievement no longer valid; archive only valid achieved results. Keep archived result/status/date and relevant target/units/source display title. No automatic reopening of archived goals.
- Ongoing maintenance (no end date for Average/Consistency): remains active indefinitely, uses fixed calendar period (Week/Month; weekly habit by calendar weeks or months with existing eligibility), not rolling last N days. Start date respected in first partial period, no automatic end/archival even when favorable. Show On track / Below target (N/A when no applicable observations); evaluate current fixed period, reset period boundaries naturally. Do not add sophisticated rolling-window UI. Default Month, user may choose Week where meaningful. A no-end upper-bound total is likewise a recurring fixed calendar budget (not one-off achieved at zero); show budget used per current period, never auto-archive. This is a concrete implementation choice for otherwise ambiguous no-end At most. If a finite goal is extended, its original start remains unchanged.
- Goal data persistence: archive state and immutable final snapshot, achievedAt, actual start/end, mode/measure, target/direction, period when applicable, source reference, display properties, layout/pins, final status/result; use existing persistence conventions and targeted versioning. Do not store mutable progress as independent manual truth; calculate from facts for active goals. Store enough evidence to show archived result even if source later disappears. Handle no-end, future dates, clock/date transitions, edited past entries, source archive, migrations. No daily jobs or notifications are required for archival; reconcile on launch/resume/refresh and when clock reaches boundary while app running. Migration preserves goal IDs.

## 9. Goal cards

Cards show title, dates, actual value and target, progress and status. Bars fill the inner width. Rings use the trailing edge of the value row and adapt to the available space. Achieved includes the recorded date in the workspace format. Budget progress retains its used label and semantic warning color. Missing data displays N/A and archived cards use the stored snapshot.

## 10. Data migration, scope protection and acceptance

Migrate existing `WidgetView.goal` definitions in the existing analytics storage into standalone goal records exactly once (or reuse underlying persistent identity with typed goal model). Preserve source, target, units, direction, date range, title, ring/bar, IDs and valid Today pins. All valid legacy goals become visible on Goals. Remove legacy goal placements in Statistics while retaining the records. Unsupported legacy goal measure/source: preserve result read-only/archive with explicit reason rather than reinterpret; for explicitly deleted Text/computed dependencies apply targeted cleanup. Record migration policy and counts. Update data integrity tests and serialization; do not expose deprecated choices in new UI. Preserve all unrelated data, tracker identity, dates and settings. Use storage schema version only if necessary; use old db fixture and clean db; verify SQLite integrity and restart.

Android Tracker UI was fixed in a separate stage. Do NOT change repaired shared rows/card layout as part of Statistics or Goals. Regression check: Counter/Limit direct field and +/- on Today, Calendar, Trackers at supported normal widths; Limit current/denominator inline; existing fixed accessibility targets, fallback direct input for extreme width/increased text, preserve menu/handle, Duration/Rating/Weekly/habit flame and checkbox behavior. No popup for normal Counter/Limit. If an actual regression is reproduced, narrowly fix in separate commit, not redesign. Respect existing Android keyboard/scroll and Windows layout. Do not change general Today/Calendar/Trackers except required source removal and regression repair.

### Implementation sequence

A. Audit current local source, git diff, existing tests and data. Identify already-completed changes; keep them. Reproduce reported outstanding issues. Document baseline and local/remote discrepancies briefly.
B. Targeted Text/Journal/History/heatmap/remaining computed cleanup, migrations, shared compatibility and Calculate, Running total, template preservation. Separate commit.
C. Statistics rename, editor/Comparison/gallery height, semantic chart colors, streak flame. Separate commit; regression test before moving on.
D. Goals entity, lifecycle, evaluation, migration, catalog and editor/gallery/page using shared components. Separate logical commits (model/tests, UI, integration). Avoid duplicate UI code when existing components can be reused without unrelated refactor.
E. Integrated acceptance, builds and documentation. Do not start unrelated work. If locally already correct, mark verified, no gratuitous diff.

### Minimum automated tests / manual acceptance

- Six tiles fixed order and geometry across all eight tracker kinds, disabled choices inaccessible, valid fallback, source/view independence, title first. Exactly 22 tracker templates after Text removal. Existing General templates and default panels including Completed tasks chart preserved. No Text/Journal/History table/Calendar heatmap/Combined sources exposed. Existing Yes/No removal stays intact. No Advanced settings/Key metrics resurrection.
- Each allowed Single value and trend measure and forbidden ones; group by Day/Auto→Day hides Calculate, coarse grouping restores aggregate, real snapshot changes. Missing/zero, units, circular average time, weekly marks vs weeks, Limit historic threshold and streak boundaries incl. best streak, Rating scale. Running total toggle and old cumulative migration preserve result/IDs. Board paging and old heatmap migration. Comparison uses one What to track picker, set replacement and per-row measures, no duplicate section; settings restrictions, independent periods, stable pins. Existing tooltip behavior stable, semantic series colors distinct in green/purple/silver/custom (including accent close to amber/cyan); flame reuses component and reduced motion.
- Gallery height content-driven on Windows, opens compact, expands when list disclosure, scrolls at cap, archived tracker access, template counts and Add–Added and Customize cancel unchanged. Goals gallery same visual grammar, 20 correct templates, Time excluded, custom creation and template route prefill, no target guessed, invalid input/cancel no persistence, duplicate source allowed, no manual progress. Goal and analysis editors use same design components. Windows and Android adaptive screens, card order/size independence, Add goal top action/customize and archive access.
- Goals: actual totals/averages/rates/streaks vs target; no pre-start/future data; N/A not false success; finite average/rate/upper cap final only, additive/streak early completion, archive at 72h (not at 71h59m), restart/catch-up, corrected history during grace, expired remains, Extend deadline preserves progress and ID, manual archive, no post-end facts, immutable archived snapshot, ongoing fixed week/month rollover and no auto-archive, no-end accumulation, no-end At most budget, missing data, weekly/freeze, multiple goals one tracker, historical limits, source archive, custom goal valid measures. Pin once, removing placement doesn't delete goal, automatic archival preserves Today pins. Migrate legacy goals/definitions/placements on older DB fixture, idempotent reopen, no orphan rows, clean DB integrity.
- Run real Windows development and production plus Android emulator/physical if available. Check 1100, 1448 and wide Windows, Android 343/360/393/411 logical px at normal and 130% text; actual device POCO X4 Pro Android 13 if accessible, otherwise state not tested. Check keyboard, narrow labels, no overflow, Today/Calendar/Trackers repaired Counter & Limit, other tracker types, existing nav and layouts, no new regressions. Screenshot ordinary and edge states of Add widget, New widget (Daily disabled, Duration chart/grouping, Comparison), chart overlays Silver, Goals page/gallery/editor/archive and Android. Use isolated QA data, not destructive edits in main user profile. Do not claim a test ran if unavailable.
- `dart format` changed files, `flutter analyze`, `flutter test` full suite. Build using repository entrypoints/flavors: Windows Dev Profile `flutter build windows --profile -t lib/main_dev.dart`; Windows Prod Release `flutter build windows --release -t lib/main.dart`; Android Dev APK `flutter build apk --debug --flavor development -t lib/main_dev.dart`. If repo commands changed, use authoritative scripts. Record exact build paths/hash and commit, failures honestly. Preserve previous user data, test migrations on copies. Update `PROGRESS.md`, `ROADMAP.md`, `SPECIFICATION.md`, `DESIGN.md`, relevant AGENTS constraints and tests to reflect actual behavior; no obsolete conflicting docs. Commit logical stages, push to existing branch according to repository workflow; report actual push success/failure. Do not claim done only because code compiles. Final report: what was already present vs changed, migration outcomes, exact tests/builds and checked platforms, visual evidence, any limitations or deliberate decisions. No follow-on features.

## 11. Visual references

- `references/stat-goals-gallery.png` — side-by-side gallery relationship, compact height, one custom action, identical shell.
- `references/stat-goals-analysis.png` — title-first editor, stable six tiles, muted incompatible choices, Group by / Calculate and Comparison source picker summary.
- `references/stat-goals-page.png` — standalone Goals header, same card language, achieved/expired/ongoing, archive disclosure, no redesign of Statistics.
- `references/stat-goals-editor.png` — shared editor geometry, template preselected, target and dates, finite and ongoing examples; preview data illustrative.
- `references/stat-goals-chart.png` — semantic line styles and existing flame reuse, illustrative Silver data.

All reference values are fictitious for illustration. Exact styling follows the running application, existing DESIGN.md and theme; no fixed violet colors in production. This specification and final agreed behavior take precedence over schematic visual shortcuts.
