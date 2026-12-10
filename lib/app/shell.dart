import '../features/insights/insights.dart';
import '../features/goals/goals_page.dart';
import '../features/goals/goal_repository.dart';
import '../features/insights/statistics.dart';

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
import '../features/trackers/tracker.dart';
import '../features/trackers/day_conditions.dart';
import 'obsidian.dart';
import 'completion_checkbox.dart';
import 'date_time.dart';
import 'layout.dart';

const destinations = [
  'Today',
  'Calendar',
  'Trackers',
  'Statistics',
  'Goals',
  'Settings',
];
const icons = [
  Icons.today_outlined,
  Icons.calendar_month_outlined,
  Icons.checklist_outlined,
  Icons.bar_chart_outlined,
  Icons.adjust,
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
  late DateTime selected = localDay(widget.today);
  late int accent = widget.preferences['accent'] ?? accents['Emerald']!;
  late bool comfortable = widget.preferences['comfortable'] == 1;
  late var completionStyle = CompletionStyle.fromPreference(
    widget.preferences[completionStylePreference],
  );
  late int dateFormat = widget.preferences['date_format'] ?? 0;
  late bool use24Hour = widget.preferences['use_24_hour'] != 0;
  late bool classicStreaks = widget.preferences['classic_streaks'] == 1;
  late bool habitHaptics = widget.preferences['habit_haptics'] != 0;
  late bool reducedMotion = widget.preferences['reduced_motion'] == 1;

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
            case 'accent':
              accent = value;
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
          }
        });
      }
    } catch (_) {
      messages.currentState?.showSnackBar(
        const SnackBar(content: Text('Could not save the setting. Try again.')),
      );
    }
  }

  void navigate(int destination, {DateTime? day}) => setState(() {
    if (day != null) {
      selected = localDay(day);
    } else if (page != destination && (page == 1 || destination == 1)) {
      selected = localDay(widget.today);
    }
    page = destination;
  });

  void openDay(DateTime day) => navigate(1, day: day);

  @override
  void didUpdateWidget(OdinApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (localDay(widget.today) != localDay(oldWidget.today)) {
      reviewData = workspace.observe(widget.today);
      if (page != 1) selected = localDay(widget.today);
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    scrollBehavior: const OdinScrollBehavior(),
    title: 'ODIN',
    localizationsDelegates: [OdinDateDelegate(date)],
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        alwaysUse24HourFormat: use24Hour,
        disableAnimations:
            reducedMotion || MediaQuery.disableAnimationsOf(context),
      ),
      child: NotificationListener<OverscrollIndicatorNotification>(
        onNotification: (notification) {
          notification.disallowIndicator();
          return true;
        },
        child: CompletionStyleScope(
          completionStyle,
          child: HabitPresentation(
            classic: classicStreaks,
            haptics: habitHaptics,
            child: child!,
          ),
        ),
      ),
    ),
    debugShowCheckedModeBanner: false,
    scaffoldMessengerKey: messages,
    theme: obsidian(Color(accent), comfortable),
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
        final activePage = snapshot.hasError
            ? Panel(
                'Local storage',
                TextButton(
                  onPressed: () => setState(
                    () => reviewData = workspace.observe(widget.today),
                  ),
                  child: const Text('Could not load local data. Retry'),
                ),
              )
            : facts == null
            ? const Center(child: CircularProgressIndicator())
            : content(context, facts);
        Widget frame(BuildContext context, bool desktop) {
          final inset = desktop
              ? OdinLayout.desktopInset
              : OdinLayout.compactInset;
          final fixedHeader = !OdinLayout.windows;
          Widget pageWidth(Widget child) => page == 5
              ? Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: SizedBox(width: double.infinity, child: child),
                  ),
                )
              : child;
          final header = Row(
            children: [
              Expanded(
                child: Text(
                  destinations[page],
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 30,
                  ),
                ),
              ),
              if (demo && desktop && page != 5)
                const Padding(
                  padding: EdgeInsets.only(right: 10),
                  child: Text(
                    'Development workspace',
                    style: TextStyle(color: secondary, fontSize: 12),
                  ),
                ),
              if (page == 2 &&
                  facts != null &&
                  freezeEnabled(facts.history.preferences))
                StreakFreezeButton(
                  facts.trackers,
                  widget.trackers,
                  day: widget.today,
                  compact: !desktop,
                ),
              if (!desktop)
                IconButton(
                  tooltip: page == 5 ? 'Back to Today' : 'Settings',
                  icon: Icon(page == 5 ? Icons.close : icons[5]),
                  onPressed: () => navigate(page == 5 ? 0 : 5),
                ),
            ],
          );
          final scroll = SingleChildScrollView(
            key: ValueKey(page),
            padding: EdgeInsets.all(inset),
            child: OdinWorkspace(
              child: pageWidth(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!fixedHeader) ...[
                      header,
                      SizedBox(height: page == 0 ? 6 : 20),
                    ],
                    activePage,
                  ],
                ),
              ),
            ),
          );
          return Scaffold(
            bottomNavigationBar: desktop || page == 5
                ? null
                : NavigationBar(
                    selectedIndex: page,
                    onDestinationSelected: navigate,
                    destinations: [
                      for (var i = 0; i < 5; i++)
                        if (i == 3)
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
                      decoration: const BoxDecoration(
                        color: surface,
                        border: Border(right: BorderSide(color: border)),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Column(
                        children: [
                          const SizedBox(height: 10),
                          Expanded(
                            child: ListView(
                              children: [
                                for (var i = 0; i < 5; i++) nav(context, i),
                              ],
                            ),
                          ),
                          nav(context, 5),
                          const SizedBox(height: 12),
                        ],
                      ),
                    ),
                  Expanded(
                    key: const ValueKey('Workspace'),
                    child: fixedHeader
                        ? Column(
                            children: [
                              Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: inset,
                                  vertical: 6,
                                ),
                                decoration: const BoxDecoration(
                                  color: background,
                                  border: Border(
                                    bottom: BorderSide(color: border),
                                  ),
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
                          )
                        : scroll,
                  ),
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
      leading: Icon(icons[i]),
      title: Text(destinations[i]),
      onTap: () => navigate(i),
    ),
  );
  Widget content(BuildContext context, ReviewFacts facts) {
    final trackerData = facts.trackers;
    final today = localDay(widget.today);
    switch (page) {
      case 0:
        return TodayPage(widget.today, facts, workspace, actions, openDay);
      case 1:
        return CalendarPage(
          selected,
          widget.today,
          facts,
          openDay,
          actions,
          workspace,
        );
      case 2:
        return TrackersPage(today, trackerData, widget.trackers, openDay);
      case 3:
        return InsightsPage(facts, widget.today, openDay, widget.tasks.db);
      case 4:
        return GoalsPage(
          goalRepository,
          Statistics.cached(facts, widget.today),
          widget.today,
        );
      default:
        return Column(
          spacing: OdinLayout.gap,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Appearance(accent, comfortable, completionStyle, change),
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
                const SettingRow(
                  'ODIN',
                  Text('Local storage', style: TextStyle(color: secondary)),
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
