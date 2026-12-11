# ODIN — Interface Unification & Simplification

## 0. Scope and baseline

This is an incremental UI stage after **Statistics & Goals** (11 December 2026). The repository's PROGRESS.md reports SQLite v14 and 164 passing tests at that stage. Treat the actual local working tree, not that number or an older screenshot, as the source of truth. Read `PROGRESS.md`, `ROADMAP.md`, `odin-spec/SPECIFICATION.md`, `odin-spec/DESIGN.md`, `odin-spec/AGENTS.md` and the relevant existing code before editing. Inspect git status and HEAD; preserve uncommitted user work. Do not reimplement already completed Statistics & Goals, earlier tracker cleanup, chart tooltip, analytics calculations, migrations or Android tracker repairs.

Use the existing English UI, Obsidian theme, accent system, components, typography, spacing, border radii, adaptive density, workspace width cap (1200 logical px), Windows native window controls, Android navigation and accessibility. No new design system. This spec supersedes earlier layout rules only where explicitly stated. All examples below are structural, not pixel-exact mockups. Do not introduce labels from the diagrams that are not specified as UI text.

## 1. Unified page header (Windows and Android)

Remove the redundant current page name from the top bar of Today, Calendar, Trackers, Statistics and Goals. Navigation already identifies the page. Do not remove the titles of actual panels, editors, dialogs or Settings. Keep the existing Android Settings action on the far right; Windows does not get another Settings action because it already exists in the sidebar. Keep the header aligned with the same workspace edges as the content, including when the window exceeds the workspace cap. On Windows the header background matches the page background, not a contrasting filled strip; use the same thin border and corner treatment as the page panels. Android retains its existing shared header behavior and fixed top actions. Do not introduce a new full-height toolbar or duplicate header actions.

Exact arrangement, left to right:

| Page | Leading area | Trailing area | Android only, far right |
|---|---|---|---|
| Today | Existing formatted date | Customize | Settings |
| Calendar | Empty flexible area | Customize | Settings |
| Trackers | Add tracker | Customize | Settings |
| Statistics | Add widget | Customize | Settings |
| Goals | Add goal | Customize | Settings |

```
Windows
[ Friday, 11 December                       Customize ]
[                                           Customize ]
[ + Add tracker                             Customize ]
[ + Add widget                              Customize ]
[ + Add goal                                Customize ]

Android
[ Friday, 11 December         Customize   Settings ]
[                             Customize   Settings ]
[ + Add tracker               Customize   Settings ]
[ + Add widget                Customize   Settings ]
[ + Add goal                  Customize   Settings ]
```

Customize is the existing page-customization icon/control, not a requirement to print the word in every compact header. Reuse its tooltip/semantics and visual style. Add actions retain existing label and recognizable plus treatment, now left aligned on both platforms. Move actions, do not duplicate them in the old rows. Move Today date into header, honoring existing Date format and local-day updates. Preserve Statistics period navigation, Calendar month navigation, tracker archive switching and other useful actions in their existing content context, not crammed into the top bar. Do not create large empty rows solely to replace removed controls. At narrow widths/large text use accessible compact or wrapped treatment, never overlap or truncate action targets. Keep the page body aligned with header; no header width derived from a single card.

## 2. One shared Customize workflow

The page-level Customize action is the consistent entry point to layout editing. Reuse existing customization controls, edit affordances, draft layout, Done and Cancel semantics instead of inventing another interaction model. Ordinary mode contains no reorder handles. Editing mode exposes only applicable actions. Done applies the draft; Cancel/Back/Escape dismisses uncommitted changes according to the existing pattern. Leaving a page must not accidentally save a draft. Preserve persistent platform-specific layouts where they already exist. Preserve the existing shared tracker order (not a new independent order for each platform).

- Today: existing page layout editor (order/size/visibility). Keep existing placements and pins. See §3 for changed default/catalog.
- Calendar: add the same page customization entry point and reuse the Today layout-editing model for its panels: Month, Day/Period overview, Tasks, Trackers. Preserve the existing default desktop paired arrangement and Android stacked arrangement. Allow applicable panel arrangement, size and visibility; Month remains reachable and visible as the date-navigation anchor. Do not turn Tasks/Trackers into a different editor or introduce permanent drag handles for individual tasks. Keep selection, range gestures, day changes, panel contents, actual data and current preview logic. Custom layouts must not reset when a date/range changes. Where panels remain paired, preserve existing height behavior. Persist the layout across launches and keep platform-specific variants; reset restores current default.
- Trackers: reorder active trackers through Customize, not through permanent drag handles. Remove the ordinary-mode handle and its reserved width; retain the tracker management menu and editing actions. During Customize, use existing reorder affordances; draft order commits on Done, restores on Cancel. No changes to tracker input, archive, history, habit values or data semantics. Do not add resizing or arbitrary hide actions to full-width tracker rows.
- Statistics: preserve existing layout editing; move General built-in panel visibility management into Customize (§6). Keep existing size choices and order. The header Add widget remains the sole Add entry point.
- Goals: keep order/customization consistent with Statistics but enforce the dedicated full-width layout (§5); do not expose ineffective half-width choices. General goal templates move into Customize (§6). Archive state must not be changed by entering or canceling Customize. No arbitrary hiding of live goals that would leave them inaccessible.

Reuse common controls/state where practical, but do not broadly refactor unrelated navigation or shared components. Any new shared customization logic must have regression tests for existing Today/Statistics behavior.

## 3. Today

- Rename the task panel to `Today's tasks` ONLY in Today. Calendar keeps `Tasks`. Add task behavior and preview counts are unchanged.
- Completely remove the Weekly planning *panel* from Today: no default/hidden placement, no Customize catalog entry, no empty placeholder, no ability to re-add it. Remove obsolete Today placement keys safely. Do not delete weekly planning records, reminders, reviews, Calendar entry points or the actual planning feature.
- `Task completion` remains a valid Today panel, available through Customize, but is no longer in the default Today layout for either platform. Fresh installs and Reset to default use Activity Board, Tasks (display title Today's tasks), Trackers; retain the existing default composition rules for remaining panels (Activity Board fills the first row; Windows Tasks and Trackers share the next row; Android stacks them). Preserve explicitly customized user layouts and existing Today pins. If a previously unmodified default can be identified reliably, update it to the new default; if provenance is ambiguous, preserve it rather than silently deleting a user's deliberate Task completion placement. Do not change Statistics Task completion or Completed tasks chart.
- Date and Customize move to the shared header as in §1.

## 4. Calendar on Android and Streak Freeze

Reduce only the unnecessary vertical blank area above and below the Month date grid on Android. Inspect `_month`, outer panel constraints and internal padding/alignment; remove the actual source of excess space, not the content. Use existing spacing tokens and a small targeted reduction. Do not shrink date cells, weekday text, icons, button hit areas, month navigation, selection/hover geometry, activity dots or snowflakes. Preserve 5/6-week month layouts, gestures and range selection, selected-day alignment, Date format and all existing calendar functions. Windows month spacing remains unchanged unless necessary for the new header alignment. Verify February, a six-week month and long date formats on Android.

Streak Freeze entry points: Today and Calendar only. Remove the direct Trackers action and its reserved layout space; no new entry point in Statistics or Goals. Keep Today access; provide a direct visible Calendar action using the existing compact Freeze control (not an extra dialog flow). Fit it into existing content controls without crowding the header in §1 or adding an unnecessarily tall panel. Both use the same state/dialog, label Streak Freeze/Frozen (existing narrow-label rules), setting visibility, scheduling, cancellation, dates, reason and behavior. Preserve Calendar protected-day markers and existing calculation semantics. Do not change the underlying freeze engine or add notification behavior. Remove redundant direct actions if they would make three competing Freeze entries on the same screen; retain existing useful calendar actions.

## 5. Trackers and Goals: full-width list and common archive switch

Final owner decision overrides all earlier two-column, width-cap, compact-grid and bottom-archive proposals.

- On the dedicated Trackers and Goals pages, use one column, every card occupying the full available workspace width on Windows and Android, regardless of item count and window size. Keep the shared workspace max 1200 logical px. Remove the dedicated TrackerCard 530 px cap, six-item threshold and multi-column branch from these pages. Goals no longer offer half-width placement in their own list. Maintain order; migrate old Goals half-width placements to full-width without losing ID/order/status. Do not change Today/Calendar compact tracker panels or the layouts of goal pins in Statistics/Today; constrain only dedicated page layouts.
- Keep existing tracker row styles, minimum height, bounded input controls and compact internal content; expanding the card must not stretch +/- controls, checkboxes, numeric fields or rings to fill the window. Keep Rating/Duration/Weekly lower controls in their agreed places and reasonable lengths, no new visual redesign. Ordinary Trackers rows have no reorder handle (see §2); in Customize handles may appear. Android Counter and Limit remain direct inline editors with main-row control at normal supported widths; do not revert the existing accessible narrow-width fallback.
- Keep Trackers `Show archived` / `Show active` as currently implemented: a toggle between the active list and the archived list, retaining existing treatment/position in the remaining controls row after Add tracker moves up. Preserve tracker archive access, history, restore if supported, and behavior. Do not replace it with an accordion at the bottom, modal, or inline combined list.
- Implement the same switch in Goals: `Show archived` replaces the current bottom archive disclosure, archived mode uses `Show active` to return, exactly like Trackers in appearance and interaction. Preserve goal result snapshot, archived reason/date, existing permitted actions and archive storage. Keep expired unarchived goals in the active view. If no archived items, show the ordinary empty state. Do not change automatic 48-hour archival, extension or maintenance behavior. Do not keep both the old bottom disclosure and the new switch.
- Align header, control strip and cards to identical workspace edges; no narrow list beneath a full-width header. Keep the archive switch usable in empty active/archived states. Use existing spacing and style; don't create another archive system.

Structural example (both pages, Windows; Android adds Settings):
```
[ + Add tracker / + Add goal                Customize ]
[                                      Show archived ]
[ Full-width card 1                                  ]
[ Full-width card 2                                  ]
[ Full-width card 3                                  ]
```

## 6. Simplify Add widget and Add goal; move General to Customize

Separate the creation of a new custom definition from managing page content. Preserve current gallery shell, adaptive sizing (desktop content-fit with height cap; Android existing full-screen presentation), existing row styles, icons, actual tracker order and expand/collapse, preset names/calculations and count labels. Reuse the same gallery component for both pages. No search bar in these galleries. Remove segmented tabs Templates/My widgets and Templates/My goals, the My widgets/My goals lists, empty states and corresponding navigation. No General section in Add gallery. Preserve search inside What to track or other editor source pickers. Do not remove tracker archives or goal archive just because the My goals gallery tab is removed.

New vertical order:
```
Add widget / Add goal                                [x]

Use a template
  Study                 Duration       3 templates  [v]
  Reading               Counter        3 templates  [v]
  Workout               Weekly habit   3 templates  [v]
  More active trackers
  ... existing archive disclosure, if applicable ...

------------------------ or ----------------------------
[ Create custom analysis / Create custom goal          ]
```

The counts above are illustrative Statistics counts; Goals uses its actual approved counts. Keep current per-tracker templates, actual counts, inline disclosure behavior, More active trackers / Show less and eligible archived sources per existing rules. No redesign of the underlying catalog. A tracker without eligible templates is not presented as an expandable empty entry. Do not change the approved 22 Statistics tracker presets or 20 total Goals template definitions. General goal templates remain available in Customize, not duplicated in Add gallery. Templates for Statistics continue to add actual widgets; Goal templates continue to open the existing form with the source and calculation selected. Keep the bottom custom creation action visually consistent with current action, using precise text `Create custom analysis` or `Create custom goal`, not generic `Create custom one`. Empty tracker catalog still shows the custom creation path; no dead-end. Only one scroll region, header close fixed, desktop dialog shrinks to content when possible.

### General in Customize

Statistics: expose the existing General built-in panels in the page customization flow, using the same show/hide/layout semantics as Today. Preserve their identity, current placements, current standard layout and real data. Do not recreate already added panels or change the five default Statistics panels. Preserve conditional availability of applicable report metrics. Built-in panel removal is a reversible visibility change, not deletion of its underlying data.

Goals: move the three existing General goal templates (`Completed tasks`, `Task completion rate`, `Perfect days`) to the customization flow. Unlike built-in Statistics panels, these are templates for independent goal definitions: selecting one opens the existing goal form for user target/dates. Do not silently create a goal with a made-up target, treat a goal as a static toggle, or duplicate General in Add gallery. Use the same template row/action style wherever possible. All created goals remain separate entities with their existing life cycle. When launched during Customize, stage additions in the draft; Done commits, Cancel must not leave an accidental goal or placement. The same applies to custom Statistics widgets and other additions from the current customization draft. If a form is canceled, do not mutate any data. Keep the existing source picker able to access supported general sources for custom creation.

### Removing a custom widget without My widgets

With no My widgets list, do not leave invisible orphan custom definitions as the normal remove behavior. Standard panel visibility remains reversible through Customize. Removing a user-created Statistics placement is a removal, with the existing Undo mechanism (5 seconds where applicable). If it has another live placement (e.g. Today pin), preserve its definition and all remaining placement-specific settings. If it has no live placement, clean up its definition when safe (Undo restores it and its placement/identity). Do not remove an underlying tracker or its history. Do not change pin/unpin rules, explicit duplicates or goal linkage. Existing hidden custom definitions from the old My widgets system: inspect them and their references; preserve valid live placements and user data, do not silently discard configurations or auto-add all hidden widgets. Retain legacy hidden definitions safely if needed for compatibility; do not recreate a hidden-library UI. Report any intentionally inaccessible legacy definitions and migration choices. For existing tracker-template Add/Added behavior, preserve stable keys and avoid duplicates; removing a sole custom placement must follow the same Undo/cleanup rules. A goal is never silently deleted by removing its Statistics/Today placement; manage its lifecycle via Goals and archive (including existing undo policy where applicable).

## 7. Set time — simultaneous dial and keyboard input

Inspect the current time entry points (`tracker_value_input.dart` `_editTime` and other call sites using the same clock picker). Replace the mode-switch flow with one shared time editor that shows the analog dial AND directly editable digital hour/minute fields at the same time. Do not set input-only entry mode and remove the dial. Do not keep a bottom keyboard/dial switch button. Retain the existing clock appearance, 24h/12h preference, locale, AM/PM if applicable, existing controls and theme. Windows keeps horizontal arrangement (digital left, dial right) where space permits; Android uses vertical arrangement (digital above dial), adapts to keyboard and narrow viewport without clipping. The keyboard is available on tap/focus; do not forcibly open the soft keyboard when the dialog opens. Avoid unnecessary explanatory chrome, new tabs or extra mode selectors.

- Two-way sync: typing valid hour/minute updates the dial; selecting/drawing a dial value updates the digital fields. Tapping the hour/minute field selects the matching dial component. Support minute precision, partial typed input, leading zeroes, midnight/noon, and existing focus/navigation conventions. Validate invalid/incomplete values; don't commit 24:xx/xx:60, reset cursor on every keystroke or silently convert invalid text. Existing time storage uses minutes from local midnight; preserve it.
- For a Time tracker, Set time/value tap opens this editor directly, removing the intermediate Edit time -> Choose time dialog. Keep Reset, Cancel and Save in this one editor; Reset preserves existing clear/Undo semantics, Cancel leaves previous value, Save persists once. No fabricated zero for missing time. For other clock picker call sites, use the same input/dial component where appropriate, preserve their existing confirm/cancel semantics and only provide Reset where the owning feature supports it. Do not change Duration or task reminder calculations, start/end constraints, next-day behavior or data model.
- Use existing dialog styling and accessible focus/keyboard interactions, support desktop keyboard and touch, keep actions available with soft keyboard visible (scroll if required). Test values 00:00, 12:00, 23:59, invalid text, cancel/reset/save and reopening persisted value.

## 8. Goal editor: clearer target direction

Replace abstract `Direction` with `Target condition` (or the existing compact label Target condition in the same form). Use clear compact choices:

- `Reach the target` — reach or exceed the specified value (inclusive >=).
- `Stay within the target` — do not exceed the specified value (inclusive <=).

Keep the same dropdown style as other settings; no large radio cards or new explanatory panel. A short existing-style contextual sentence may state the condition with actual target/unit, e.g. `Reach 300 hours or more.` / `Stay at or below 100.`. Use one-direction defaults and hide the selector where the approved goal type has only a meaningful allowed direction (e.g. streak reaching a number of days). Do not silently change existing stored direction values, goal units, validation or lifecycle. Existing upper-bound accumulation is a budget, not immediate success; deadline and maintenance semantics remain exactly as previously agreed. Use actual target labels and units (hours vs minutes, percent, counts), don't add complexity to compact templates. Both Create and Goal settings use this language consistently.

## 9. Goal card simplification (shared renderer)

Reduce information duplication on ordinary cards, including appropriate Today/Statistics goal placements and live preview. Preserve the existing theme, bar/ring option, card actions, real calculation, status and goal life cycle. Show only:

1. Goal title and existing menu.
2. Date range (or existing correct `Since ...`/fixed calendar period label for no-end goals).
3. Current value and target total, with appropriate units and direction semantics, e.g. `86h / 300h`. Put target after current value. If needed, retain explicit upper-bound/percent-used label so a full budget is not presented as achievement.
4. Existing selected progress presentation: bar with its percentage once, OR ring with percentage inside. Do not add another copy of percentage outside the ring. Bar/ring remain bounded; use available width tastefully, don't enlarge ring or number fields merely because the dedicated card spans 1200 px. Do not introduce another column of redundant statistics.
5. Status (Active, Achieved, Expired, On track, Below target and any existing valid N/A state).

Remove from ordinary card: source tracker name, source icon, redundant remaining time, remaining amount, detailed pace fields. Keep source relationship in model/settings and available in existing Expand/detail; preserve the optional pace data and calculation in Expand when enabled, not on ordinary card. Do not change goal titles chosen by user, nor remove the source selector from creation. Do not change template names or values. Do not show a second status label or new metric. Use correct no-data states, do not substitute 0 or 100% without data. Do not remove the existing meaningful percent-used treatment for At most/budget goals.

Achieved: use the existing semantic success green, independent of accent; apply to progress/value and a subtle success border plus a check icon next to `Achieved`. Do not fill the entire card green. For the default green accent and any custom green, the success border, check icon and status text must still distinguish achieved from ordinary active cards (do not rely on a difference in green hue). Preserve existing warning/error semantics for Expired/over-budget/Below target; do not use success styling merely because current value equals an upper limit before completion. Preserve archived result and appropriate archived status. Dynamic accent applies to ordinary progress. No new animations or reward/XP systems.

Example (dedicated full-width bar card):
```
[ Study 300 hours                                      ... ]
[ 11 Dec 2026 – 11 Mar 2027                                 ]
[ 86h / 300h                                          29% ]
[ ========----------------------------------------------- ]
[ Active                                                   ]
```
Ring variant places the bounded ring to the right of value/target with its percent inside, keeping title/dates/status consistent. Compact placements can adapt with wrapping, not by returning removed fields. Use existing typography and spacing; remove the vertical space of deleted rows. The last owner's decision is one full-width card per row in Goals, not narrower two-column cards.

## 10. Persistence, regression protection and non-goals

Preserve SQLite data and existing entity IDs, references, selected date/period, tracker history, calendar/task behavior, review requirements, all supported presets, goal archives/snapshots and existing layouts unless explicitly changed above. Use a narrow, versioned migration only if required. Test fresh and existing v14 copies, integrity and foreign keys, old layouts, goal placements and hidden widget references; no broad reset. Avoid modifying tracker row/value input layout apart from removing ordinary handle/reserved width, time editor and scoped dedicated-page width. The prior Android inline input fix is a contract. Statistics & Goals calculation compatibility, six visualizations, semantic chart colors, tooltip, goal archival rules and 20-template/22-tracker-template catalogs are not tasks to reimplement. Do not start Recap, Journal, sync, backup, notifications, platform integration, XP or unrelated design changes.

Implementation sequence (separate logical commits; adapt only for dependencies):
A. Shared header and Customize workflow, Today default/catalog, Calendar customization/spacing/Freeze.
B. Dedicated Trackers/Goals lists, archive switch and tracker-order draft.
C. Gallery simplification/General management and safe placement removal.
D. Time picker and compact goal condition/card renderer.
E. Integration, migrations, tests, real visual QA, builds and docs.

## 11. Acceptance checklist

Add focused automated tests for every changed behavior, not just absence of exceptions:

- Header: all five pages, expected leading/trailing order, no redundant page title, no duplicate Add/Customize, Android Settings only, date format, stable workspace bounds, text scaling, navigation. Confirm actual page and Settings still accessible.
- Customize: Done persists, Cancel restores draft across pages; date/range change doesn't reset Calendar layout; tracker reorder affects existing shared order only after Done; no ordinary-mode handles; correct full-width constraints in Goals/Trackers; no inaccessible hidden goals; default restore. Calendar keeps month and range behavior and direct data editing.
- Today: no Weekly planning panel in default, old placement or catalog; actual weekly planning still available; Task completion optional, not default, preserves deliberate placements; other Today pins unchanged; exact title Today's tasks, Calendar Tasks unchanged.
- Calendar Android: less actual top/bottom whitespace without changing date cell/hit-area geometry, 5/6 weeks, selected/range, markers and gestures. Freeze only Today/Calendar, same state, settings hide, scheduled/active/cancel, calendar protected dates.
- Dedicated lists: 1/2/5/6+ active items on desktop, no 530 cap or second column, alignment with header; old half-width goal order preserved, Today/Statistics pins unaffected. Show archived/Show active works for both lists, no bottom goal archive arrow, no record loss. Check empty states and restart.
- Add gallery: template list first, custom action after or, no General, My widgets/My goals, search or redundant tabs. Existing disclosure/counts and valid tracker templates retained. General built-ins reversible in Customize; all three general goal templates open forms with target required; draft create/cancel no unintended definitions. Removing user widget Undo, pinned counterpart, last placement cleanup and ordinary tracker data intact. Legacy hidden entries handled safely.
- Set time: direct digital editing and working analog dial in same dialog, both directions, desktop and touch, keyboard visible, invalid/partial input, Reset/Cancel/Save and persistence, no mode switch or intermediate tracker dialog. Existing task/time semantics preserved if common picker is reused.
- Goal editor and cards: appropriate target condition labels/inclusive semantics, one-direction selector suppressed where relevant, old goals unaffected. Title/date/current/target/progress/status retained; no source icon/name, remaining days/amount/pace rows; pace in Expand where enabled; bar/ring/upper-limit/no data, expired/archived/maintenance and achieved states. Distinguishable Achieved on default green, purple, Silver and custom accent. 48-hour archive, extension, maintenance and pin identities remain correct.
- Android regression: Today, Calendar, Trackers Counter +/- and direct field, Limit main row with denominator and warning, keyboard/persistence, habit checkbox/flame, Weekly bar, Duration/Rating slider, menu and narrow fallback. Preserve 44 px touch areas where already specified. Test normal 343/360/393/411 logical px, 100%/130% text, long names and large numeric values. Windows no overflow at min window, ~1448 and wide workspace capped at 1200. Do not claim physical phone checked if only emulator used.

Perform real visual QA in Windows Development and Production and Android emulator/device with actual app data on isolated QA profiles. Capture screenshots of five header arrangements, Calendar before/after, full-width lists and archived views, both galleries and General in Customize, time editor with and without keyboard, bar/ring goal cards including green success. Verify actual interactions, not static screenshots alone. Test normal and increased text scale. Compare existing tracker UI against approved design. Use actual available device/toolchain; if inaccessible, document precisely which scenarios were not verified.

Run `dart format`, `flutter analyze`, full `flutter test`. Build:
```
flutter build windows --profile -t lib/main_dev.dart
flutter build windows --release -t lib/main.dart
flutter build apk --debug --flavor development -t lib/main_dev.dart
```
Use actual current entrypoints/flavors if changed; record paths and SHA-256 (Windows compiled data/app.so as appropriate; do not distribute exe alone). Update `PROGRESS.md`, `ROADMAP.md`, `odin-spec/SPECIFICATION.md`, `odin-spec/DESIGN.md` and relevant tests/agent guardrails so obsolete layout rules cannot be restored later. Commit logical changes and push according to project workflow, preserving local work. Final report: initial HEAD, already-existing behavior preserved, actual changes/files, migrations/data integrity, tests/counts, visual QA/platforms/limitations, artifact paths/hashes, commits/push results. Do not report a step as completed if not run. Do not proceed to next stage.
