# ODIN — Design system

[UX Refinement](../UX_REFINEMENT.md) defines current interaction changes and the upcoming dashboard, launch and habit designs.

## Direction

Approved visual direction: Obsidian. Strict black/graphite minimalist interface with compact data-rich dashboard, inspired by GitHub activity board and clean ChatGPT/Linear UI. English UI. No ornate RPG design, titles, constellation maps, confetti, full-screen celebrations, or unnecessary decorative effects. Contrast, clear hierarchy, fast interactions.

## Theme

Base suggestion: background #090B0D, surface #111417, raised #161B22, border #252B30, primary text #E6EDF3, secondary #8B949E. Default accent Emerald #3FB950. Derive accent shades for interactive elements, chart series and activity heat levels; preset Emerald, Sapphire, Amethyst, Crimson, Amber, Arctic, Rose, Monochrome/Silver plus custom HEX. Contrast validation, light/dark foreground selected for legibility; semantic error/warning and frozen/missing/unplanned remain distinguishable independent of accent. Color not sole semantic signal. Compact default and Comfortable mode. Text sizing and reduced motion/ambient effects controls proposed.

## Icon (approved orbit geometry)

Black rounded square, simple orbital symbol with thin accent strokes, circular center and satellite dot. Keep geometry consistent, do not redesign. `odin-logo.svg` in this bundle is a vector reproduction of the agreed interactive preview, not a platform-ready icon pack. Runtime theme changes recolor internal icon and Windows tray icon exactly; Android launcher uses finite prepared color variants (proposed 16) with nearest color for arbitrary HEX if required; launcher behavior on POCO/MIUI must be tested. Windows executable icon may remain constant, dynamic taskbar icon shell-dependent. No promise of arbitrary launcher recoloring.

## Launch

Use second (Ambient geometry) splash variant **without stars**: centered orbital logo and spaced ODIN lettering on plain black. No artificial delay; show only during cold-start initialization, transition smoothly into Today. System-native splash may use platform-default logo until preference loads. Do not use the simple generic orbit icon from the first mockup in place of the approved geometric logo.

## Layout

Every page inherits the shell workspace. The page header and content share the available width after navigation and outer insets, up to 1200 logical pixels. The shell centers this area, including for future pages. Component-specific limits still apply inside it.

Android Today stacks a horizontal Task completion card, Activity Board, Tasks and Trackers. Windows pairs a width-aware Activity Board with a 230-logical-pixel vertical summary at the same height, then pairs Tasks with Trackers at equal widths. Each summary period shows a percentage, a compact progress bar and a completed/planned task count. An empty plan shows N/A and an empty track. Default preview limits are three on Android and five on Windows. The Windows board fits whole weeks with square cells and keeps the newest week at the right. Android Settings sits in the page header and Windows Settings sits at the bottom of the unbranded sidebar. Windows retains native caption controls and uses the Obsidian background for the title bar. Calendar hosts full task management, and Statistics uses a single Completed series on its main task timeline.

Tracker cards use a 20 px accent icon, title and type, bounded controls, one actions menu and a drag handle on Trackers. The habit checkbox and flame with its current count share the primary row. The weekly meter and optional Best and Total appear below. Use four-logical-pixel card corners and subtle borders. The Trackers page uses a minimum card height of 86 logical pixels and keeps card content at the top. On Windows the left-aligned grid adds its second column at six active trackers if the content width can fit two inline Counter or Limit controls. Each card is capped at 530 logical pixels and its height matches the tallest card in its row. Today uses the compact card density.

Today and Calendar show only Daily or Weekly below habit titles. Tracker value fields use inline placeholders and keep accessible labels. Duration uses one editable hours-and-minutes field, Rating shows its score in the main row, and both sliders sit below with visible track colors. The Weekly bar uses the same lower area and bottom inset. Limit shows the entered and configured values together and uses the warning color when exceeded.

Side-by-side Tasks and Trackers on Windows lay out their five-item baseline previews at the available widths. The taller baseline determines the collapsed row height. The shorter panel fits additional whole rows, including any Calendar date heading, into that height. When the remaining rows all fit, the disclosure disappears. A remaining disclosure shows the real count as N more and sits at the bottom of the panel. Manual expansion can grow the row. Android previews three items. Tasks and Trackers use the same header spacing and minimum height.

Desktop Calendar pairs Month with a 230-logical-pixel overview. Month sets the row height. The centered grid is capped at 392 logical pixels with 52-pixel square dates. Selecting a range keeps the month header, cell bounds and activity slots in place. Range endpoints use solid accent fill and intermediate dates use a softer accent. A snowflake occupies the activity slot only on protected dates through today.

Day overview and Period overview share the same heading style, padding, Task completion and Daily habits metrics, and four-pixel progress bars. The three information rows show the date, weekday and status or the formatted range, selected day count and period context. The day menu stays by the title, and the range close action sits at the right edge. Android stacks Month above the overview and places the two metrics side by side within the shared page scroll. Detailed analytics live in Statistics.

Today and Calendar place an accent plus at the right edge of Tasks. The Add task dialog keeps its width bounded and action buttons accessible while content scrolls. Time, duration, reminder and repeat controls reveal related options as needed. Recurrence uses a compact month preview and a summary of the actual schedule. See the [Task Planner visual references](ODIN-Task-Planner-Redesign.md).

On the first Windows launch, center a normal window in the monitor work area. The preferred client width fits the full workspace, navigation and outer insets. The preferred outer height is 900 logical pixels. Apply the monitor DPI and allow the window to fit smaller work areas. Subsequent launches restore native placement for the selected profile.

Today Counter keeps the title on one line and uses fixed-width step buttons beside the value. The management menu remains on Trackers. Limit centers the editable value, slash and denominator on one baseline and uses direct controls on both platforms. Clear a value from its field or use Reset in the Rating or Time editor.

Offer Undo for five seconds after task deletion, stopping a series, creating a repeating series, archiving a tracker or explicitly clearing a tracker value. Routine saves use the component's own feedback. Saving errors still appear in a message.

Appearance previews Classic, Round, Outline and Minimal using the current accent. The preference scopes the style to task and habit completion. The Freeze button in both tracker headers shows the current global state. See the [Task & Tracker Polish reference](references/task-tracker-polish.png).

The icon picker is a centered modal with a dimmed backdrop. Its preferred size on Windows is 440 × 520 logical pixels. On Android it uses 92% of the available width up to 420 logical pixels and 65% of the available height. Choose icon, Cancel and Select icon stay fixed around one vertically scrolling catalog. Its six category sections use 6–7 columns when space permits, with 44–48 logical pixel square cells and 24 logical pixel glyphs. All 100 outlines are from [Lucide 0.577.0](https://github.com/lucide-icons/lucide/tree/0.577.0), bundled with their ISC and Feather MIT notices. Each glyph uses the current accent. A selected cell adds an accent border and a translucent accent fill. Show empty, error and loading states.

## Statistics

Overview puts the period navigator and one Add widget action above the dashboard. Windows uses three equal metric cards and a second row split 2:1 between the Completed tasks chart and Habit performance. Both lower panels take the height of the taller panel. Android gives Task completion the full first row and pairs Habit adherence with Perfect days when they fit. The chart and habit cards remain full width. Habit previews show up to five entries on Windows and three on Android. Narrow layouts and larger text can fall back to one column.

The gallery uses a content-fit Windows dialog capped to the usable viewport. Android uses a full-screen modal. The fixed header and close action stay visible while the gallery scrolls. Create custom analysis sits above Templates and My widgets. Tracker rows open presets inline and show the number available. Search includes collapsed sections and restores their disclosure state when cleared. Add and Added use the same footprint and toggle a placement.

Create analysis places the title first, then What to track and the six visualization miniatures. Muted tiles hold their positions when the source changes. The same source field opens a checklist for Period comparison. Group by precedes Calculate. Running total sits inside the Line chart settings. Windows shows the form beside the real preview. Android shows the preview above the form and keeps actions outside the scrolling content.

Charts use an overlay tooltip for mouse hover and touch inspection. Primary observations use the accent, historical thresholds use a short gray dash and Moving average uses a contrasting long dash. Legend and tooltip markers repeat the visual differences. Streak statistics use the existing flame component and motion preferences.

## Goals

Goals uses the Statistics workspace, gallery, editor, cards and customization controls. Each goal has its own dates and appears in a separately saved platform layout. Add goal opens Create custom goal, Templates and My goals. A template opens an editor with its calculation selected. Target and dates remain user input. Cards place a ring beside the value where width permits and show period, target and status. Archived results open in an inline disclosure. Today and Statistics display linked cards from the same goal record.

## Motion and haptics

No rings, starbursts, theatrical headings, full-screen modal for ordinary success. Checkmark reveal, subtle scale/opacity, counters interpolate if changed, small inline success message or toast, fade in/out. Typical transient feedback about 1–2s, nonblocking, skip/disable, reduced motion support. Daily review completion has a deliberate but understated animation and short pleasing vibration. Task and habit marks can use very subtle haptics; record/level/milestone get a modest distinct feedback pattern, not a barrage. Tune timings on actual POCO motor; fall back to platform haptic primitives. No vibration on every navigation tap. No in-app audio; notification audio exclusively Echo or Silent. Ambient effects optional, minimal and never on splash; do not use heavy animated backgrounds on normal screens.

## Windows tray

Use matching orbit icon in accent color. Menu: Open ODIN, Add task, Daily review, Sync now, Check for updates, Settings, Exit ODIN. Startup and close-to-tray toggles. Exit actually terminates. Don't force window open on login. Provide keyboard shortcuts and display them in relevant menu/tooltips.

## Settings UX

Settings uses one centered column of up to 760 logical pixels inside the 1200-pixel workspace. The Settings title aligns with the column. Android uses the same category order and keeps the title and close button above the page scroll. The Android title bar also keeps the current tab and its actions visible, including Streak Freeze on Trackers.

Appearance, Habits & streaks, Planning & reviews, Notifications & reminders, Date & time, Accessibility and Data & application show their basic controls immediately. More settings expands the advanced controls in place. Several groups can stay expanded during the visit. Accent selection uses the full palette and a compact picker at narrow widths. The checkbox picker shows checked and unchecked previews for all four styles. Reset appearance restores the Appearance defaults.

Daily and Weekly review reminders stay visible with an explanation and a disabled switch when the corresponding Review is off. Weekly planning remains independent. Gentle reminder controls depend on Daily Review, and the threshold also depends on Gentle reminders. The app preserves saved values and shares them with the reminder schedule.
