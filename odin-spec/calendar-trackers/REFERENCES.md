# ODIN — Calendar / Trackers visual references (revision 2)

Use this revision only; older Calendar / Trackers boards and prompts are superseded.

Read `PROMPT.md` first. The PNGs and their matching SVGs are schematic implementation references drawn from the existing Flutter components and agreed placement. They are **not screenshots or new design tokens**. Source reviewed at `e44b223379349e4ed8842d1ee1dcf7cc277d77d5`; current local code takes precedence for untouched appearance. The SVG text outside device frames is annotation only. Cards and glyphs are schematic; in particular, the existing production streak painter and exact TrackerCard details must remain unchanged, not be replaced by simplified sample artwork. Sample data is intentionally illustrative; no mock records in ODIN.

| File | Meaning |
|---|---|
| `01-calendar-android` | Month stays expanded. Default seven days from today, short selection, large range disclosure. Exact existing AddTaskButton in Tasks, no global repeating-tasks button. Actual task controls retained. |
| `02-calendar-windows` | Same Month → Tasks hierarchy inside existing Windows workspace; centered actual month grid. No separate tracker or overview panel; identical AddTaskButton in Tasks. |
| `03-trackers-date` | Existing cards unchanged, one plain date row with arrows and one trailing calendar icon; existing date picker with reset inside. |
| `04-history` | Existing dialog expanded to editable daily values, including missing dates; same existing inputs; no Calendar redirect. |
| `05-trackers-windows` | Same date control with the actual wide single-column tracker layout. |
| `06-manual-date` | Existing date dialog manual branch, fixed mask, active digit and invalid/incomplete draft states; actual OS keyboard, no custom keypad. |
| `07-repeating-task-scope` | Shared Edit/Delete repeating task dialogs; identical width, three options for future and two for today; click row directly. |

## Reuse map (repository source of truth)

- `lib/app/shell.dart`, `page_controls.dart`, `layout.dart`: current shell, header, navigation, workspace, date-routing ownership.
- `lib/features/calendar/calendar.dart`, `range_picker.dart`, `calendar_day_status.dart`: existing month grid, `RangeGestureRegion`, range picker and status. Retire Calendar-only overview/period tracker rendering, not data.
- `lib/features/tasks/task_panel.dart`, `task_dialogs.dart`, `task_series_menu.dart`: existing task row, exact AddTaskButton (44 × 44 minimum, actual CircleBorder and accent style), scope selection, individual edit/delete, series and range semantics. Remove unused global list UI only; preserve stopTaskSeries.
- `lib/features/trackers/trackers.dart`, `tracker_row.dart`, `tracker_card.dart`, `habit_line.dart`: actual cards and History entry point; no new renderer style.
- `lib/app/day_picker.dart`: existing date/calendar dialog; shared masked manual entry, opt-in latest bound and reset shortcut. `lib/app/digital_input.dart`, `lib/features/trackers/tracker_time_dialog.dart` and `lib/app/date_time.dart`: reuse fixed mask, highlighting, selection/caret mechanics and configured date format.
- `lib/features/trackers/tracker_time_control.dart`, `tracker_time_dialog.dart`, `tracker_value_input.dart`: existing value inputs/editors. Reuse them exactly as currently implemented locally.
- `lib/features/trackers/tracker.dart`, `tracker_repository.dart`, `day_conditions.dart`: historical applicability, goals, records, sessions, Undo and Freeze.
- `lib/app/obsidian.dart`, `appearance_preferences.dart`, `completion_checkbox.dart`, `sticky_disclosure.dart`: actual theme tokens, geometry and disclosure. Do not copy colors from mockup as constants.

## Small implementation decisions made to close gaps in discussion

- Reset wording: `Today + 6 days` (literal, unambiguous; not calendar week). No second standalone reset button in Trackers; `Go to today` inside existing date picker.
- Long selection: disclosure only if >7 selected dates AND >7 nonempty groups. This preserves the user's earlier request for a Show control for very large selections; after removal of Trackers, no arbitrary per-task cap. Day groups never split. This was not separately explicitly confirmed; isolated in Calendar and easy to change without redesign.
- Windows: use the same vertical flow and existing centered month grid cap, not an invented third arrangement. Phone was the design priority. History seven-date paging and existing modal, not a new calendar surface. Historical list includes applicable archived records without restoring them. Review menu moves to Month; Freeze stays available on Today. These are conservative implementation resolutions, not new product features.

- Manual input for month-name date display uses explicitly labeled numeric DD.MM.YYYY (fallback for a numeric mask); the saved display format stays unchanged. Dialog preferred content width 360 logical px; actual responsive width uses existing AlertDialog constraints and insets. No new visual system.

## Use

Place this directory at `C:\ODIN\odin-spec\calendar-trackers\`. Send Codex the complete `PROMPT.md` or tell it to read and implement that file and `REFERENCES.md`. Open PNGs for visual guidance. Keep the text requirements and actual production components authoritative. Do not reapply earlier design packs.
