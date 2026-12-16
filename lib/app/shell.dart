import '../features/insights/insights.dart';
import '../features/goals/goal_repository.dart';
import '../features/insights/statistics.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/day.dart';
import '../core/persistence/database.dart';
import '../features/calendar/calendar.dart';
import '../features/settings/appearance.dart';
import '../features/settings/behavior.dart';
import '../features/trackers/streak_display.dart';
import '../features/reviews/review_facts.dart';
import '../features/reviews/review_repository.dart';
import '../features/settings/settings_section.dart';
import '../features/reviews/review_workspace.dart';

import '../features/tasks/task_panel.dart';
import '../features/tasks/task_repository.dart';
import '../features/today/today_page.dart';

import '../features/trackers/tracker_repository.dart';
import '../features/trackers/trackers.dart';
import 'obsidian.dart';
import 'platform_identity.dart';
import 'completion_checkbox.dart';
import 'date_time.dart';
import 'interface_scale.dart';
import 'layout.dart';
import 'undo.dart';
import 'page_controls.dart';

const _statisticsPage = 3;
const _legacyGoalsPage = 4;
const _settingsPage = 5;

const destinations = [
  'Today',
  'Calendar',
  'Trackers',
  'Statistics',
  'Settings',
];
const icons = [
  Icons.today_outlined,
  Icons.calendar_month_outlined,
  Icons.checklist_outlined,
  Icons.bar_chart_outlined,
  Icons.settings_outlined,
];

class OdinApp extends StatefulWidget {
  const OdinApp({
    required this.today,
    required this.environment,
    required this.tasks,
    required this.trackers,
    required this.preferences,
    required this.save,
    this.onReady,
    super.key,
  });
  final DateTime today;
  final Environment environment;
  final TaskRepository tasks;
  final TrackerRepository trackers;
  final Map<String, int> preferences;
  final Future<void> Function(String, int) save;
  final VoidCallback? onReady;
  @override
  State<OdinApp> createState() => _OdinAppState();
}

class _OdinAppState extends State<OdinApp> {
  int page = 0;
  int settingsReturnPage = 0;
  final calendarSelection = CalendarSelection();
  DateTime? trackerDay;
  late OdinAppearance appearance = OdinAppearance.fromPreferences(
    widget.preferences,
  );
  late bool comfortable = widget.preferences['comfortable'] == 1;
  late var completionStyle = CompletionStyle.fromPreference(
    widget.preferences[completionStylePreference],
  );
  late int dateFormat = widget.preferences['date_format'] ?? 0;
  late bool use24Hour = widget.preferences['use_24_hour'] != 0;
  late bool classicStreaks = widget.preferences['classic_streaks'] == 1;
  late bool habitHaptics = widget.preferences['habit_haptics'] != 0;
  late bool reducedMotion = widget.preferences['reduced_motion'] == 1;
  late int interfaceScale = readInterfaceScale(
    widget.preferences[interfaceScalePreference],
  );

  OdinDateFormat get date =>
      OdinDateFormat.values[dateFormat.clamp(
        0,
        OdinDateFormat.values.length - 1,
      )];
  bool get demo => widget.environment == Environment.development;
  late final workspace = ReviewWorkspace(
    widget.tasks,
    widget.trackers,
    ReviewRepository(widget.tasks.db, clock: () => widget.today),
  );
  late Stream<ReviewFacts> reviewData = workspace.observe(widget.today);
  late final actions = TaskActions(widget.tasks);
  late final goalRepository = GoalRepository(widget.tasks.db);
  (ReviewFacts, DateTime)? goalInput;
  void _reconcileGoals(ReviewFacts facts) {
    final now = widget.today;
    final next = (facts, now);
    if (goalInput == next) return;
    goalInput = next;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || goalInput != next) return;
      try {
        await goalRepository.reconcile(Statistics(facts, now), now);
      } catch (_) {
        if (mounted) {
          messages.currentState?.showSnackBar(
            const SnackBar(content: Text('Could not update goal status.')),
          );
        }
      }
    });
  }

  final messages = GlobalKey<ScaffoldMessengerState>();
  Future<void> change(String name, int value) async {
    try {
      await widget.save(name, value);
      if (mounted) {
        setState(() {
          switch (name) {
            case appearancePreference:
              appearance = OdinAppearance.fromPreferences({
                appearancePreference: value,
              });
              updatePlatformIdentity(appearance, widget.environment);
            case completionStylePreference:
              completionStyle = CompletionStyle.fromPreference(value);
            case 'comfortable':
              comfortable = value == 1;
            case 'classic_streaks':
              classicStreaks = value == 1;
            case 'habit_haptics':
              habitHaptics = value == 1;
            case 'reduced_motion':
              reducedMotion = value == 1;
            case 'date_format':
              dateFormat = value;
            case 'use_24_hour':
              use24Hour = value == 1;
            case interfaceScalePreference:
              interfaceScale = value;
          }
        });
      }
    } catch (_) {
      messages.currentState?.showSnackBar(
        const SnackBar(content: Text('Could not save the setting. Try again.')),
      );
    }
  }

  void _stepScale(int step) {
    final current = interfaceScale == systemInterfaceScale
        ? 100
        : interfaceScale;
    final next = (current + step).clamp(
      minimumInterfaceScale,
      maximumInterfaceScale,
    );
    if (current != next) change(interfaceScalePreference, next);
  }

  Widget _scaleShortcuts(Widget child) => CallbackShortcuts(
    bindings: {
      for (final key in [
        LogicalKeyboardKey.equal,
        LogicalKeyboardKey.add,
        LogicalKeyboardKey.numpadAdd,
      ])
        for (final shift in [false, true])
          SingleActivator(key, control: true, shift: shift): () =>
              _stepScale(interfaceScaleStep),
      for (final key in [
        LogicalKeyboardKey.minus,
        LogicalKeyboardKey.numpadSubtract,
      ])
        SingleActivator(key, control: true): () =>
            _stepScale(-interfaceScaleStep),
      for (final key in [LogicalKeyboardKey.digit0, LogicalKeyboardKey.numpad0])
        SingleActivator(key, control: true): () =>
            change(interfaceScalePreference, systemInterfaceScale),
    },
    child: child,
  );

  void navigate(int destination, {DateTime? day}) => setState(() {
    // Older destinations used index 4 for Goals. Keep it as a Statistics alias.
    if (destination == _legacyGoalsPage) destination = _statisticsPage;
    if (destination == _settingsPage && page != _settingsPage) {
      settingsReturnPage = page;
    }
    if (page != destination) dismissPageUndo(messages.currentState);
    if (destination == 1 && day != null) calendarSelection.openDay(day);
    if (destination == 2) {
      if (day != null) {
        final date = localDay(day);
        trackerDay = date.isBefore(localDay(widget.today)) ? date : null;
      } else if (page != 2 &&
          !(page == _settingsPage && settingsReturnPage == 2)) {
        trackerDay = null;
      }
    }
    page = destination;
  });

  void openDay(DateTime day) => navigate(1, day: day);

  void openTrackerDay(DateTime day) =>
      navigate(day.isAfter(localDay(widget.today)) ? 1 : 2, day: day);

  @override
  void didUpdateWidget(OdinApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (localDay(widget.today) != localDay(oldWidget.today)) {
      reviewData = workspace.observe(widget.today);
      calendarSelection.dayChanged(localDay(oldWidget.today));
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    scrollBehavior: const OdinScrollBehavior(),
    title: 'ODIN',
    localizationsDelegates: [OdinDateDelegate(date)],
    builder: (context, child) {
      final data = MediaQuery.of(context).copyWith(
        alwaysUse24HourFormat: use24Hour,
        disableAnimations:
            reducedMotion || MediaQuery.disableAnimationsOf(context),
      );
      final workspace = NotificationListener<OverscrollIndicatorNotification>(
        onNotification: (notification) {
          notification.disallowIndicator();
          return true;
        },
        child: CompletionStyleScope(
          completionStyle,
          child: HabitPresentation(
            classic: classicStreaks,
            haptics: habitHaptics,
            child: OdinLayout.windows ? _scaleShortcuts(child!) : child!,
          ),
        ),
      );
      final scaled = OdinLayout.windows
          ? InterfaceScale(
              percentage: interfaceScale,
              data: data,
              child: workspace,
            )
          : MediaQuery(data: data, child: workspace);
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: Theme.of(context).appBarTheme.systemOverlayStyle!,
        child: scaled,
      );
    },
    debugShowCheckedModeBanner: false,
    scaffoldMessengerKey: messages,
    theme: obsidian(
      appearance.accent,
      comfortable,
      palette: appearance.palette,
    ),
    themeAnimationDuration: Duration.zero,
    home: StreamBuilder<ReviewFacts>(
      stream: reviewData,
      builder: (context, snapshot) {
        final facts = snapshot.data;
        if (facts != null) _reconcileGoals(facts);
        if ((facts != null || snapshot.hasError) && widget.onReady != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onReady?.call();
          });
        }
        Widget frame(BuildContext context, bool desktop) {
          final inset = desktop
              ? OdinLayout.desktopInset
              : OdinLayout.compactInset;
          final fixedHeader = page != _settingsPage || !OdinLayout.windows;
          Widget pageWidth(Widget child) => page == _settingsPage
              ? Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: SizedBox(width: double.infinity, child: child),
                  ),
                )
              : child;
          Widget pageFrame(Widget actions, Widget body) {
            final header = Container(
              key: const ValueKey('ODIN page header'),
              padding: page == _settingsPage
                  ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4)
                  : null,
              decoration: page == _settingsPage
                  ? BoxDecoration(
                      color: context.odin.background,
                      border: Border.all(color: context.odin.border),
                      borderRadius: BorderRadius.circular(4),
                    )
                  : null,
              child: Row(
                children: [
                  if (page == _settingsPage) Expanded(child: actions),
                  if (!desktop || !OdinLayout.windows)
                    IconButton(
                      tooltip: page == _settingsPage
                          ? 'Back to ${destinations[settingsReturnPage]}'
                          : 'Settings',
                      icon: Icon(
                        page == _settingsPage ? Icons.close : icons.last,
                      ),
                      onPressed: () => navigate(
                        page == _settingsPage
                            ? settingsReturnPage
                            : _settingsPage,
                      ),
                    ),
                  if (page != _settingsPage) Expanded(child: actions),
                ],
              ),
            );
            final scroll = SingleChildScrollView(
              key: ValueKey(page),
              padding: EdgeInsets.fromLTRB(
                inset,
                fixedHeader && page != _settingsPage
                    ? OdinLayout.gap / 2
                    : inset,
                inset,
                inset,
              ),
              child: OdinWorkspace(
                child: pageWidth(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: OdinLayout.gap,
                    children: [if (!fixedHeader) header, body],
                  ),
                ),
              ),
            );
            if (!fixedHeader) return scroll;
            return Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    inset,
                    page != _settingsPage ? OdinLayout.gap / 2 : 6,
                    inset,
                    0,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: OdinLayout.workspaceMaxWidth,
                      ),
                      child: pageWidth(header),
                    ),
                  ),
                ),
                Expanded(child: scroll),
              ],
            );
          }

          final activePage = facts != null && page != _settingsPage
              ? content(context, facts, pageFrame)
              : pageFrame(
                  page == _settingsPage
                      ? const Text(
                          'Settings',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 30,
                          ),
                        )
                      : const SizedBox.shrink(),
                  snapshot.hasError
                      ? Panel(
                          'Local storage',
                          TextButton(
                            onPressed: () => setState(
                              () =>
                                  reviewData = workspace.observe(widget.today),
                            ),
                            child: const Text(
                              'Could not load local data. Retry',
                            ),
                          ),
                        )
                      : facts == null
                      ? const Center(child: CircularProgressIndicator())
                      : content(context, facts, pageFrame),
                );
          return Scaffold(
            bottomNavigationBar: desktop || page == _settingsPage
                ? null
                : NavigationBar(
                    height: 64,
                    labelPadding: EdgeInsets.zero,
                    selectedIndex: page,
                    onDestinationSelected: navigate,
                    destinations: [
                      for (var i = 0; i < destinations.length - 1; i++)
                        if (i == _statisticsPage)
                          LayoutBuilder(
                            builder: (context, box) {
                              final label = destinations[i];
                              final measure = TextPainter(
                                text: TextSpan(
                                  text: label,
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelMedium,
                                ),
                                textDirection: Directionality.of(context),
                                maxLines: 1,
                              )..layout();
                              final maxScale =
                                  ((box.maxWidth - 2) / measure.width).clamp(
                                    1.0,
                                    3.0,
                                  );
                              measure.dispose();
                              return MediaQuery.withClampedTextScaling(
                                maxScaleFactor: maxScale,
                                child: NavigationDestination(
                                  icon: Icon(icons[i]),
                                  label: label,
                                ),
                              );
                            },
                          )
                        else
                          NavigationDestination(
                            icon: Icon(icons[i]),
                            label: destinations[i],
                          ),
                    ],
                  ),
            body: SafeArea(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (desktop)
                    Container(
                      width: OdinLayout.sidebarWidth,
                      decoration: BoxDecoration(
                        color: context.odin.surface,
                        border: Border(
                          right: BorderSide(color: context.odin.border),
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Column(
                        children: [
                          const SizedBox(height: 10),
                          Expanded(
                            child: ListView(
                              children: [
                                for (
                                  var i = 0;
                                  i < destinations.length - 1;
                                  i++
                                )
                                  nav(context, i),
                              ],
                            ),
                          ),
                          if (OdinLayout.windows) nav(context, _settingsPage),
                          const SizedBox(height: 12),
                        ],
                      ),
                    ),
                  Expanded(key: const ValueKey('Workspace'), child: activePage),
                ],
              ),
            ),
          );
        }

        final narrow = Builder(builder: (context) => frame(context, false));
        final wide = Builder(builder: (context) => frame(context, true));
        return LayoutBuilder(
          builder: (_, box) =>
              box.maxWidth >= OdinLayout.sidebarBreakpoint ? wide : narrow,
        );
      },
    ),
  );
  Widget nav(BuildContext context, int i) => Material(
    type: MaterialType.transparency,
    child: ListTile(
      selected: page == i,
      selectedTileColor: Theme.of(context).colorScheme.primary
          .withValues(alpha: .12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      leading: Icon(i == _settingsPage ? icons.last : icons[i]),
      title: Text(i == _settingsPage ? destinations.last : destinations[i]),
      onTap: () => navigate(i),
    ),
  );
  Widget content(BuildContext context, ReviewFacts facts, PageFrame frame) {
    final trackerData = facts.trackers;
    final today = localDay(widget.today);
    switch (page) {
      case 0:
        return TodayPage(
          widget.today,
          facts,
          workspace,
          actions,
          openDay,
          openTrackerDay: openTrackerDay,
          frame: frame,
        );
      case 1:
        return CalendarPage(
          calendarSelection,
          widget.today,
          facts,
          actions,
          workspace,
          frame: frame,
        );
      case 2:
        return TrackersPage(
          today,
          trackerData,
          widget.trackers,
          selectedDay: trackerDay,
          onDayChanged: (day) => setState(() => trackerDay = day),
          frame: frame,
        );
      case _statisticsPage:
        return InsightsPage(
          facts,
          widget.today,
          openDay,
          widget.tasks.db,
          openTrackerDay: openTrackerDay,
          frame: frame,
        );
      default:
        return Column(
          spacing: OdinLayout.gap,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Appearance(
              appearance,
              comfortable,
              completionStyle,
              change,
              interfaceScale: interfaceScale,
            ),
            BehaviorSettings(
              facts,
              workspace,
              widget.today,
              classic: classicStreaks,
              haptics: habitHaptics,
              save: change,
            ),
            DateTimeSettings(date, use24Hour, change),
            SettingsSection('Accessibility', [
              SettingSwitch(
                'Reduced motion',
                reducedMotion,
                (value) => change('reduced_motion', value ? 1 : 0),
              ),
            ]),
            SettingsSection(
              'Data & application',
              [
                SettingRow(
                  'ODIN',
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      OrbitLogo(appearance.accent, size: 28),
                      Text(
                        'Local storage',
                        style: TextStyle(color: context.odin.secondary),
                      ),
                    ],
                  ),
                ),
              ],
              more: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Local SQLite · ${demo ? 'Development' : 'Production'} workspace',
                  ),
                ),
              ],
            ),
          ],
        );
    }
  }
}
