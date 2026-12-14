import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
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

TextStyle metricTitleStyle(BuildContext context) => TextStyle(
  color: context.odin.secondary,
  fontSize: 14,
  fontWeight: FontWeight.w600,
);

TextStyle? metricValueStyle(BuildContext context) => Theme.of(context)
    .textTheme
    .headlineSmall
    ?.copyWith(
      color: Theme.of(context).colorScheme.primary,
      fontWeight: FontWeight.w600,
    );

const chartPlotHeight = 172.0;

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
    headerGap: 6,
    titleStyle: metricTitleStyle(context),
    Column(
      spacing: 6,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: metricValueStyle(context)),
        if (detail != null)
          Text(detail!, style: TextStyle(color: context.odin.secondary)),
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
    this.stepSeries = const {},
    this.fixedScale,
    this.movingSeries,
    super.key,
  });

  final List<String> labels;
  final List<ChartSeries> series;
  final ChartKind kind;
  final String unit;
  final String Function(double)? format;
  final bool compact, integralScale;
  final Object? selectionScope;
  final Set<int> stepSeries;
  final int? movingSeries;
  final (double, double)? fixedScale;

  @override
  State<DataChart> createState() => _DataChartState();
}

String shortNumber(double number) => number == number.roundToDouble()
    ? number.toStringAsFixed(0)
    : number.toStringAsFixed(2);

List<Color> chartColors(
  Color accent,
  int count, {
  OdinPalette palette = OdinPalette.dark,
  Set<int> limit = const {},
  int? moving,
}) {
  final neutral = palette.isLight ? palette.secondary : const Color(0xff949ba5);
  final candidates = palette.isLight
      ? [
          for (final index in [4, 5, 6, 2, 0, 1]) palette.preset(index),
        ]
      : const [
          Color(0xffe6ad49),
          Color(0xff53d5e6),
          Color(0xffe891bb),
          Color(0xffad9def),
          Color(0xff76d090),
          Color(0xff6598f2),
        ];
  double distance(Color a, Color b) => math.sqrt(
    math.pow(a.r - b.r, 2) + math.pow(a.g - b.g, 2) + math.pow(a.b - b.b, 2),
  );
  final reserved = [accent, if (limit.isNotEmpty) neutral];
  Color choose() {
    final color = candidates.firstWhere(
      (color) => reserved.every((existing) => distance(color, existing) > .26),
      orElse: () => candidates.reduce(
        (a, b) =>
            reserved.map((color) => distance(a, color)).reduce(math.min) >
                reserved.map((color) => distance(b, color)).reduce(math.min)
            ? a
            : b,
      ),
    );
    reserved.add(color);
    return color;
  }

  final movingColor = moving == null ? null : choose();
  return [
    for (var i = 0; i < count; i++)
      if (i == 0)
        accent
      else if (limit.contains(i))
        neutral
      else if (i == moving)
        movingColor!
      else
        choose(),
  ];
}

class _DataChartState extends State<DataChart> {
  int? selected;
  Offset? _anchor;
  final _portal = OverlayPortalController();
  ScrollPosition? _scroll;
  double? _width;
  Size? _viewport;
  static const _left = 58.0;
  static const _right = 14.0;
  static const _top = 10.0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scroll = Scrollable.maybeOf(context)?.position;
    if (_scroll != scroll) {
      _scroll?.removeListener(_clear);
      _scroll = scroll;
      _scroll?.addListener(_clear);
    }
    final viewport = MediaQuery.sizeOf(context);
    if (_viewport != viewport || ModalRoute.isCurrentOf(context) == false) {
      _viewport = viewport;
      _resetDuringBuild();
    }
  }

  @override
  void dispose() {
    _scroll?.removeListener(_clear);
    super.dispose();
  }

  void _resetDuringBuild() {
    if (selected == null) return;
    selected = null;
    _anchor = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && selected == null && _portal.isShowing) _portal.hide();
    });
  }

  void _clear() {
    if (selected == null) return;
    setState(() {
      selected = null;
      _anchor = null;
    });
    _portal.hide();
  }

  void _select(int index, Offset global) {
    setState(() {
      selected = index;
      _anchor = global;
    });
    if (!_portal.isShowing) _portal.show();
  }

  @override
  void didUpdateWidget(DataChart oldWidget) {
    super.didUpdateWidget(oldWidget);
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
      _resetDuringBuild();
    }
  }

  String _seriesMarker(int index) {
    if (widget.stepSeries.contains(index)) return '\u00b7\u00b7\u00b7';
    if (widget.movingSeries == index) return '\u2013 \u2013';
    return '\u2501';
  }

  Widget _tooltip(
    BuildContext context,
    List<Color> colors,
    String Function(double) display,
  ) {
    final point = selected;
    final anchor = _anchor;
    if (point == null || anchor == null) return const SizedBox.shrink();
    final viewport =
        Overlay.of(context).context.findRenderObject() as RenderBox;
    return Positioned.fill(
      child: IgnorePointer(
        child: CustomSingleChildLayout(
          delegate: _ChartTooltipPosition(viewport.globalToLocal(anchor)),
          child: Material(
            key: const ValueKey('chart-tooltip'),
            color: context.odin.raised,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(6),
              side: BorderSide(color: context.odin.border),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    widget.labels[point] +
                        (widget.kind == ChartKind.histogram &&
                                widget.unit.isNotEmpty
                            ? ' ${widget.unit}'
                            : ''),
                    style: TextStyle(
                      color: context.odin.secondary,
                      fontSize: 12,
                    ),
                  ),
                  for (final (index, row) in widget.series.indexed)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 5,
                      children: [
                        ExcludeSemantics(
                          child: Text(
                            _seriesMarker(index),
                            style: TextStyle(
                              color: colors[index % colors.length],
                              fontSize: 12,
                            ),
                          ),
                        ),
                        Flexible(
                          child: Text(
                            '${row.name}: ${row.values[point] == null ? 'N/A' : display(row.values[point]!)}'
                            '${row.values[point] != null && widget.kind != ChartKind.histogram && widget.unit.isNotEmpty && widget.format == null ? ' ${widget.unit}' : ''}',
                            style: TextStyle(
                              color: context.odin.text,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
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
    final colors = chartColors(
      accent,
      widget.series.length,
      palette: context.odin,
      limit: widget.stepSeries,
      moving: widget.movingSeries,
    );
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
    final point = selected;
    if (widget.fixedScale case (final floor, final ceiling)) {
      min = floor;
      max = ceiling;
      steps = 3;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            if (_width != box.maxWidth) {
              _width = box.maxWidth;
              _resetDuringBuild();
            }
            final plotWidth = math.max(1.0, box.maxWidth - _left - _right);
            int indexAt(Offset position) {
              final ratio = (position.dx / plotWidth).clamp(0, 1);
              return bars
                  ? (ratio * widget.labels.length).floor().clamp(
                      0,
                      widget.labels.length - 1,
                    )
                  : (ratio * (widget.labels.length - 1)).round();
            }

            return OverlayPortal(
              controller: _portal,
              overlayChildBuilder: (context) =>
                  _tooltip(context, colors, display),
              child: SizedBox(
                height: chartPlotHeight,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _ChartPaint(
                          widget.series,
                          min,
                          max,
                          colors,
                          bars,
                          selected,
                          display,
                          steps,
                          widget.stepSeries,
                          widget.movingSeries,
                          context.odin,
                        ),
                      ),
                    ),
                    Positioned(
                      top: _top,
                      bottom: _top,
                      left: _left,
                      right: _right,
                      child: Focus(
                        onFocusChange: (focused) {
                          if (!focused) _clear();
                        },
                        onKeyEvent: (node, event) {
                          if (event is KeyUpEvent) {
                            return KeyEventResult.ignored;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.escape) {
                            _clear();
                            return KeyEventResult.handled;
                          }
                          final next = switch (event.logicalKey) {
                            LogicalKeyboardKey.arrowRight => 1,
                            LogicalKeyboardKey.arrowLeft => -1,
                            _ => 0,
                          };
                          if (next == 0) return KeyEventResult.ignored;
                          final index =
                              ((selected ??
                                          (next > 0
                                              ? -1
                                              : widget.labels.length)) +
                                      next)
                                  .clamp(0, widget.labels.length - 1);
                          final render =
                              node.context!.findRenderObject() as RenderBox;
                          final ratio = widget.labels.length == 1
                              ? .5
                              : index / (widget.labels.length - 1);
                          _select(
                            index,
                            render.localToGlobal(Offset(plotWidth * ratio, 55)),
                          );
                          return KeyEventResult.handled;
                        },
                        child: Semantics(
                          label:
                              'Chart, ${widget.labels.length} points. Use arrow keys to inspect.',
                          value: point == null
                              ? 'No selected point'
                              : '${widget.labels[point]}: ${widget.series.map((s) => '${s.name} ${s.values[point] == null ? 'N/A' : display(s.values[point]!)}').join(', ')}',
                          increasedValue:
                              widget.labels[((point ?? -1) + 1).clamp(
                                0,
                                widget.labels.length - 1,
                              )],
                          decreasedValue:
                              widget.labels[((point ?? 1) - 1).clamp(
                                0,
                                widget.labels.length - 1,
                              )],
                          onIncrease: () {
                            final render =
                                context.findRenderObject() as RenderBox;
                            _select(
                              ((selected ?? -1) + 1).clamp(
                                0,
                                widget.labels.length - 1,
                              ),
                              render.localToGlobal(const Offset(_left, 48)),
                            );
                          },
                          onDecrease: () {
                            final render =
                                context.findRenderObject() as RenderBox;
                            _select(
                              ((selected ?? 1) - 1).clamp(
                                0,
                                widget.labels.length - 1,
                              ),
                              render.localToGlobal(const Offset(_left, 48)),
                            );
                          },
                          child: TapRegion(
                            onTapOutside: (_) => _clear(),
                            child: MouseRegion(
                              onHover: (event) {
                                if (event.kind == PointerDeviceKind.mouse) {
                                  _select(
                                    indexAt(event.localPosition),
                                    event.position,
                                  );
                                }
                              },
                              onExit: (event) {
                                if (event.kind == PointerDeviceKind.mouse) {
                                  _clear();
                                }
                              },
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                supportedDevices: const {
                                  PointerDeviceKind.touch,
                                  PointerDeviceKind.stylus,
                                },
                                onTapUp: (event) {
                                  final index = indexAt(event.localPosition);
                                  if (selected == index) {
                                    _clear();
                                  } else {
                                    _select(index, event.globalPosition);
                                  }
                                },
                                onHorizontalDragStart: (event) => _select(
                                  indexAt(event.localPosition),
                                  event.globalPosition,
                                ),
                                onHorizontalDragUpdate: (event) => _select(
                                  indexAt(event.localPosition),
                                  event.globalPosition,
                                ),
                                onHorizontalDragCancel: _clear,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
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
                style: TextStyle(color: context.odin.secondary, fontSize: 11),
              ),
            ),
            if (widget.labels.length > 1)
              Expanded(
                child: Text(
                  widget.labels.last,
                  textAlign: TextAlign.end,
                  style: TextStyle(color: context.odin.secondary, fontSize: 11),
                ),
              ),
          ],
        ),
        if (!widget.compact || widget.series.length > 1)
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              if (widget.unit.isNotEmpty)
                Text(
                  widget.unit,
                  style: TextStyle(color: context.odin.secondary, fontSize: 12),
                ),
              for (final (i, series) in widget.series.indexed)
                Text(
                  '${_seriesMarker(i)} ${series.name}',
                  style: TextStyle(
                    color: colors[i % colors.length],
                    fontSize: 12,
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _ChartTooltipPosition extends SingleChildLayoutDelegate {
  const _ChartTooltipPosition(this.anchor);
  final Offset anchor;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.min(320, math.max(0, constraints.maxWidth - 16)),
        maxHeight: math.max(0, constraints.maxHeight - 16),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    const gap = 12.0;
    final x = anchor.dx + gap + childSize.width <= size.width
        ? anchor.dx + gap
        : anchor.dx - gap - childSize.width;
    final y = anchor.dy - gap - childSize.height >= 8
        ? anchor.dy - gap - childSize.height
        : anchor.dy + gap;
    return Offset(
      x.clamp(8.0, math.max(8, size.width - childSize.width - 8)),
      y.clamp(8.0, math.max(8, size.height - childSize.height - 8)),
    );
  }

  @override
  bool shouldRelayout(_ChartTooltipPosition oldDelegate) =>
      anchor != oldDelegate.anchor;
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
    this.stepSeries,
    this.movingSeries,
    this.palette,
  );
  final List<ChartSeries> series;
  final OdinPalette palette;
  final double min, max;
  final List<Color> colors;
  final bool bars;
  final int steps;
  final Set<int> stepSeries;
  final int? movingSeries;
  final int? selected;
  final String Function(double) format;

  @override
  void paint(Canvas canvas, Size size) {
    const left = _DataChartState._left;
    final width = math.max(1.0, size.width - left - _DataChartState._right);
    const top = _DataChartState._top;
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
    final grid = Paint()..color = palette.border;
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
          style: TextStyle(fontSize: 10, color: palette.secondary),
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
    if (!bars && selected != null) {
      canvas.drawLine(
        Offset(x(selected!), top),
        Offset(x(selected!), top + height),
        Paint()..color = palette.secondary.withValues(alpha: .5),
      );
    }
    for (final (seriesIndex, points) in series.indexed) {
      final paint = Paint()
        ..color = colors[seriesIndex % colors.length]
        ..strokeWidth = 1.8;
      final color = paint.color;
      final step = stepSeries.contains(seriesIndex);
      final moving = movingSeries == seriesIndex;
      void dashed(Offset from, Offset to) {
        final delta = to - from;
        final length = delta.distance;
        if (length == 0) return;
        for (var start = 0.0; start < length; start += moving ? 15 : 6) {
          canvas.drawLine(
            from + delta * (start / length),
            from +
                delta *
                    (math.min(start + (moving ? 10 : 2.5), length) / length),
            paint,
          );
        }
      }

      Offset? last;
      for (final (i, value) in points.values.indexed) {
        if (value == null) {
          last = null;
          continue;
        }
        final point = Offset(x(i), y(value));
        if (bars) {
          paint.color = selected == i
              ? Color.lerp(color, palette.text, .45)!
              : color;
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
        } else if (step) {
          if (last != null) {
            final corner = Offset(point.dx, last.dy);
            dashed(last, corner);
            dashed(corner, point);
          }
          final isolated =
              last == null && (i + 1 == count || points.values[i + 1] == null);
          if (selected == i || isolated) canvas.drawCircle(point, 3, paint);
          last = point;
        } else {
          if (last != null) {
            if (moving) {
              dashed(last, point);
            } else {
              canvas.drawLine(last, point, paint);
            }
          }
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
