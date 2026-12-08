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

Today puts task and tracker previews first. Show up to three tasks and two tracker rows by default, with inline expand/collapse, task completion and menus for secondary actions. The dashboard reflows from one to three columns. Customize dashboard provides a live preview, ordering, panel widths and visibility. Calendar hosts full day task management and week planning via date navigation. Trackers supports quick entry, progress and optional detail. Insights uses period selectors, labeled charts and distinct missing data. Progress shows level, lifetime XP, next threshold, streaks and records. Settings: Appearance, Date & Time, Notifications, Sound & Haptics, Sync & Backup, Planning & Reports, Progression, Data & Application. Use a sidebar on desktop and lower navigation with touch-friendly targets on mobile. Show empty, error and loading states.

## Motion and haptics

No rings, starbursts, theatrical headings, full-screen modal for ordinary success. Checkmark reveal, subtle scale/opacity, counters interpolate if changed, small inline success message or toast, fade in/out. Typical transient feedback about 1–2s, nonblocking, skip/disable, reduced motion support. Daily review completion has a deliberate but understated animation and short pleasing vibration. Task and habit marks can use very subtle haptics; record/level/milestone get a modest distinct feedback pattern, not a barrage. Tune timings on actual POCO motor; fall back to platform haptic primitives. No vibration on every navigation tap. No in-app audio; notification audio exclusively Echo or Silent. Ambient effects optional, minimal and never on splash; do not use heavy animated backgrounds on normal screens. A restrained effect on Progress only if appropriate.

## Windows tray

Use matching orbit icon in accent color. Menu: Open ODIN, Add task, Daily review, Sync now, Check for updates, Settings, Exit ODIN. Startup and close-to-tray toggles. Exit actually terminates. Don't force window open on login. Provide keyboard shortcuts and display them in relevant menu/tooltips.

## Settings UX

Settings grouped, English labels; preview color changes, save automatically, reset appearance/settings without deleting history. Notification types and schedules editable, single Echo/Silent setting and test button. Sync/backup shows connected repo, pending changes, last sync, diagnostics, recover key/restore; secrets masked. Updates show current version, release notes, download/install state. Destructive operations require confirmation; archive tracker instead of delete. Accessibility: keyboard/focus, screen reader labels, readable charts, responsive layout, reduce motion, non-color status indicators.
