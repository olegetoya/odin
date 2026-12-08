# ODIN — Architecture

Статус: предлагаемая реализация согласованного продукта; это не описание уже созданного кода.

## Stack and boundaries

Flutter/Dart (Android + Windows), SQLite через Drift, GitHub REST API, локальные системные уведомления, защищённое хранилище ключей. Выбрать поддерживаемые версии Flutter/SDK и пакетов после проверки документации и прототипа на обеих платформах; не закреплять непроверенные версии. Android APK, Windows installer (предпочтительно Inno Setup). No mandatory backend, no paid AI. Offline-first.

Предлагаемая структура: `lib/app` (routing, theme, bootstrap), `lib/core` (time, errors, persistence, platform services), `lib/features/{today,calendar,tasks,trackers,reports,insights,progress,settings,sync,updates}`. Domain logic и вычисления отделены от UI; платформа через адаптеры. Тестируемые интерфейсы repository/clock/notification/sync; не строить микросервисы. Даты календаря хранятся как локальная дата, момент события — UTC с необходимым контекстом часового пояса; определённая общая зона календаря для обоих устройств, изменение зоны явно обрабатывать. Неделя ISO Monday–Sunday.

## Data model (logical, not finalized DDL)

- tasks: stable UUID, title, planned_date, order, state, optional start time/reminder offset, created/updated metadata, deletion marker; task_events сохраняет переносы и историю статуса. Перенос создаёт новую запланированную запись с ссылкой на предыдущую, первоначальная дата остаётся невыполненной.
- trackers, tracker_goal_versions: stable UUID, type, archived/started dates, standard configuration, effective date, XP parameters. tracker_entries: tracker + date, nullable typed value, explicit status, metadata. Уникальность для одной отметки привычки на дату.
- daily_reports: date, draft/completed/check-in state, text; weekly_reviews, period summaries (derived or cached). rest_days, sickness_periods: effective dates, scope, confirmation, active state.
- XP awards and records: deterministic reward key (rule, tracker/task/day/week scope), amount, eligibility; no duplicate rewards across devices. Derived stats and level recomputed from facts, cache only when useful. No visible XP ledger required.
- settings (shared versus device-local), dashboard layouts, notification scheduling metadata, sync_outbox/inbox, applied operation IDs, device metadata, schema/protocol versions. Never sync OS permissions, tokens, private keys or local file paths as ordinary settings.

All fact mutations in atomic local transactions together with outbox. Every entry has explicit stable IDs. Avoid SQL database file overwrite as synchronization mechanism. Migration tests include multiple skipped releases and preserved history. Use tombstones for deletions until safe to compact. Boolean and habit lookups treat absent entries as false without materializing missed days. Preserve the difference between absence and zero for other tracker types, and model rest and freeze independently. Date and time display preferences are local and leave stored date keys, minutes and UTC timestamps unchanged. SQLite v5 removes tracker comments from entries and event snapshots and prunes comment-only operations from the outbox. Derived aggregates not authoritative sync data.

SQLite v6 stores the ordered Today panel IDs and width choices in one profile-local dashboard layout row. The same layout reflows from one to three columns. Domain facts and sync operations remain independent of layout preferences. Windows stores native placement per profile and scales the minimum tracking size using the window DPI. [Win32 window placement](https://learn.microsoft.com/en-us/windows/win32/api/winuser/ns-winuser-windowplacement) · [Minimum tracking size](https://learn.microsoft.com/en-us/windows/win32/winmsg/wm-getminmaxinfo)

## GitHub sync and backup

Separate repositories: `odin` (code/releases; public or private to be decided) and user-owned private `odin-data` (encrypted data only). Proposed GitHub Contents or Git Data API; fine-grained PAT restricted to data repo with required contents permissions, stored in OS secure storage. Do not hardcode a token, request tokens in chat or expose them in logs. Provide reconnect and token rotation.

Protocol proposal: append-only encrypted batches of logical changes per device with globally unique IDs, immutable paths, authenticated envelope (version, identity, nonce, ciphertext/tag as appropriate), periodic encrypted snapshots and manifest. Each device reads new changes, verifies and applies idempotently; deterministic ordering and conflict rules independent of network arrival. Retry safe. Do not overwrite or drop unknown versions. Use compare-and-swap/SHA or atomic commits as appropriate for shared metadata, re-fetch on conflict; per-device immutable records avoid collision. Concurrent edits of independent records merge; concurrent edits of same record use explicitly specified field/record policy, retain conflict information where needed. Define causal metadata and tombstones, test delete vs edit, reorder, transfer, clock skew and duplicate apply. Do not silently lose changes. Snapshot compaction only after a safe retention/checkpoint design, not as first iteration.

Encryption: AES-256-GCM using vetted library, fresh nonce per encryption under key, authenticated version metadata, random 256-bit data key, recovery export/import to pair devices. Do not invent crypto algorithms. Key stored in OS secure storage and separate recovery material; no plaintext personal data or key in GitHub. Verify key and backup integrity before restore. Encryption in transit via HTTPS and client-side encryption of content are distinct. GitHub can still observe repository metadata/timing/size; local SQLite encryption at rest is not assumed unless separately implemented. Local backups containing private data should be encrypted and restore tested. Backup before migrations, restore via staging/validation and explicit confirmation; don't erase pending changes implicitly.

Sync triggers: launch, resume, changes with debounce, while foreground periodically (proposed 5 minutes), network recovery if execution is possible, manual Sync now, best effort on background/exit. Never assume Android runs code when killed; schedule platform-supported work, keep pending changes durable. UI shows pending count, last success, offline and actionable error. Avoid repeated needless API writes/rate limits. Version protocol independently from database schema. Newer clients should handle prior compatible format; stale clients block incompatible writes, preserve local data and show upgrade requirement. No remote repository changes without user authorization.

## Notifications / platform integration

Scheduler derived from canonical state, stable ID for each reminder. Reconcile after edits, sync, timezone changes, reboot and launch where supported. Cancel upon completion. After midnight preserve target date for outstanding review. Sunday review may start before end of Sunday: summary recalculates through period close. A task notification may be marked done from OS action: idempotent mutation even if opened on two devices. Cross-device duplicate suppression is best effort, not guaranteed offline.

Android: runtime notification permissions, exact alarm access when needed, reboot handling, power management and MIUI device verification; use supported vibration primitives and fallback when intensity control unavailable. Echo packaged as a resource; silent mode supported, OS channel sound rules require platform-specific handling. Windows: native notifications (including activation and action support; verify installer identity), startup preference, tray resident process, true Exit and single-instance handling. PC must be running to receive local notifications; no wake-from-power-off guarantee.

## Release pipeline

Two GitHub Actions build jobs for Android and Windows on version tags. Run format/analyze/tests, migration and sync regression suite; publish only successful builds. Signed Android APK (stable app ID and signing key, incrementing versionCode, backed-up key), Windows installer with stable app identity and data directory. Windows code signing desirable for distribution; unsigned installer may prompt SmartScreen. CI secrets separate from personal data repo; use minimal permissions. Private app repo releases need separate authorized access; public releases simplify updater. No embedded PAT in distributed binary.

Updater: check Releases, compare semantic version and build metadata, display release notes and download size, confirm update, download over HTTPS, verify integrity/authenticity using trusted signed release manifest or OS signature as applicable, invoke installer. Android requires user confirmation/permission for sideloading, preserve data by in-place update with same signature; Windows closes app safely and restarts after install. Backup and transactional migration; keep local history and pending sync. Do not auto-install untested releases; stable channel first, beta optional. Check compatibility before updating and before syncing. Testing must cover actual update from previous install, not only clean install.

## Implementation sequence

1. Flutter skeleton, platform builds, theme/logo, navigation, local persistence and domain test harness.
2. Tasks/calendar/trackers/reports/rest and core statistics with deterministic dates and tests.
3. GitHub encrypted sync, conflict tests, backup/restore, notifications and Windows integration.
4. Full insights/custom layouts, XP/streaks/records, summary and Wrapped, comeback features.
5. Release updater/CI, end-to-end migration tests, accessibility, actual POCO and Windows validation. Start release scaffolding early; do not claim updater works until installed tests pass.

Test critical examples: empty plan cannot be perfect; zero is distinct from missing; copied task resets status; transferred task counted on source date; edits in past correct XP without duplication; rest vs illness and week boundaries; goal change Monday; no more than one repetition daily; missing report and quick check-in; Sunday review and after-midnight target date; concurrent offline changes and retry; lost network, revoked token and incorrect key; restore and migration; exact same theme tokens across screens; notification sound and mute; tray and update install. Real device tests remain outstanding.
