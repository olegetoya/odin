# ODIN — Design system

[UX Refinement](../UX_REFINEMENT.md) defines current interaction changes and the upcoming dashboard, launch and habit designs.

## Direction

Approved visual direction: Obsidian. Strict black/graphite minimalist interface with compact data-rich dashboard, inspired by GitHub activity board and clean ChatGPT/Linear UI. English UI. No ornate RPG design, titles, constellation maps, confetti, full-screen celebrations, or unnecessary decorative effects. Contrast, clear hierarchy, fast interactions.

## Theme

Base suggestion: background #090B0D, surface #111417, raised #161B22, border #252B30, primary text #E6EDF3, secondary #8B949E. Default accent Emerald #3FB950. Derive accent shades for interactive elements, chart series and activity heat levels; preset Emerald, Sapphire, Amethyst, Crimson, Amber, Arctic, Rose, Monochrome/Silver plus custom HEX. Contrast validation, light/dark foreground selected for legibility; semantic error/warning and frozen/missing/unplanned remain distinguishable independent of accent. Color not sole semantic signal. Compact default and Comfortable mode. Text sizing and reduced motion/ambient effects controls proposed.

## Icon (approved orbit geometry)

Black rounded square, simple orbital symbol with thin accent strokes, circular center and satellite dot. Keep geometry consistent, do not redesign. `odin-logo.svg` in this bundle is a vector reproduction of the agreed interactive preview, not a platform-ready icon pack. The Flutter logo uses the effective accent and saved theme. Android 13 and later switch atomically among 16 preset launcher variants and the standard icon for Custom. Older Android versions and the native splash use the standard icon. Windows sets the runtime window and tray icons from a readable multi-size ICO. Windows taskbar and Android launcher refresh depend on the shell.

## Launch

Use second (Ambient geometry) splash variant **without stars**: centered orbital logo and spaced ODIN lettering on plain black. No artificial delay; show only during cold-start initialization, transition smoothly into Today. System-native splash may use platform-default logo until preference loads. Do not use the simple generic orbit icon from the first mockup in place of the approved geometric logo.

## Layout

Every page inherits the shell workspace. The page header and content share the available width after navigation and outer insets, up to 1200 logical pixels. The shell centers this area, including for future pages. Component-specific limits still apply inside it.

The shared header and page body align to the workspace edges. Customize sits at the leading edge, immediately after Settings on Android. Today places the formatted date at the trailing edge. Trackers, Statistics and Goals place their Add actions at the trailing edge. Calendar leaves this area empty. The frameless header shares the page background and remains visible while the page scrolls. The first panel starts half a workspace gap below it. Windows keeps Settings in the sidebar.

Today defaults to Today's tasks and Today’s trackers. Windows pairs them at equal widths and Android stacks them. Task completion board can appear through a Statistics pin. New pins appear at the start of the shared Today order. Calendar retains the Weekly planning action.

Trackers and archived Goals fill the workspace in a single column. Active Goals default to full width and may use half width on Windows when space allows. Tracker cards use the existing 20 px accent icon, title and type, bounded controls and an actions menu. The habit checkbox and flame share the primary row. The weekly meter and optional Best and Total appear below. The Trackers page retains the 86-logical-pixel minimum card height and bounds progress controls on wide screens. In Customize, each active card has one anchored Archive / Delete menu. Show archived reveals the archive beneath the active cards. Hide archived collapses it.

Today and Trackers show Daily or Weekly below habit titles. Time and Duration keep their type labels and use a common trailing holder for an unset value, a saved value or elapsed time. The holder has a 116 × 40 logical-pixel outline with a 48-pixel tap target. Duration places Play or Stop in the same square to the left. The title truncates first. Rating shows its score in the main row and its slider sits below. The Weekly bar uses the same lower area and bottom inset. Limit shows the entered and configured values together and uses the warning color when exceeded.

Side-by-side Today Tasks and Trackers on Windows lay out their five-item baseline previews at the available widths. The taller baseline determines the collapsed row height. The shorter panel fits additional whole rows into that height. When the remaining rows all fit, the disclosure disappears. A remaining disclosure shows the real count as N more and sits at the bottom of the panel. Manual expansion can grow the row. Android previews three items. Tasks and Trackers use the same header spacing and minimum height.

Calendar defaults to Month above Tasks on both platforms. The centered grid stays capped at 392 logical pixels with square cells. Range endpoints and interior dates keep their accent fills. The marker slot shows a snowflake for frozen dates, a flame for perfect days, and a dot for ordinary task completion. The Month menu hosts the existing review and range actions. Tasks groups nonempty dates into a left date column and a right task column. After seven selected days, Show more adds up to seven nonempty groups at a time when needed. Customize retains supported platform layouts and restores Month and Tasks.

The Trackers date row has two chevrons around plain formatted text and one trailing calendar icon. Historical dates use contrast-safe accent ink. History puts seven dates and their existing value controls in a standard dialog. Shared manual date entry uses the digital time field's typography and digit highlight with a fixed date mask. The tracker name is an in-field hint while empty. During creation, Type opens a grouped picker in an Android bottom sheet or a Windows dialog.

Today and Calendar place an accent plus at the right edge of Tasks. The Add task dialog keeps its width bounded and action buttons accessible while content scrolls. Time, duration, reminder and repeat controls reveal related options as needed. Recurrence uses a compact month preview and a summary of the actual schedule. Occurrence edit and delete share a standard 360-logical-pixel content-width scope dialog, with a third option for future occurrences. See the [Task Planner visual references](ODIN-Task-Planner-Redesign.md).

On the first Windows launch, center a normal window in the monitor work area. The preferred client width fits the full workspace, navigation and outer insets. The preferred outer height is 900 logical pixels. Apply the monitor DPI and allow the window to fit smaller work areas. Subsequent launches restore native placement for the selected profile.

Today Counter keeps the title on one line and uses fixed-width step buttons beside the value. The management menu remains on Trackers. Limit centers the editable value, slash and denominator on one baseline and uses direct controls on both platforms. Clear a value from its field or use Reset in the Rating or Time editor.

Offer Undo for five seconds after task deletion, stopping a series, creating a repeating series, archiving a tracker, stopping a stopwatch that changed the record, or explicitly clearing a tracker value. Routine saves use the component's own feedback. Saving errors still appear in a message.

Appearance previews Classic, Round, Outline and Minimal using the current accent. The preference scopes the style to task and habit completion. The Freeze control sits at the trailing edge of the Today Trackers header and shows the current global state. See the [Task & Tracker Polish reference](references/task-tracker-polish.png).

The icon picker is a centered modal with a dimmed backdrop. Its preferred size on Windows is 440 × 520 logical pixels. On Android it uses 92% of the available width up to 420 logical pixels and 65% of the available height. Choose icon, Cancel and Select icon stay fixed around one vertically scrolling catalog. Its six category sections use 6–7 columns when space permits, with 44–48 logical pixel square cells and 24 logical pixel glyphs. All 100 outlines are from [Lucide 0.577.0](https://github.com/lucide-icons/lucide/tree/0.577.0), bundled with their ISC and Feather MIT notices. Each glyph uses the current accent. A selected cell adds an accent border and a translucent accent fill. Show empty, error and loading states.

Customize keeps Cancel and Done in the pinned page header. Card headers reserve the same space in both modes. Drag from the card body in Customize or use the keyboard reorder actions. A card hold starts Customize and drag together. Both side edges show a resize handle when at least two distinct widths fit. Hover or press an edge to see the dashed destination and its width. A short movement previews the resize and reflows neighboring cards. Drag previews use the original order of the current gesture. Goals and Statistics occupy separate drop zones. An invalid drop returns the card to its original position. Escape restores that order during a drag and cancels Customize when no gesture is active. The draft can restore eligible standard panels and undo Reset.

## Statistics

The Statistics workspace starts with the Goals section. The Add button opens a compact Create dialog with Goal and Statistic tiles. The period navigator sits above the Statistics dashboard and controls statistical widgets. Goals use their own dates. The period and dates are centered between the edge arrows. Task completion and Habit adherence each default to half the workspace when they fit. Windows metric choices are quarter and half, and charts and pinned goals use half or full. Android allows half or full for readable metrics and uses full width for the other families. Task completion board defaults to full width and can share a chart row at half width on Windows. The number of complete week columns follows the card width. The latest page ends in the selected period’s last calendar week or the current week for an ongoing period. Habit performance uses a full row. Completed tasks remains available in Add standard panel. Habit previews show up to five entries on Windows and three on Android. Narrow layouts and larger text can fall back to one column.

Both Add galleries use a content-fit Windows dialog with a height cap and a full-screen Android modal. The header and close action stay visible while the content scrolls. Use a template introduces the tracker rows and their inline disclosures. After the or divider, the 48-logical-pixel Create from scratch button spans the inner gallery width and centers its plus and label as a group. Built-in Statistics panel visibility lives under Add standard panel in Customize.

New statistic places the title first, then What to track and the six visualization miniatures. Unavailable tiles use darker labels, miniatures, borders and backgrounds, keeping their positions when the source changes. What to track shows compatible user trackers with their type, icon, archive status, and Search trackers. It opens a checklist for Period comparison. The creation action is Create. Group by precedes Calculate. Running total sits inside the Line chart settings. Windows shows the form beside the real preview. On Android the form scrolls independently. The fixed Live preview sits below it and above the editor actions, with one separator and an accent eye and title in both states. The real preview card has an accent outline. The preview displays the card in a stable viewport with scrolling for taller cards. The software keyboard temporarily collapses the preview.

Charts use an overlay tooltip for mouse hover and touch inspection. Primary observations use the accent, historical thresholds use a short gray dash and Moving average uses a contrasting long dash. Legend and tooltip markers repeat the visual differences. Streak statistics use the existing flame component and motion preferences.

## Goals

Goals uses one full-width column with the first three active goals in saved order and a separate archive disclosure. Customize exposes every active goal for ordering and management. In template mode, New goal starts with an optional title, today's start date, an empty target and an unset end date. The selected source and calculation are fixed. Target condition and Calendar period appear when applicable. Compact Bar and Ring tiles select the display. The full editor provides source changes and Today pinning.

Cards show the title, dates, current value and target, progress and status. Bars fill the inner card width. Rings sit inward from the trailing edge and align vertically to the center of the value row. The Bar layout sets the card height. The ring targets an outer diameter of 112 logical pixels including its 4-pixel stroke, with a 33-pixel inset from the outer card border. It reduces the inset first to clear text and the menu, then reduces the diameter and falls back to Bar when necessary. Achieved uses semantic green, a subtle border and a check icon. The recorded achievement date follows the status using the workspace date format. Archived cards on Today retain their fixed snapshot.

## Entity menus and progress tracks

Ordinary entity menus use the shared popup style. Edit tracker, Edit widget and Edit goal match their editor titles. Pin to Today and Unpin from Today use the same wording across sections. Destructive actions appear last. Archived trackers use list, archive restore and delete icons with matching interaction sizes. Archived goals expose Delete permanently.

Linear indicators and tracker sliders use the 4 px progress track token. Active and inactive segments use equal thickness during input. Goal ring strokes retain their existing weight.

## Time entry

Set time uses the analogue dial on both platforms. On Android the electronic hours and minutes select the active dial without opening a keyboard. On Windows a single masked HH:MM editor shows the active digit and stays synchronized with the dial. Choosing an hour advances to minutes. AM/PM follows the time preference. Task scheduling keeps the existing picker with separate hour and minute fields.

Set duration uses snapping hour and minute wheels on Android and the same masked editor on Windows. The hour wheel stops at 24 and the minute wheel locks to 00 there. Reset leaves an unset draft in either tracker dialog. Save commits the draft, and Cancel restores the original value. An incomplete masked edit identifies the last valid value that Save will keep.

An existing Limit increase opens a nested confirmation using the same AlertDialog style as entity deletion. The current and proposed values sit together above the reason and effective date. Dismissing it restores the tracker editor with its draft intact.

## Expanded lists and feedback

Disclosure buttons center their secondary label and trailing chevron within the owning panel. Long expanded lists keep the collapse action within the visible width and bottom edge of their panel. The page remains the scrolling surface. A temporary footer strip reserves its space from row paint and interaction, and the same control returns to its natural position at the end of the list.

Statistic templates save in one tap. Goal templates return to the same gallery after Create. A successful Create from scratch closes the editor and gallery. Closing a gallery with changes offers one five-second Undo for its saved creations and placements. Undo expires when the user changes pages.

## Motion and haptics

No rings, starbursts, theatrical headings, full-screen modal for ordinary success. Checkmark reveal, subtle scale/opacity, counters interpolate if changed, small inline success message or toast, fade in/out. Typical transient feedback about 1–2s, nonblocking, skip/disable, reduced motion support. Daily review completion has a deliberate but understated animation and short pleasing vibration. Task and habit marks can use very subtle haptics; record/level/milestone get a modest distinct feedback pattern, not a barrage. Tune timings on actual POCO motor; fall back to platform haptic primitives. No vibration on every navigation tap. No in-app audio; notification audio exclusively Echo or Silent. Ambient effects optional, minimal and never on splash; do not use heavy animated backgrounds on normal screens.

## Windows tray

Use matching orbit icon in accent color. Menu: Open ODIN, Add task, Daily review, Sync now, Check for updates, Settings, Exit ODIN. Startup and close-to-tray toggles. Exit actually terminates. Don't force window open on login. Provide keyboard shortcuts and display them in relevant menu/tooltips.

## Settings UX

Appearance offers System default and custom interface scale in 5% steps. Windows supports 75–150% and Android supports 100–105%. The scale adjusts the app's logical viewport, including dialogs and overlays, while retaining system text scaling. Windows supports Ctrl + Plus, Ctrl + Minus and Ctrl + 0. The setting is local to the device and profile.

Settings uses one centered column of up to 760 logical pixels inside the 1200-pixel workspace. The Settings title aligns with the column. Android uses the same category order and keeps the title and close button above the page scroll. The Android page header keeps its actions visible while the page scrolls.

Appearance, Habits & streaks, Planning & reviews, Notifications & reminders, Date & time, Accessibility and Data & application show their basic controls immediately. More settings expands the advanced controls in place. Several groups can stay expanded during the visit. Appearance lists a compact moon/sun Theme switch first, with Dark as the default. Accent color shows circular swatches on wide Windows layouts and a named preset chooser on Android and narrow layouts. Inactive Custom shows six theme-colored sectors. Active Custom shows the applied color. Its editor includes a saturation/value palette, hue strip, editable RGB HEX, and a live read-only Weekly habit card. The chosen RGB and correction preference stay available when a preset is active. The app adjusts custom colors to a 2:1 floor across background, surface and raised surface by default. Applying a lower-contrast exact color requires confirmation. The checkbox picker shows checked and unchecked previews for all four styles. Reset appearance restores the Appearance defaults.

Daily and Weekly review reminders stay visible with an explanation and a disabled switch when the corresponding Review is off. Weekly planning remains independent. Gentle reminder controls depend on Daily Review, and the threshold also depends on Gentle reminders. The app preserves saved values and shares them with the reminder schedule.
