import '../../app/layout_reset_undo.dart';
import '../../app/undo.dart';
import '../../app/adaptive_card_layout.dart';
import '../../app/layout_card_actions.dart';

import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/day_picker.dart';

import '../../app/layout.dart';
import '../../app/page_controls.dart';
import '../../app/obsidian.dart';
import '../../core/day.dart';
import '../reviews/daily_review.dart';
import '../reviews/review_facts.dart';
import '../reviews/review_repository.dart';
import '../reviews/review_workspace.dart';
import '../reviews/weekly_review.dart';
import '../tasks/task.dart';
import '../tasks/task_panel.dart';
import '../trackers/day_menu.dart';
import '../today/dashboard.dart' show percent;
import '../trackers/tracker.dart';

import 'calendar_day_status.dart';
import 'range_picker.dart';

enum _CalendarPanel {
  month('Month'),
  tasks('Tasks');

  const _CalendarPanel(this.label);
  final String label;
}

typedef _CalendarTile = ({_CalendarPanel panel, PanelWidth width});

/// Temporary planner selection and independently browsed month.
class CalendarSelection {
  DateSpan? _manual;
  DateTime? _anchor, monthCursor;
  bool awaitEnd = false;
  int revision = 0;

  bool get automatic => _manual == null;
  DateTime anchor(DateTime today) => _anchor ?? today;
  DateSpan span(DateTime today) =>
      _manual ?? (start: today, end: localDay(today, 6));

  void select(DateTime first, DateTime last, {bool pending = false}) {
    _manual = orderedDays(first, last);
    _anchor = first;
    awaitEnd = pending;
    revision++;
  }

  void openDay(DateTime day) {
    final date = localDay(day);
    select(date, date);
    monthCursor = null;
  }

  void reset() {
    _manual = null;
    _anchor = monthCursor = null;
    awaitEnd = false;
    revision++;
  }

  void dayChanged(DateTime previous) {
    final cursor = monthCursor;
    if (automatic &&
        cursor != null &&
        cursor.year == previous.year &&
        cursor.month == previous.month) {
      monthCursor = null;
    }
  }
}

class CalendarPage extends StatefulWidget {
  const CalendarPage(
    this.selection,
    this.now,
    this.facts,
    this.actions,
    this.workspace, {
    this.frame,
    super.key,
  });
  final CalendarSelection selection;
  final DateTime now;
  final ReviewFacts facts;
  final TaskActions actions;
  final ReviewWorkspace workspace;

  final PageFrame? frame;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  ({DateTime first, DateTime last, bool pending})? dragSelection;
  DateTime? dragMonth;
  int? _builtRevision;
  final cells = <DateTime, GlobalKey>{};

  CalendarSelection get selection => widget.selection;
  DateTime get selected => selection.anchor(today);
  DateSpan get range => selection.span(today);
  DateTime get displayMonth => dragMonth ?? selection.monthCursor ?? selected;
  DateTime get now => widget.now;
  DateTime get today => localDay(now);
  ReviewFacts get facts => widget.facts;
  TaskPlan get plan => facts.tasks;
  TaskActions get actions => widget.actions;
  TrackerSnapshot get trackerData => facts.trackers;
  ReviewWorkspace get workspace => widget.workspace;

  static List<_CalendarTile> _defaults() => [
    for (final panel in _CalendarPanel.values)
      (panel: panel, width: PanelWidth.single),
  ];

  String get _layoutKey =>
      'calendar.layout.${OdinLayout.windows ? 'windows' : 'android'}';
  late Future<List<_CalendarTile>?> _loading = _readLayout();
  List<_CalendarTile>? _saved, _draft;
  bool _standardDraft = false;
  bool _saving = false;

  Future<List<_CalendarTile>?> _readLayout() async {
    final row = await workspace.tasks.db
        .customSelect(
          'SELECT value FROM analytics_preferences WHERE name = ?',
          variables: [Variable(_layoutKey)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    try {
      final entries = jsonDecode(row.read<String>('value'));
      if (entries is! List) return null;
      final seen = <_CalendarPanel>{};
      final tiles = [
        for (final entry in entries.whereType<Map>())
          if (_CalendarPanel.values
                  .where((panel) => panel.name == entry['panel'])
                  .firstOrNull
              case final _CalendarPanel panel when seen.add(panel))
            (
              panel: panel,
              width:
                  PanelWidth.values
                      .where((width) => width.name == entry['width'])
                      .firstOrNull ??
                  PanelWidth.single,
            ),
      ];
      return tiles.isEmpty && entries.isNotEmpty ? null : tiles;
    } on FormatException {
      return null;
    }
  }

  Future<void> _saveLayout() async {
    final tiles = [..._draft!];
    final standard = _standardDraft;
    setState(() => _saving = true);
    try {
      final db = workspace.tasks.db;
      final undo = reset.canUndoReset
          ? LayoutResetUndo(db, [_layoutKey])
          : null;
      await db.transaction(() async {
        await undo?.start();
        await workspace.tasks.db.customStatement(
          'INSERT OR REPLACE INTO analytics_preferences(name, value) VALUES (?, ?)',
          [
            _layoutKey,
            jsonEncode(
              standard
                  ? null
                  : [
                      for (final tile in tiles)
                        {'panel': tile.panel.name, 'width': tile.width.name},
                    ],
            ),
          ],
        );
        await undo?.finish();
      });
      if (mounted) {
        setState(() {
          _saved = standard ? _defaults() : tiles;
          _draft = null;
          reset.clear();
        });
        if (undo != null) {
          await offerCreationUndo(context, 'Layout reset', () async {
            if (!mounted ||
                _draft != null ||
                _saving ||
                !await undo.restore()) {
              return false;
            }
            if (mounted) {
              setState(() {
                _saved = null;
                _loading = _readLayout();
              });
            }
            return true;
          });
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save calendar layout.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  bool _usingDefault(List<_CalendarTile> tiles) =>
      tiles.length == _CalendarPanel.values.length &&
      tiles.indexed.every(
        (entry) =>
            entry.$2.panel.index == entry.$1 &&
            entry.$2.width == PanelWidth.single,
      );

  final reset = LayoutDraft<List<_CalendarTile>>();

  void _cancelLayout() => setState(() {
    _draft = null;
    reset.clear();
  });

  void _begin(List<_CalendarTile> stored) => setState(() {
    _standardDraft = _usingDefault(stored);
    _draft = [...stored];
  });

  Widget _editor(List<_CalendarTile> tiles) {
    final hidden = _CalendarPanel.values.where(
      (panel) => !tiles.any((tile) => tile.panel == panel),
    );
    return CustomizeActions(
      options: [
        if (hidden.isNotEmpty)
          StandardPanelMenu<_CalendarPanel>(
            tooltip: 'Restore a built-in Calendar panel',
            enabled: !_saving,
            onSelected: (panel) => setState(() {
              _standardDraft = false;
              tiles.insert(0, (panel: panel, width: PanelWidth.single));
            }),
            items: [
              for (final panel in hidden)
                PopupMenuItem(value: panel, child: Text(panel.label)),
            ],
          ),
        CustomizeButton(
          'Reset to default',
          _saving
              ? null
              : () => setState(() {
                  reset.reset([...tiles]);
                  _standardDraft = true;
                  _draft = _defaults();
                }),
        ),
        if (reset.canUndoReset)
          CustomizeButton(
            'Undo reset',
            _saving
                ? null
                : () => setState(() {
                    _draft = reset.undoReset()!;
                    _standardDraft = _usingDefault(_draft!);
                  }),
          ),
      ],
    );
  }

  void _clear() => setState(selection.reset);

  void _singleDay(DateTime day) => setState(() => selection.openDay(day));

  void _monthChange(DateTime day) =>
      setState(() => selection.monthCursor = day);

  void _chooseDay(DateTime day) {
    if (HardwareKeyboard.instance.isShiftPressed || selection.awaitEnd) {
      _chooseRange(selected, day);
    } else {
      _singleDay(day);
    }
  }

  void _chooseRange(DateTime start, DateTime end, {bool pending = false}) {
    setState(() {
      selection.monthCursor ??= selected;
      selection.select(start, end, pending: pending);
    });
  }

  Future<void> _selectRange() async {
    final span = range;
    final result = await pickPlannerRange(context, (
      start: selected,
      end: selected == span.start ? span.end : span.start,
    ));
    if (!mounted || result == null) return;
    _chooseRange(result.start, result.end);
    setState(() => selection.monthCursor = result.start);
  }

  Future<void> _customize() async {
    try {
      final saved = _saved ?? await _loading ?? _defaults();
      if (!mounted || _draft != null || _saving) return;
      _begin(saved);
    } catch (_) {
      // Keep the editor closed if the stored layout could not be read.
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _loading,
    builder: (context, snapshot) {
      if (_builtRevision != selection.revision) {
        _builtRevision = selection.revision;
        dragSelection = null;
        dragMonth = null;
      }
      final saved = _saved ?? snapshot.data ?? _defaults();
      final draft = _draft;
      return PageControls(
        frame: widget.frame,
        customizeLabel: 'Customize Calendar',
        editing: draft != null,
        done: draft == null || _saving ? null : _saveLayout,
        customize: draft == null && !snapshot.hasError ? _customize : null,
        cancel: draft != null
            ? (_saving ? null : _cancelLayout)
            : (!selection.automatic || selection.monthCursor != null
                  ? _clear
                  : null),
        body: snapshot.hasError
            ? TextButton(
                onPressed: () => setState(() => _loading = _readLayout()),
                child: const Text('Could not load calendar layout. Retry'),
              )
            : _calendar(
                draft ?? saved,
                snapshot.connectionState == ConnectionState.done,
              ),
      );
    },
  );

  Widget _calendar(List<_CalendarTile> tiles, bool ready) {
    final activeRange = range;
    final editing = _draft != null;
    Widget panel(_CalendarPanel id, double width) => switch (id) {
      _CalendarPanel.month => _month(context, width),
      _CalendarPanel.tasks => TaskPanel(
        selected,
        const [],
        actions,
        agenda: activeRange,
        openDay: _singleDay,
        plan: plan,
        key: ValueKey((selection.revision, activeRange)),
      ),
    };
    return Column(
      spacing: OdinLayout.gap,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (editing) _editor(tiles),
        AdaptiveCardLayout(
          [
            for (final tile in tiles)
              LayoutCard(
                id: (kind: CardKind.panel, value: tile.panel.name),
                title: tile.panel.label,
                child: LayoutBuilder(
                  builder: (_, box) => panel(tile.panel, box.maxWidth),
                ),
                action: layoutRemove(
                  'Remove from page',
                  () => setState(() {
                    _standardDraft = false;
                    _draft!.remove(tile);
                  }),
                ),
              ),
          ],
          editing: editing,
          enabled: !_saving,
          enter: ready ? () => _begin(tiles) : null,
          reorder: (ids) => setState(() {
            _standardDraft = false;
            _draft = [
              for (final id in ids)
                tiles.firstWhere((tile) => tile.panel.name == id.value),
            ];
          }),
        ),
      ],
    );
  }

  Widget _month(BuildContext context, double panelWidth) {
    final display = displayMonth;
    final first = DateTime(display.year, display.month);
    final days = DateTime(first.year, first.month + 1, 0).day;
    final l = MaterialLocalizations.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final gridWidth = math.min(
      392.0,
      panelWidth - 2 * (Panel.inset + Panel.outline),
    );
    final side = gridWidth / 7 - 4;
    cells.removeWhere(
      (day, _) => day.year != first.year || day.month != first.month,
    );
    return Panel(
      'Month',
      Center(
        child: SizedBox(
          width: gridWidth,
          child: Column(
            spacing: OdinLayout.windows ? 6 : 2,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Previous month',
                    onPressed: first == DateTime(1)
                        ? null
                        : () => _monthChange(
                            DateTime(first.year, first.month - 1),
                          ),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Text(
                      l.formatMonthYear(first),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next month',
                    onPressed: first == DateTime(9999, 12)
                        ? null
                        : () => _monthChange(
                            DateTime(first.year, first.month + 1),
                          ),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              RangeGestureRegion(
                cells: cells,
                advanceMonth: (direction) {
                  final current = displayMonth;
                  final next = DateTime(
                    current.year,
                    current.month + direction,
                  );
                  if (next.year < 1 || next.year > 9999) return null;
                  setState(() => dragMonth = next);
                  return direction > 0
                      ? next
                      : DateTime(next.year, next.month + 1, 0);
                },
                haptics: facts.history.preferences['habit_haptics'] != 0,
                select: (start, end, pending) => setState(() {
                  dragSelection = (first: start, last: end, pending: pending);
                }),
                finish: (cancelled) {
                  final drag = dragSelection;
                  if (drag == null) return;
                  setState(() {
                    if (!cancelled && dragMonth != null) {
                      selection.monthCursor = dragMonth;
                    }
                    dragMonth = null;
                    dragSelection = null;
                  });
                  if (!cancelled) {
                    _chooseRange(drag.first, drag.last, pending: drag.pending);
                  }
                },
                child: Table(
                  children: [
                    TableRow(
                      children: [
                        for (final s in ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                          Center(
                            child: Text(
                              s,
                              style: TextStyle(color: context.odin.secondary),
                            ),
                          ),
                      ],
                    ),
                    for (
                      var row = 0;
                      row < ((days + first.weekday - 1) / 7).ceil();
                      row++
                    )
                      TableRow(
                        children: [
                          for (var col = 0; col < 7; col++)
                            Padding(
                              padding: const EdgeInsets.all(2),
                              child: _cell(
                                context,
                                first,
                                row * 7 + col + 2 - first.weekday,
                                days,
                                accent,
                                side,
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  TextButton(
                    onPressed: _clear,
                    child: const Text('Today + 6 days'),
                  ),
                  TextButton(
                    onPressed: () async {
                      final day = await pickDay(
                        context,
                        selected,
                        'Go to date',
                      );
                      if (context.mounted && day != null) _singleDay(day);
                    },
                    child: const Text('Go to date'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      trailingTitleAction: true,
      titleAction: _dayActions(context),
      headerGap: OdinLayout.windows ? 14 : 6,
      key: const ValueKey('Calendar month'),
    );
  }

  Widget _dayActions(BuildContext context) {
    final summary = facts.on(selected);
    final future = selected.isAfter(today);
    final week = weekStart(selected);
    final daily = facts.history.enabled(ReviewKind.daily, selected);
    final lastReview = latestWeeklyReview(now);
    final reviewWeek = week.isAfter(lastReview) ? lastReview : week;
    final weekly =
        !future &&
        facts.history.enabled(ReviewKind.weekly, now) &&
        facts.history.enabled(ReviewKind.weekly, reviewWeek);
    final weeklyHistory = facts.history.weekly.keys.toList()..sort();
    final weeklyDate = facts.history.weekly.containsKey(week)
        ? week
        : weekly
        ? reviewWeek
        : weeklyHistory.lastOrNull;
    return DayMenu(
      day: selected,
      today: today,
      repository: workspace.trackers,
      extraActions: [
        (label: 'Select range', run: _selectRange),
        if (!future && (daily || summary.record != null))
          (
            label: summary.completed
                ? 'Edit daily review'
                : 'View daily review',
            run: () => openDailyReview(context, workspace, selected, now),
          ),
        if (!future && daily && !summary.completed)
          (
            label: 'Quick check-in',
            run: () => openQuickCheckIn(context, workspace, selected),
          ),
        (
          label: 'Weekly planning',
          run: () => openWeekly(
            context,
            workspace,
            now,
            planning: true,
            firstWeek: week,
          ),
        ),
        if (weeklyDate != null)
          (
            label: weekly ? 'Weekly review' : 'Weekly review history',
            run: () => openWeekly(
              context,
              workspace,
              now,
              planning: false,
              firstWeek: weeklyDate,
            ),
          ),
      ],
    );
  }

  Widget _cell(
    BuildContext context,
    DateTime first,
    int n,
    int days,
    Color accent,
    double side,
  ) {
    if (n < 1 || n > days) return SizedBox.square(dimension: side);
    final day = DateTime(first.year, first.month, n);
    final completion = plan.completionOn(day);
    final frozen = !day.isAfter(today) && trackerData.conditions(day).frozen;
    final drag = dragSelection;
    final span = drag == null ? range : orderedDays(drag.first, drag.last);
    final inRange = !day.isBefore(span.start) && !day.isAfter(span.end);
    final single =
        span.start == span.end && drag == null && !selection.awaitEnd;
    final endpoint = !single && (day == span.start || day == span.end);
    final ink = Theme.of(context).colorScheme.onPrimary;
    final summary = facts.on(day);
    final status = calendarDayStatus(summary, today, facts.history.firstUse);
    final label = [
      MaterialLocalizations.of(context).formatFullDate(day),
      status.label,
      if (endpoint) day == span.start ? 'Range start' : 'Range end',
      if (day.isAfter(today) && summary.tasks.isNotEmpty)
        '${summary.tasks.length} tasks planned'
      else if (completion != null)
        '${percent(completion)} of tasks complete',
      if (status.reviewPending) 'Review pending',
      if (frozen) 'Habits frozen',
    ].join(' · ');
    return Tooltip(
      message: label,
      triggerMode: TooltipTriggerMode.manual,
      excludeFromSemantics: true,
      child: Semantics(
        selected: inRange,
        label: label,
        button: true,
        onTap: () => _chooseDay(day),
        child: ExcludeSemantics(
          child: InkWell(
            onTap: () => _chooseDay(day),
            child: KeyedSubtree(
              key: cells.putIfAbsent(day, GlobalKey.new),
              child: SizedBox.square(
                key: ValueKey(('Calendar date', day)),
                dimension: side,
                child: Ink(
                  decoration: BoxDecoration(
                    color: endpoint
                        ? accent
                        : inRange
                        ? accent.withValues(alpha: .2)
                        : null,
                    border: Border.all(
                      color: day == today || (single && inRange)
                          ? accent
                          : Colors.transparent,
                    ),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '$n',
                            style: TextStyle(
                              color: endpoint
                                  ? ink
                                  : inRange
                                  ? accent
                                  : null,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        height: 11,
                        child: frozen
                            ? Icon(
                                Icons.ac_unit,
                                size: 10,
                                color: endpoint ? ink : context.odin.secondary,
                              )
                            : status.perfect
                            ? Icon(
                                Icons.local_fire_department_outlined,
                                size: 10,
                                color: endpoint ? ink : accent,
                              )
                            : completion != null
                            ? Icon(
                                Icons.circle,
                                size: 5,
                                color: endpoint
                                    ? ink
                                    : completion == 1 && !day.isAfter(today)
                                    ? accent
                                    : context.odin.secondary,
                              )
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
