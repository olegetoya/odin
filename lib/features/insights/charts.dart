import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/obsidian.dart';

enum ChartKind {
  line('Line'),
  bar('Bars'),
  histogram('Histogram'),
  cumulative('Cumulative');

  const ChartKind(this.label);
  final String label;
}

typedef ChartSeries = ({String name, List<double?> values});

class MetricCard extends StatelessWidget {
  const MetricCard(
    this.label,
    this.value, {
    this.detail,
    this.titleAction,
    this.compact = false,
    super.key,
  });
  final String label, value;
  final String? detail;
  final bool compact;
  final Widget? titleAction;

  @override
  Widget build(BuildContext context) => Panel(
    label,
    titleAction: titleAction,
    headerGap: compact ? 4 : 14,
    titleStyle: compact
        ? const TextStyle(color: secondary, fontSize: 14)
        : null,
    Column(
      spacing: 4,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style:
              (compact
                      ? Theme.of(context).textTheme.headlineMedium
                      : Theme.of(context).textTheme.headlineSmall)
                  ?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: compact ? FontWeight.w600 : null,
                  ),
        ),
        if (detail != null)
          Text(detail!, style: const TextStyle(color: secondary)),
      ],
    ),
  );
}

class DataChart extends StatefulWidget {
  const DataChart(
    this.labels,
    this.series, {
    this.kind = ChartKind.line,
    this.unit = '',
    this.format,
    this.compact = false,
    this.integralScale = false,
    this.selectionScope,
    super.key,
  });

  final List<String> labels;
  final List<ChartSeries> series;
  final ChartKind kind;
  final String unit;
  final String Function(double)? format;
  final bool compact, integralScale;
  final Object? selectionScope;

  @override
  State<DataChart> createState() => _DataChartState();
}

String shortNumber(double number) => number == number.roundToDouble()
    ? number.toStringAsFixed(0)
    : number.toStringAsFixed(2);

class _DataChartState extends State<DataChart> {
  int? chosen, hovered;
  int? get selected => hovered ?? chosen;
  static const _left = 58.0;
  static const _right = 14.0;

  @override
  void didUpdateWidget(DataChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (selected == null) return;
    if (widget.kind != oldWidget.kind ||
        widget.unit != oldWidget.unit ||
        widget.selectionScope != oldWidget.selectionScope ||
        !listEquals(widget.labels, oldWidget.labels) ||
        widget.series.length != oldWidget.series.length ||
        widget.series.indexed.any((entry) {
          final old = oldWidget.series[entry.$1];
          return entry.$2.name != old.name ||
              !listEquals(entry.$2.values, old.values);
        })) {
      chosen = hovered = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final values = widget.series
        .expand((series) => series.values.whereType<double>())
        .toList();
    if (values.isEmpty) {
      return const Text('No recorded values for this period.');
    }
    final accent = Theme.of(context).colorScheme.primary;
    final colors = [
      accent,
      const Color(0xffaebfdf),
      const Color(0xffe6ad49),
      const Color(0xffdb9bc1),
    ];
    final low = values.reduce(math.min);
    final high = values.reduce(math.max);
    final bars =
        widget.kind == ChartKind.bar || widget.kind == ChartKind.histogram;
    var min = bars
        ? math.min(0.0, low)
        : low == high
        ? low - .5
        : low;
    final ceiling = bars ? math.max(0.0, high) : high;
    var max = ceiling == min ? min + 1 : ceiling;
    var steps = 4;
    if (widget.integralScale || widget.kind == ChartKind.histogram) {
      final stride = math.max(1, ((max - min) / steps).ceil());
      min = (min / stride).floorToDouble() * stride;
      max = math.max(min + stride, (max / stride).ceilToDouble() * stride);
      steps = ((max - min) / stride).round();
    }
    final display = widget.format ?? shortNumber;
    final point = selected ?? widget.labels.length - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (!widget.compact && widget.unit.isNotEmpty)
          Text(widget.unit, style: const TextStyle(color: secondary)),
        LayoutBuilder(
          builder: (context, box) {
            int indexAt(Offset position) {
              final ratio =
                  ((position.dx - _left) /
                          math.max(1, box.maxWidth - _left - _right))
                      .clamp(0, 1);
              return bars
                  ? (ratio * widget.labels.length).floor().clamp(
                      0,
                      widget.labels.length - 1,
                    )
                  : (ratio * (widget.labels.length - 1)).round();
            }

            return Semantics(
              label: 'Chart, ${widget.labels.length} points',
              onTap: widget.compact
                  ? () => setState(() => chosen ??= point)
                  : null,
              child: MouseRegion(
                onHover: (event) {
                  if (event.kind != PointerDeviceKind.mouse || chosen != null) {
                    return;
                  }
                  final index = indexAt(event.localPosition);
                  if (hovered != index) setState(() => hovered = index);
                },
                onExit: (_) {
                  if (hovered != null) setState(() => hovered = null);
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  supportedDevices: const {
                    PointerDeviceKind.touch,
                    PointerDeviceKind.stylus,
                  },
                  onTapUp: (event) {
                    final index = indexAt(event.localPosition);
                    setState(() {
                      chosen = chosen == index ? null : index;
                      hovered = null;
                    });
                  },
                  child: CustomPaint(
                    size: Size(box.maxWidth, 172),
                    painter: _ChartPaint(
                      widget.series,
                      min,
                      max,
                      colors,
                      bars,
                      selected,
                      display,
                      steps,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                widget.labels.first,
                style: const TextStyle(color: secondary, fontSize: 11),
              ),
            ),
            if (widget.labels.length > 1)
              Expanded(
                child: Text(
                  widget.labels.last,
                  textAlign: TextAlign.end,
                  style: const TextStyle(color: secondary, fontSize: 11),
                ),
              ),
          ],
        ),
        if (!widget.compact || widget.series.length > 1)
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              for (final (i, series) in widget.series.indexed)
                Text(
                  '● ${series.name}',
                  style: TextStyle(
                    color: colors[i % colors.length],
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        if (!widget.compact || selected != null)
          Row(
            children: [
              Expanded(
                child: Text(
                  '${widget.labels[point]} · ${widget.series.map((s) {
                    final value = s.values[point];
                    return '${s.name} ${value == null ? '—' : display(value)}';
                  }).join(' · ')}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              IconButton(
                tooltip: 'Previous point',
                icon: const Icon(Icons.chevron_left, size: 18),
                onPressed: point == 0
                    ? null
                    : () => setState(() {
                        chosen = point - 1;
                        hovered = null;
                      }),
              ),
              IconButton(
                tooltip: 'Next point',
                icon: const Icon(Icons.chevron_right, size: 18),
                onPressed: point == widget.labels.length - 1
                    ? null
                    : () => setState(() {
                        chosen = point + 1;
                        hovered = null;
                      }),
              ),
            ],
          ),
      ],
    );
  }
}

class _ChartPaint extends CustomPainter {
  const _ChartPaint(
    this.series,
    this.min,
    this.max,
    this.colors,
    this.bars,
    this.selected,
    this.format,
    this.steps,
  );
  final List<ChartSeries> series;
  final double min, max;
  final List<Color> colors;
  final bool bars;
  final int steps;
  final int? selected;
  final String Function(double) format;

  @override
  void paint(Canvas canvas, Size size) {
    const left = _DataChartState._left;
    final width = math.max(1.0, size.width - left - _DataChartState._right);
    const top = 10.0;
    final height = size.height - 2 * top;
    final count = series.first.values.length;
    final spacing = width / math.max(1, bars ? count : count - 1);
    double x(int index) =>
        left +
        (bars
                ? index + .5
                : count == 1
                ? .5
                : index) *
            spacing;
    double y(double value) => top + (max - value) * height / (max - min);
    final grid = Paint()..color = border;
    for (var i = 0; i <= steps; i++) {
      final level = min + (max - min) * i / steps;
      canvas.drawLine(
        Offset(left, y(level)),
        Offset(left + width, y(level)),
        grid,
      );
      final label = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: format(level),
          style: const TextStyle(fontSize: 10, color: secondary),
        ),
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: left - 6);
      label.paint(
        canvas,
        Offset(left - label.width - 6, y(level) - label.height / 2),
      );
      label.dispose();
    }
    if (selected != null) {
      canvas.drawLine(
        Offset(x(selected!), top),
        Offset(x(selected!), top + height),
        Paint()..color = secondary.withValues(alpha: .5),
      );
    }
    for (final (seriesIndex, points) in series.indexed) {
      final paint = Paint()
        ..color = colors[seriesIndex % colors.length]
        ..strokeWidth = 1.8;
      Offset? last;
      for (final (i, value) in points.values.indexed) {
        if (value == null) {
          last = null;
          continue;
        }
        final point = Offset(x(i), y(value));
        if (bars) {
          final bar = spacing * .72 / series.length;
          final start = x(i) + bar * (seriesIndex - series.length / 2);
          final base = y(0);
          canvas.drawRect(
            Rect.fromLTRB(
              start,
              math.min(base, point.dy),
              start + bar * .9,
              math.max(base, point.dy),
            ),
            paint,
          );
        } else {
          if (last != null) canvas.drawLine(last, point, paint);
          canvas.drawCircle(
            point,
            selected == i
                ? 4
                : count < 100
                ? 2
                : 1,
            paint,
          );
          last = point;
        }
      }
    }
  }

  @override
  bool shouldRepaint(_ChartPaint oldDelegate) => true;
}
