import '../features/insights/insights.dart';
import '../features/progress/progress.dart';

import 'package:material_ui/material_ui.dart';

import '../core/day.dart';
import '../core/persistence/database.dart';
import '../features/calendar/calendar.dart';
import '../features/settings/appearance.dart';
import '../features/reviews/daily_review.dart';
import '../features/reviews/review_facts.dart';
import '../features/reviews/review_repository.dart';
import '../features/reviews/review_schedule.dart';
import '../features/reviews/review_workspace.dart';
import '../features/reviews/weekly_review.dart';
import '../features/reviews/welcome.dart';

import '../features/tasks/task_panel.dart';
import '../features/tasks/task_repository.dart';
import '../features/today/dashboard.dart';
import '../features/trackers/day_menu.dart';

import '../features/trackers/tracker_repository.dart';
import '../features/trackers/trackers.dart';
import 'obsidian.dart';
import 'date_time.dart';
import 'layout.dart';

const destinations = [
  'Today',
  'Calendar',
  'Trackers',
  'Insights',
  'Progress',
  'Settings',
];
const icons = [
  Icons.today_outlined,
  Icons.calendar_month_outlined,
  Icons.checklist_outlined,
  Icons.bar_chart_outlined,
  Icons.trending_up,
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
    super.key,
  });
  final DateTime today;
  final Environment environment;
  final TaskRepository tasks;
  final TrackerRepository trackers;
  final Map<String, int> preferences;
  final Future<void> Function(String, int) save;
  @override
  State<OdinApp> createState() => _OdinAppState();
}

class _OdinAppState extends State<OdinApp> {
  int page = 0;
  late DateTime selected = localDay(widget.today);
  late int accent = widget.preferences['accent'] ?? accents['Emerald']!;
  late bool comfortable = widget.preferences['comfortable'] == 1;
  late int dateFormat = widget.preferences['date_format'] ?? 0;
  late bool use24Hour = widget.preferences['use_24_hour'] != 0;
  OdinDateFormat get date =>
      OdinDateFormat.values[dateFormat.clamp(
        0,
        OdinDateFormat.values.length - 1,
      )];
  bool get demo => widget.environment == Environment.development;
  late final workspace = ReviewWorkspace(
    widget.tasks,
    widget.trackers,
    ReviewRepository(widget.tasks.db),
  );
  late Stream<ReviewFacts> reviewData = workspace.observe(widget.today);
  late final actions = TaskActions(widget.tasks);
  final messages = GlobalKey<ScaffoldMessengerState>();
  Future<void> change(String name, int value) async {
    try {
      await widget.save(name, value);
      if (mounted) {
        setState(() {
          switch (name) {
            case 'accent':
              accent = value;
            case 'comfortable':
              comfortable = value == 1;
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

  void openDay(DateTime d) => setState(() {
    selected = d;
    page = 1;
  });
  @override
  Widget build(BuildContext context) => MaterialApp(
    scrollBehavior: const OdinScrollBehavior(),
    title: 'ODIN',
    localizationsDelegates: [OdinDateDelegate(date)],
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: use24Hour),
      child: NotificationListener<OverscrollIndicatorNotification>(
        onNotification: (notification) {
          notification.disallowIndicator();
          return true;
        },
        child: child!,
      ),
    ),
    debugShowCheckedModeBanner: false,
    scaffoldMessengerKey: messages,
    theme: obsidian(Color(accent), comfortable),
    home: StreamBuilder<ReviewFacts>(
      stream: reviewData,
      builder: (context, snapshot) {
        final facts = snapshot.data;
        final today = localDay(widget.today);
        final rest = facts?.trackers.conditions(today).rest;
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
          return Scaffold(
            bottomNavigationBar: desktop || page == 5
                ? null
                : NavigationBar(
                    selectedIndex: page,
                    onDestinationSelected: (i) => setState(() => page = i),
                    destinations: [
                      for (var i = 0; i < 5; i++)
                        NavigationDestination(
                          icon: Icon(icons[i]),
                          label: destinations[i],
                        ),
                    ],
                  ),
            body: SafeArea(
              child: Row(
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
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 24,
                              horizontal: 6,
                            ),
                            child: Row(
                              children: [
                                OrbitLogo(Color(accent)),
                                const SizedBox(width: 12),
                                const Text(
                                  'ODIN',
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 2,
                                  ),
                                ),
                              ],
                            ),
                          ),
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
                    child: SingleChildScrollView(
                      key: ValueKey(page),
                      padding: EdgeInsets.all(
                        desktop
                            ? OdinLayout.desktopInset
                            : OdinLayout.compactInset,
                      ),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: [0, 1, 3].contains(page)
                                ? OdinLayout.dashboardWidth
                                : OdinLayout.readingWidth,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!desktop)
                                Row(
                                  children: [
                                    OrbitLogo(Color(accent), size: 30),
                                    const SizedBox(width: 8),
                                    const Text(
                                      'ODIN',
                                      style: TextStyle(
                                        letterSpacing: 2,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const Spacer(),
                                    IconButton(
                                      tooltip: page == 5
                                          ? 'Back to Today'
                                          : 'Settings',
                                      icon: Icon(
                                        page == 5 ? Icons.close : icons[5],
                                      ),
                                      onPressed: () => setState(
                                        () => page = page == 5 ? 0 : 5,
                                      ),
                                    ),
                                  ],
                                ),
                              Row(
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
                                  if (demo)
                                    const Text(
                                      'Development workspace',
                                      style: TextStyle(
                                        color: secondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                ],
                              ),
                              if (page == 0)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        MaterialLocalizations.of(context)
                                            .formatFullDate(today),
                                        style: const TextStyle(
                                          color: secondary,
                                        ),
                                      ),
                                    ),
                                    if (facts != null && !snapshot.hasError)
                                      DayMenu(
                                        day: today,
                                        today: today,
                                        rest: rest,
                                        repository: widget.trackers,
                                      ),
                                    if (facts != null && !snapshot.hasError)
                                      IconButton(
                                        tooltip: 'Open daily review',
                                        icon: const Icon(
                                          Icons.article_outlined,
                                        ),
                                        onPressed: () => openDailyReview(
                                          context,
                                          workspace,
                                          today,
                                          widget.today,
                                        ),
                                      ),
                                  ],
                                ),
                              if (page == 0 && rest != null)
                                Text(
                                  rest.label,
                                  style: const TextStyle(color: secondary),
                                ),
                              const SizedBox(height: 20),
                              activePage,
                            ],
                          ),
                        ),
                      ),
                    ),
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
      onTap: () => setState(() => page = i),
    ),
  );
  Widget content(BuildContext context, ReviewFacts facts) {
    final plan = facts.tasks;
    final trackerData = facts.trackers;
    final summary = Summary(plan, widget.today);
    final board = ActivityBoard(plan, widget.today, openDay);
    final today = localDay(widget.today);
    switch (page) {
      case 0:
        final day = localDay(widget.today);
        final streak = facts.consistency(today);
        final offer = ReviewSchedule(facts.history.preferences)
            .previousDraft(widget.today, facts);
        final tasks = TaskPanel(
          day,
          plan.on(day),
          actions,
          key: ValueKey('today-$day'),
        );
        return Column(
          children: [
            WelcomeAnchor(
              widget.today,
              facts,
              workspace,
              openDay,
              key: ValueKey('welcome-${dayKey(today)}'),
            ),
            summary,
            const SizedBox(height: OdinLayout.gap),
            if (offer != null)
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonal(
                  onPressed: () =>
                      openDailyReview(context, workspace, offer, widget.today),
                  child: const Text('Review yesterday'),
                ),
              ),
            PanelPair(
              tasks,
              TrackerPanel(
                day: today,
                today: today,
                data: trackerData,
                repository: widget.trackers,
                onToday: true,
              ),
            ),
            const SizedBox(height: OdinLayout.gap),
            PanelPair(
              board,
              DailyReviewCard(day, widget.today, facts, workspace),
            ),
            const SizedBox(height: OdinLayout.gap),
            Panel(
              'Weekly planning & review',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Review streak ${streak.current} · Best ${streak.best}'),
                  WeeklyReviewLinks(widget.today, workspace),
                ],
              ),
            ),
          ],
        );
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
        return InsightsPage(plan, widget.today, openDay);
      case 4:
        return ProgressPage(demo);
      default:
        return Column(
          children: [
            Appearance(accent, comfortable, change),
            const SizedBox(height: OdinLayout.gap),
            DateTimeSettings(date, use24Hour, change),
            const SizedBox(height: OdinLayout.gap),
            ReviewReminderSettings(
              ReviewSchedule(facts.history.preferences),
              workspace.reviews,
            ),
            const SizedBox(height: 14),
            Panel(
              'Data & application',
              Text(
                '${demo ? 'Development' : 'Production'} workspace · Local SQLite',
              ),
            ),
          ],
        );
    }
  }
}
