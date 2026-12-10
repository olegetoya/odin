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
  WidgetPreset trend(String label, WidgetMeasure measure, String description) =>
      preset(label, WidgetView.line, measure, description);

  final choices = switch (source.tracker?.kind) {
    TrackerKind.daily => [
      metric(
        'Completion rate',
        WidgetMeasure.rate,
        'Share of eligible days completed',
      ),
      metric(
        'Days completed',
        WidgetMeasure.positive,
        'Number of completed days',
      ),
      preset(
        'Activity Board',
        WidgetView.board,
        WidgetMeasure.rate,
        'Daily completions on a calendar',
      ),
    ],
    TrackerKind.weekly => [
      metric(
        'Weekly goals met',
        WidgetMeasure.positive,
        'Number of eligible weekly goals reached',
      ),
      preset(
        'Weekly progress chart',
        WidgetView.bar,
        WidgetMeasure.positive,
        'Weekly completions and targets',
      ),
    ],
    TrackerKind.duration => [
      metric('Total duration', WidgetMeasure.total, 'Total recorded duration'),
      metric(
        'Average duration',
        WidgetMeasure.average,
        'Average recorded duration',
      ),
      trend(
        'Duration over time',
        WidgetMeasure.total,
        'Recorded duration by period',
      ),
    ],
    TrackerKind.counter => [
      metric('Total count', WidgetMeasure.total, 'Total recorded count'),
      metric('Average count', WidgetMeasure.average, 'Average recorded count'),
      trend(
        'Count over time',
        WidgetMeasure.total,
        'Recorded counts by period',
      ),
    ],
    TrackerKind.numeric => [
      metric(
        'Latest value',
        WidgetMeasure.latest,
        'Most recent recorded value',
      ),
      metric('Average value', WidgetMeasure.average, 'Average recorded value'),
      trend(
        'Value over time',
        WidgetMeasure.average,
        'Average value by period',
      ),
    ],
    TrackerKind.rating => [
      metric(
        'Average rating',
        WidgetMeasure.average,
        'Average recorded rating',
      ),
      trend(
        'Rating over time',
        WidgetMeasure.average,
        'Average rating by period',
      ),
    ],
    TrackerKind.limit => [
      metric(
        'Within limit',
        WidgetMeasure.limitRate,
        'Share of records within the limit',
      ),
      trend(
        'Value over time',
        WidgetMeasure.average,
        'Average value by period',
      ),
    ],
    TrackerKind.time => [
      metric(
        'Average time',
        WidgetMeasure.average,
        'Average local time of recorded values',
      ),
      trend(
        'Time over time',
        WidgetMeasure.average,
        'Average local time by period',
      ),
    ],
    TrackerKind.text => [
      preset(
        'Journal',
        WidgetView.journal,
        WidgetMeasure.count,
        'Read recorded entries',
      ),
    ],
    TrackerKind.boolean => [
      metric(
        'Completion rate',
        WidgetMeasure.rate,
        'Share of eligible days marked',
      ),
      preset(
        'Activity Board',
        WidgetView.board,
        WidgetMeasure.rate,
        'Daily marks on a calendar',
      ),
    ],
    null => [
      metric('Total', WidgetMeasure.total, 'Total across matched dates'),
      metric('Average', WidgetMeasure.average, 'Average across matched dates'),
      trend(
        'Value over time',
        WidgetMeasure.average,
        'Average value by period',
      ),
    ],
  };
  return [
    for (final item in choices)
      if (source.views.contains(item.view) &&
          source.measures(item.view).contains(item.measure))
        item,
  ];
}
