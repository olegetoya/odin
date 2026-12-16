# ODIN — small UI refinement pass

Implement the four changes below in the existing Flutter ODIN app (Android and Windows where specified). Read the current project instructions and inspect the existing components first. Use the included reference PNGs and reference.html as the visual target. The references are illustrative: adapt dimensions to existing ODIN theme tokens, device constraints and accessibility settings. Do not copy unrelated UI from the references.

## 1. Redesign the Statistics + Add choice dialog

Reference: references/01-add-dialog.png.

The current `_addMenu()` in `lib/features/insights/insights.dart` invokes the shared `chooseDialogOption` dialog (two ListTiles). Replace only this choice UI with a compact centered dialog; do not change the existing repeating-task scope dialog or other uses of the shared component.

- Header: Create, with a small close X.
- Two equal, side-by-side clickable tiles: Goal and Statistic.
- Each tile has a clear accent-colored icon above the centered title (target and bar chart respectively), and one short description: "Track a target" / "Analyze your data".
- Use subtle outlines, restrained corners and ODIN's current surface, text, border and accent colors. No extra Cancel button, footer, redundant labels or separate confirmation.
- Clicking either tile opens its existing creation gallery immediately; closing the dialog returns to Statistics. Keep the existing button label + Add, prevent concurrent/double gallery opening, preserve gallery logic and pending saves.
- Maintain keyboard navigation, focus, Escape/back dismissal, semantic labels and appropriate touch targets. At exceptionally narrow sizes adapt without text clipping, using stacked tiles only when necessary.

## 2. Perfect day calendar marker

Reference: references/02-perfect-day.png.

In the month calendar date cell in `lib/features/calendar/calendar.dart` (`_cell`), replace the ordinary task-completion dot with a small flame icon for dates whose existing domain status is `DayStatus.perfect`. Do not redefine what constitutes a perfect day or infer it from a 100% task-completion percentage alone.

- Use the existing fire icon style (e.g. the existing local_fire_department_outlined symbol, or ODIN's matching flame glyph). The flame should be about the size of the current freeze snowflake, not a large badge/emoji.
- Place it in the existing 11 logical-pixel marker slot beneath the date. Preserve unchanged date layout, cell size and spacing, selection and range interactions.
- Use the effective app accent as the normal perfect-day flame color, with the existing contrasting selection ink for selected/range-endpoint cells as necessary. Keep both themes readable.
- Marker precedence: existing freeze snowflake first if frozen; otherwise perfect-day flame; otherwise retain the existing ordinary dot behavior, including future planned days. Do not show flames for future dates or dates that are not perfect.
- Preserve existing date tooltip/accessibility labels (Perfect day / Habits frozen) and update the marker whenever relevant facts change. Do not alter review, streak, or reporting logic.

## 3. Tracker name field — Android

Reference: references/03-tracker-name.png.

The name field in `lib/features/trackers/tracker_editor.dart` currently uses a floating `labelText: 'Tracker name'`, which can move above the field and get partially clipped on compact mobile editors when the keyboard opens.

- Replace the floating label with a normal in-field placeholder/hint reading "Tracker name". It is visible only while the field is empty; once any text is entered, no visible name label is shown above, inside or on the outline of the field.
- Preserve the typed value, current validation/error messages, native capitalization, focus behavior, editing/persistence, and accessible semantic field label even when the hint disappears.
- Check behavior on every tracker type, new and existing tracker forms, with keyboard open/closed, validation errors, and increased text scaling. Keep the focused input visible and allow scrolling when the form is taller than available height.
- Use the same non-floating name field presentation on Windows if it is naturally shared, without changing desktop editor geometry unnecessarily. Do not globally change floating labels for other fields.

## 4. Replace tracker type dropdown with a compact type picker

Reference: references/04-tracker-type-picker.png.

Replace only the tracker-type dropdown in the tracker creation form (currently `DropdownButtonFormField<TrackerKind>` in `tracker_editor.dart`). Keep the existing Type field/disclosure showing the selected type and a recognizable icon. Clicking opens a dedicated single-selection picker.

Presentation:
- Android: compact modal bottom sheet, safe-area aware and scrollable only when needed; Windows: centered compact dialog with the same rows.
- Title: Tracker type, with a close X or the existing equivalent dismissal affordance.
- Nine full-width clickable rows, each consisting of a clear, distinct icon, the existing type name, a very short secondary description and a checkmark for the current selection.
- Use existing theme colors; a subtle accent-tinted background for the selected row. No separate Save/Confirm button, no example text, no oversized cards, and no extra category headings.
- Separate these grouping boundaries using thin dividers: Daily habit / Weekly habit | Counter / Numeric / Rating | Duration / Time | Limit / Minimum.
- Use existing ODIN glyphs or equivalent consistent outline symbols. The following icons and short descriptions specify visual intent, not a new asset dependency.

| Type | Icon | Description |
|---|---|---|
| Daily habit | circle with checkmark | Daily completion |
| Weekly habit | calendar with checkmark | Weekly completion target |
| Counter | tally marks | Count occurrences |
| Numeric | hash / number symbol | Record a number |
| Rating | star | Rate from 1 to 10 |
| Duration | stopwatch | Track elapsed time |
| Time | clock | Record time of day |
| Limit | down arrow to horizontal line | Do not exceed N |
| Minimum | up arrow to horizontal line | Reach at least N |

- Counter and Numeric must have distinct, recognizable icons; Numeric must not be missing an icon.
- Selecting a row immediately closes the picker and updates the existing form. Dismissing it without a choice changes nothing. Indicate the currently selected type when reopening.
- Preserve all existing dynamic unit/threshold/weekly-target fields, validation, and rules for changing the type during creation. Keep compatible units when switching and use the existing fallback when the selected unit is incompatible. Do not allow changing the kind of an existing tracker if the current model intentionally prohibits it.
- Preserve all already entered form data while the picker is open or when it is dismissed, including the name. Handle keyboard dismissal and focus restoration without unexpectedly reopening the keyboard.
- Provide sufficiently large tap targets, keyboard navigation and screen-reader selection semantics.

## Scope and verification

Use current ODIN theme tokens, including the effective accent. The references use the representative dark theme and green accent, not hardcoded production colors. Preserve both light and dark themes, custom accents, adaptive card layouts, customization, existing tracker/goal/statistic creation functionality, and user data. No destructive DB migrations, domain changes, or unrelated widget redesigns.

Update/add focused regression tests:
- Add dialog options route correctly and cancel/dismiss changes nothing.
- Calendar flame appears only using the actual perfect status, does not affect date cell dimensions, and freeze marker takes precedence.
- Tracker name hint disappears as soon as text is entered and does not cause clipping/overflow with the keyboard.
- All nine picker choices are available, selection persists in the form, dismissal preserves state, unit/settings behavior remains unchanged, and the current selected option is marked.
- Check Android and Windows layouts, dark/light themes, custom accent, narrow viewports and text scaling.

Run relevant Flutter analysis and focused tests. Run visual/widget checks for all four reference patterns; distinguish actual device/platform verification from automated or static checks. Report changes and remaining limitations. Do not claim unperformed visual checks.
