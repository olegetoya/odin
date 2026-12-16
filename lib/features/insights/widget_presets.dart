import '../trackers/tracker.dart';
import 'analytics_widget.dart';

typedef WidgetPreset = ({
  String label,
  WidgetView view,
  WidgetMeasure measure,
  String description,
});

List<WidgetPreset> trackerPresets(WidgetSource source) {
  WidgetPreset preset(
    String label,
    WidgetView view,
    WidgetMeasure measure,
    String description,
  ) => (label: label, view: view, measure: measure, description: description);
  WidgetPreset metric(
    String label,
    WidgetMeasure measure,
    String description,
  ) => preset(label, WidgetView.metric, measure, description);
  WidgetPreset trend(String label, String description) =>
      preset(label, WidgetView.line, WidgetMeasure.average, description);
  WidgetPreset bars(String label, String description) =>
      preset(label, WidgetView.bar, WidgetMeasure.total, description);

  final kind = source.tracker?.kind;
  final minimum = kind == TrackerKind.minimum;
  final choices = switch (kind) {
    TrackerKind.daily || TrackerKind.weekly => [
      metric(
        'Completion rate',
        WidgetMeasure.rate,
        source.tracker!.kind == TrackerKind.weekly
            ? 'Share of eligible weekly goals reached'
            : 'Share of eligible days completed',
      ),
      metric(
        'Total completions',
        source.tracker!.kind == TrackerKind.weekly
            ? WidgetMeasure.individualCompletions
            : WidgetMeasure.positive,
        'Number of completed marks',
      ),
      metric(
        'Current streak',
        WidgetMeasure.currentStreak,
        source.tracker!.kind == TrackerKind.weekly
            ? 'Consecutive weeks'
            : 'Consecutive days',
      ),
    ],
    TrackerKind.duration => [
      metric('Total duration', WidgetMeasure.total, 'Total recorded duration'),
      bars('Duration over time', 'Recorded duration by period'),
      metric(
        'Average duration',
        WidgetMeasure.average,
        'Average recorded duration',
      ),
    ],
    TrackerKind.counter => [
      metric('Total count', WidgetMeasure.total, 'Total recorded count'),
      bars('Count over time', 'Recorded counts by period'),
      metric('Average count', WidgetMeasure.average, 'Average recorded count'),
    ],
    TrackerKind.numeric => [
      trend('Value over time', 'Recorded values by period'),
      metric(
        'Last recorded value',
        WidgetMeasure.latest,
        'Most recent recorded value',
      ),
      metric('Average value', WidgetMeasure.average, 'Average recorded value'),
    ],
    TrackerKind.rating => [
      trend('Rating over time', 'Recorded ratings by period'),
      metric(
        'Average rating',
        WidgetMeasure.average,
        'Average recorded rating',
      ),
    ],
    TrackerKind.time => [
      trend('Time over time', 'Recorded local time by period'),
      metric(
        'Average time',
        WidgetMeasure.average,
        'Average local time of recorded values',
      ),
    ],
    TrackerKind.limit || TrackerKind.minimum => [
      trend(
        'Value over time',
        'Line chart · Show ${kind!.label.toLowerCase()} line',
      ),
      metric(
        source.measureLabel(WidgetMeasure.limitRate),
        WidgetMeasure.limitRate,
        minimum
            ? 'Share of recorded days meeting the minimum'
            : 'Share of recorded days within limit',
      ),
      metric(
        'Current streak',
        WidgetMeasure.currentStreak,
        minimum ? 'Consecutive days meeting the minimum' : 'Days within limit',
      ),
      if (minimum)
        metric(
          'Best streak',
          WidgetMeasure.bestStreak,
          'Longest run of days meeting the minimum',
        ),
    ],
    null => [
      metric('Total', WidgetMeasure.total, 'Total across matched dates'),
      metric('Average', WidgetMeasure.average, 'Average across matched dates'),
      trend('Value over time', 'Average value by period'),
    ],
  };
  return [
    for (final item in choices)
      if (source.views.contains(item.view) &&
          source.measures(item.view).contains(item.measure))
        item,
  ];
}

bool isCanonicalWidgetPreset(
  AnalyticsWidgetDefinition definition,
  WidgetSource? source,
) =>
    source != null &&
    trackerPresets(source).any(
      (preset) =>
          definition.presetKey ==
          '${source.id}:${preset.view.name}:${preset.measure.name}',
    );
