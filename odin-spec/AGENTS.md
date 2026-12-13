# AGENTS.md — ODIN development instructions

Read `UX_REFINEMENT.md`, `SPECIFICATION.md`, `ARCHITECTURE.md`, and `DESIGN.md` before implementing. User decisions in SPECIFICATION override provisional examples and earlier chat mockups. Treat explicit assumptions as proposals, not new confirmed requirements. If a change materially affects statistics, rewards, privacy, migrations or cross-device compatibility, identify the unresolved decision before implementing it. Do not independently add rejected features.

## Non-negotiables

- English UI, Obsidian visual language, approved orbit logo, adjustable accent palette; splash has no stars. No overdesigned animations, RPG titles, constellations, or in-app sounds. Notifications Echo or Silent.
- Android 13 POCO target and Windows 11; offline-first, local SQLite, encrypted GitHub data sync, no mandatory paid services. Do not represent an untested device behavior as working. Never store real tokens or keys in repo, test fixtures or logs.
- Daily report ~5 minutes, no duplicate entry, quick check-in, drafts, undo, easy task actions and history. No categories/priority/subtasks, monthly habit targets, fixed weekday habit schedules, custom units/steps/ranges, global history search, Inbox, correlation analysis, XP history screen or titles.
- No plan is not 100%; missing measurements are not zero, and missing Boolean or habit marks are false without creating activity. Perfect day includes all scheduled tasks and required daily habits and completed full report, and at least one task. Historical goals, legacy transfer facts and earlier schedule versions are preserved. Statistics and future XP are deterministic and idempotent. Do not increment rewards merely on repeated button presses or re-sync.
- Respect user selections about Streak Freeze, goal changes Monday, archive and per-habit XP. Do not implement unsettled edge cases silently.

Goal progress derives from existing facts and local dates. Keep one goal identity across Goals and Today. Retain archived snapshots. Maintain the repaired inline Android Counter and Limit controls when changing analytics or goal UI. Use [Statistics & Goals](ODIN-Statistics-and-Goals.md) for matrix, lifecycle and migration requirements.

Honor the shared main-page header and the 1200 px workspace. Keep Trackers and Goals single-column, even with many cards. Trackers and Goals reorder active cards only in Customize. Both lists disclose archives below the active cards. Keep the Streak Freeze control on Today and retain protected-date markers in Calendar. Calendar plans tasks, and Trackers and per-tracker History edit historical values. Today defaults exclude Task completion but allow it in Customize. Weekly planning stays available from Calendar. Add galleries show per-tracker templates and custom creation. Keep Add standard panel in Customize where supported and preserve draft Save/Cancel behavior and linked data. See [Interface Unification & Simplification](ODIN-Interface-Unification-and-Simplification.md).

## Workflow

Work in small vertical slices, keep code building between iterations. Before changes inspect repo and existing tests. Follow established style, prefer simple typed modules and explicit domain logic, use shared components and theme tokens rather than duplicating styles. Avoid unnecessary dependencies; verify supported platform APIs and package versions. Do not rewrite unrelated code or add abstractions with no demonstrated use. Provide empty/error states, keyboard accessibility, touch targets and data-safe operations.

Run formatter, static analysis, tests and relevant platform builds after changes (or explicitly report which cannot run and why). Add deterministic tests for date boundaries, historical edits, migration, sync conflicts and rewards when changing logic. Use dependency injection for clock/network/storage as needed. Do not change schema without migration and tests. Do not expose secrets, debug personal payloads, or put private data into the code repository.

Do not create GitHub repositories, commit/push, publish releases, overwrite data, or deploy unless user authorizes the operation. For updates, retain package identity/signing and test migration from existing versions. State what was changed, what passed, what was not tested, known limitations and next smallest task. Keep documentation in sync with explicitly agreed changes. No claims of completed work without actual artifacts or test output.
