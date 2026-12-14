import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'layout.dart';

enum PanelWidth {
  single('Single column'),
  wide('Two columns'),
  full('Full row');

  const PanelWidth(this.label);
  final String label;
}

enum CardFamily {
  metric,
  chart,
  todayPair,
  goal,
  solo;

  List<PanelWidth> widths(bool windows) => switch (this) {
    metric when windows => [PanelWidth.single, PanelWidth.wide],
    metric => [PanelWidth.single, PanelWidth.full],
    chart || goal when windows => [PanelWidth.wide, PanelWidth.full],
    todayPair when windows => [PanelWidth.wide],
    _ => [PanelWidth.full],
  };

  PanelWidth preference(PanelWidth width, bool windows) {
    final available = widths(windows);
    if (available.contains(width)) return width;
    if (this == metric) return available.last;
    return width == PanelWidth.single ? available.first : available.last;
  }
}

enum CardKind { panel, statistic, pin, goal, tracker }

typedef LayoutCardId = ({CardKind kind, String value});

String layoutId(LayoutCardId id) => '${id.kind.name}:${id.value}';

class LayoutCard {
  const LayoutCard({
    required this.id,
    required this.title,
    required this.child,
    this.family = CardFamily.solo,
    this.width = PanelWidth.full,
    this.minimumWidth = 0,
    this.actionWidth = 68,
    this.editable = true,
    this.action,
  });

  final LayoutCardId id;
  final String title;
  final CardFamily family;
  final PanelWidth width;
  final double minimumWidth, actionWidth;
  final bool editable;
  final Widget child;
  final Widget? action;
}

class LayoutPolicy {
  const LayoutPolicy(this.space, this.windows, this.scale);
  final double space, scale;
  final bool windows;

  double width(PanelWidth width) => switch (width) {
    PanelWidth.single when windows => (space - 3 * OdinLayout.gap) / 4,
    PanelWidth.single || PanelWidth.wide => (space - OdinLayout.gap) / 2,
    PanelWidth.full => space,
  };

  double effective(LayoutCard card, PanelWidth preference) {
    final desired = card.family.preference(preference, windows);
    final raw = width(desired);
    final minimum =
        switch (card.family) {
          CardFamily.metric => math.max(
            windows ? 174.0 : 139.0,
            card.minimumWidth,
          ),
          CardFamily.todayPair =>
            OdinLayout.pairBreakpoint / 2 - OdinLayout.gap / 2,
          CardFamily.chart || CardFamily.goal => 325.0,
          CardFamily.solo => 0.0,
        } *
        scale;
    if (raw >= minimum) return raw;
    if (windows &&
        desired == PanelWidth.single &&
        width(PanelWidth.wide) >= minimum) {
      return width(PanelWidth.wide);
    }
    return space;
  }

  List<PanelWidth> choices(LayoutCard card) {
    final seen = <double>{};
    return [
      for (final choice in card.family.widths(windows))
        if (seen.add(effective(card, choice))) choice,
    ];
  }

  List<List<({LayoutCard card, double width})>> rows(List<LayoutCard> cards) {
    final rows = <List<({LayoutCard card, double width})>>[];
    var used = 0.0;
    for (final card in cards) {
      final next = effective(card, card.width);
      if (rows.isEmpty ||
          rows.last.first.card.family != card.family ||
          used + OdinLayout.gap + next > space + .001) {
        rows.add([]);
        used = 0;
      }
      if (rows.last.isNotEmpty) used += OdinLayout.gap;
      rows.last.add((card: card, width: next));
      used += next;
    }
    return rows;
  }
}

List<T> swapLayoutCards<T>(List<T> baseline, T source, T target) {
  final preview = [...baseline];
  final from = preview.indexOf(source);
  final to = preview.indexOf(target);
  if (from >= 0 && to >= 0) {
    preview[from] = target;
    preview[to] = source;
  }
  return preview;
}

class LayoutDraft<T> {
  T? _beforeReset;
  bool get canUndoReset => _beforeReset != null;

  void reset(T snapshot) => _beforeReset = snapshot;

  T? undoReset() {
    final snapshot = _beforeReset;
    _beforeReset = null;
    return snapshot;
  }

  void clear() => _beforeReset = null;
}

/// The card uses the same header slot in both modes. Nested panels have their
/// own headers and do not inherit their parent's layout commands.
class LayoutCardControls extends InheritedWidget {
  const LayoutCardControls({
    required this.editing,
    required this.controls,
    this.actionWidth,
    this.compactHeader = false,
    required super.child,
    super.key,
  });

  final bool editing;
  final Widget? controls;
  final double? actionWidth;
  final bool compactHeader;

  static LayoutCardControls? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LayoutCardControls>();

  @override
  bool updateShouldNotify(LayoutCardControls oldWidget) =>
      editing != oldWidget.editing ||
      controls != oldWidget.controls ||
      actionWidth != oldWidget.actionWidth ||
      compactHeader != oldWidget.compactHeader;
}

class AdaptiveCardLayout extends StatefulWidget {
  const AdaptiveCardLayout(
    this.cards, {
    this.editing = false,
    this.enter,
    this.reorder,
    this.resize,
    this.enabled = true,
    super.key,
  });

  final List<LayoutCard> cards;
  final bool editing, enabled;
  final VoidCallback? enter;
  final ValueChanged<List<LayoutCardId>>? reorder;
  final void Function(LayoutCardId, PanelWidth)? resize;

  @override
  State<AdaptiveCardLayout> createState() => _AdaptiveCardLayoutState();
}

class _LayoutGesture {
  _LayoutGesture(this.id, this.start, this.baseline, this.bounds, this.sizes);
  final LayoutCardId id;
  final Offset start;
  final List<LayoutCardId> baseline;
  final Map<LayoutCardId, Rect> bounds;
  final List<PanelWidth>? sizes;
  LayoutCardId? target;
  PanelWidth? width;
  Offset? location;
  Offset? scrollLocation;
}

class _AdaptiveCardLayoutState extends State<AdaptiveCardLayout>
    with SingleTickerProviderStateMixin {
  final _key = GlobalKey();
  final _focus = FocusNode();
  late final _motion = AnimationController(vsync: this, value: 1);
  _LayoutGesture? _gesture;
  Timer? _scroll;
  late LayoutPolicy _policy;

  _RenderCards? get _render =>
      _key.currentContext?.findRenderObject() as _RenderCards?;

  @override
  void dispose() {
    _scroll?.cancel();
    _focus.dispose();
    _motion.dispose();
    super.dispose();
  }

  void _animate({bool resize = false}) {
    _render?.capture();
    _motion.duration = Duration(milliseconds: resize ? 260 : 220);
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.value = 1;
    } else {
      _motion.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(AdaptiveCardLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.editing && oldWidget.editing) {
      _gesture = null;
      _scroll?.cancel();
    }
    if (!listEquals(
          oldWidget.cards.map((card) => (card.id, card.width)).toList(),
          widget.cards.map((card) => (card.id, card.width)).toList(),
        ) &&
        _motion.isCompleted) {
      _animate();
    }
  }

  void _start(LayoutCard card, Offset position, {bool resize = false}) {
    final render = _render;
    if (!widget.enabled || _gesture != null || render == null) return;
    if (!widget.editing && widget.enter == null) return;
    if (!widget.editing) widget.enter!();
    final sizes = resize ? _policy.choices(card) : null;
    final gesture = _LayoutGesture(
      card.id,
      position,
      widget.cards.map((card) => card.id).toList(),
      render.bounds,
      sizes,
    );
    final rect = gesture.bounds[card.id];
    if (rect == null) return;
    gesture.scrollLocation = render.globalToLocal(position);
    if (sizes == null) {
      gesture.location = rect.topLeft;
      _scroll = Timer.periodic(const Duration(milliseconds: 16), _autoscroll);
    }
    _focus.requestFocus();
    setState(() => _gesture = gesture);
  }

  void _autoscroll(Timer timer) {
    final location = _gesture?.scrollLocation;
    final render = _render;
    final scroll = Scrollable.maybeOf(context);
    if (location == null || render == null || scroll == null) return;
    final viewport = scroll.context.findRenderObject();
    if (viewport is! RenderBox || !viewport.hasSize) return;
    final position = scroll.position;
    final global = _lastPointer ?? render.localToGlobal(location);
    final dy = viewport.globalToLocal(global).dy;
    const edge = 56.0;
    final bottom = position.viewportDimension - edge;
    final delta = dy < edge
        ? (dy - edge).clamp(-56, 0) / 5
        : dy > bottom
        ? (dy - bottom).clamp(0, 56) / 5
        : 0.0;
    final next = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (next != position.pixels) {
      position.jumpTo(next);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _gesture != null) _update(global);
      });
    }
  }

  Offset? _lastPointer;
  int? _gripPointer;

  void _update(Offset position) {
    final gesture = _gesture;
    final render = _render;
    if (gesture == null || render == null) return;
    _lastPointer = position;
    final sizes = gesture.sizes;
    if (sizes != null) {
      final card = widget.cards.firstWhere((item) => item.id == gesture.id);
      final original = _policy.effective(card, card.width);
      final requested =
          original +
          (position.dx - gesture.start.dx) /
              (render.localToGlobal(const Offset(1, 0)).dx -
                  render.localToGlobal(Offset.zero).dx);
      var chosen =
          gesture.width ??
          sizes.firstWhere(
            (choice) => _policy.effective(card, choice) == original,
          );
      for (final choice in sizes) {
        final next = _policy.effective(card, choice);
        final current = _policy.effective(card, chosen);
        if ((requested - next).abs() + 18 < (requested - current).abs()) {
          chosen = choice;
        }
      }
      if (_policy.effective(card, chosen) ==
          _policy.effective(card, gesture.width ?? card.width)) {
        return;
      }
      _animate(resize: true);
      setState(() => gesture.width = chosen);
      return;
    }
    final local = render.globalToLocal(position);
    final oldTarget = gesture.target;
    var target = oldTarget;
    if (oldTarget == null ||
        !gesture.bounds[oldTarget]!.inflate(5).contains(local)) {
      final hit = gesture.bounds.entries
          .where((entry) => entry.value.deflate(3).contains(local))
          .firstOrNull;
      if (hit != null) target = hit.key;
      final last = gesture.bounds[gesture.baseline.last];
      if (last != null && local.dy > last.bottom + 5) {
        target = gesture.baseline.last;
      }
    }
    if (target != oldTarget) _animate();
    setState(() {
      gesture.target = target;
      gesture.location =
          gesture.bounds[gesture.id]!.topLeft + local - gesture.scrollLocation!;
    });
  }

  void _release() {
    final active = _gesture;
    scheduleMicrotask(() {
      if (mounted && identical(active, _gesture)) _finish();
    });
  }

  void _finish({bool cancel = false}) {
    final gesture = _gesture;
    if (gesture == null) return;
    _scroll?.cancel();
    _lastPointer = null;
    _gripPointer = null;
    _animate(resize: gesture.sizes != null);
    setState(() => _gesture = null);
    if (cancel) return;
    if (gesture.width case final width?) {
      widget.resize?.call(gesture.id, width);
    } else if (gesture.target case final target? when target != gesture.id) {
      widget.reorder?.call(
        swapLayoutCards(gesture.baseline, gesture.id, target),
      );
    }
  }

  Widget _grip(LayoutCard card, int index) {
    void move(int delta) {
      final ids = widget.cards.map((item) => item.id).toList();
      final to = index + delta;
      if (to >= 0 && to < ids.length) {
        widget.reorder?.call(swapLayoutCards(ids, card.id, ids[to]));
      }
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => move(-1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => move(1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => move(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => move(1),
      },
      child: Focus(
        child: Semantics(
          container: true,
          label: 'Reorder ${card.title}',
          customSemanticsActions: {
            if (index > 0)
              const CustomSemanticsAction(label: 'Move earlier'): () =>
                  move(-1),
            if (index + 1 < widget.cards.length)
              const CustomSemanticsAction(label: 'Move later'): () => move(1),
          },
          child: Tooltip(
            message: 'Drag to reorder · Arrow keys when focused',
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: RawGestureDetector(
                gestures: {
                  EagerGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<
                        EagerGestureRecognizer
                      >(EagerGestureRecognizer.new, (_) {}),
                },
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (event) {
                    if (event.buttons != kPrimaryButton || _gesture != null) {
                      return;
                    }
                    _start(card, event.position);
                    if (_gesture != null) _gripPointer = event.pointer;
                  },
                  onPointerMove: (event) {
                    if (_gripPointer == event.pointer) _update(event.position);
                  },
                  onPointerUp: (event) {
                    if (_gripPointer == event.pointer) _release();
                  },
                  onPointerCancel: (event) {
                    if (_gripPointer == event.pointer) _finish(cancel: true);
                  },
                  child: const SizedBox(
                    width: 26,
                    height: 36,
                    child: Icon(Icons.drag_indicator, size: 19),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _resize(LayoutCard card) => Tooltip(
    message: 'Drag horizontally to resize ${card.title}',
    child: MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: (event) =>
            _start(card, event.globalPosition, resize: true),
        onHorizontalDragUpdate: (event) => _update(event.globalPosition),
        onHorizontalDragEnd: (_) => _release(),
        onHorizontalDragCancel: () => _finish(cancel: true),
        child: SizedBox.square(
          dimension: 32,
          child: CustomPaint(painter: _Corner(Theme.of(context).hintColor)),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _policy = LayoutPolicy(
        box.maxWidth,
        OdinLayout.windows,
        MediaQuery.textScalerOf(context).scale(14) / 14,
      );
      final gesture = _gesture;
      final cards = {for (final card in widget.cards) card.id: card};
      final ids = cards.keys.toList();
      final target = gesture?.target;
      final preview = gesture == null || target == null
          ? ids
          : swapLayoutCards(gesture.baseline, gesture.id, target);
      final rows = _policy.rows([
        for (final id in preview)
          if (cards[id] case final card?)
            if (id == gesture?.id && gesture?.width != null)
              LayoutCard(
                id: card.id,
                title: card.title,
                child: card.child,
                family: card.family,
                minimumWidth: card.minimumWidth,
                width: gesture!.width!,
              )
            else
              card,
      ]);
      return Focus(
        focusNode: _focus,
        onKeyEvent: (_, event) {
          if (_gesture == null ||
              event.logicalKey != LogicalKeyboardKey.escape) {
            return KeyEventResult.ignored;
          }
          _finish(cancel: true);
          return KeyEventResult.handled;
        },
        child: _Cards(
          key: _key,
          rows: [
            for (final row in rows)
              [for (final slot in row) (slot.card.id, slot.width)],
          ],
          motion: _motion,
          dragged: gesture?.location == null ? null : gesture?.id,
          floating: gesture?.location,
          accent: Theme.of(context).colorScheme.primary,
          lift: !MediaQuery.disableAnimationsOf(context),
          children: [
            for (final (index, card) in widget.cards.indexed)
              _CardSlot(
                key: ValueKey(card.id),
                id: card.id,
                child: LayoutCardControls(
                  editing: widget.editing,
                  actionWidth: card.actionWidth,
                  compactHeader: card.family == CardFamily.metric,
                  controls: widget.editing && widget.enabled
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [_grip(card, index), ?card.action],
                        )
                      : null,
                  child: Listener(
                    onPointerCancel: (_) => _finish(cancel: true),
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onLongPressStart:
                          card.editable &&
                              widget.enabled &&
                              ((!widget.editing && widget.enter != null) ||
                                  _gesture?.id == card.id)
                          ? (event) => _start(card, event.globalPosition)
                          : null,
                      onLongPressMoveUpdate: (event) =>
                          _update(event.globalPosition),
                      onLongPressEnd: (_) => _release(),
                      onLongPressCancel: () => _finish(cancel: true),
                      child: Stack(
                        clipBehavior: Clip.none,
                        fit: StackFit.passthrough,
                        children: [
                          card.child,
                          if (widget.editing &&
                              widget.enabled &&
                              widget.resize != null &&
                              _policy.choices(card).length > 1)
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: _resize(card),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _Corner extends CustomPainter {
  const _Corner(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    final corner = size.bottomRight(const Offset(-6, -6));
    for (final length in [5.0, 10.0, 15.0]) {
      canvas.drawLine(
        corner.translate(-length, 0),
        corner.translate(0, -length),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Corner oldDelegate) => oldDelegate.color != color;
}

class _SlotData extends ContainerBoxParentData<RenderBox> {
  LayoutCardId? id;
}

class _CardSlot extends ParentDataWidget<_SlotData> {
  const _CardSlot({required this.id, required super.child, super.key});
  final LayoutCardId id;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as _SlotData;
    if (data.id != id) {
      data.id = id;
      renderObject.parent?.markNeedsLayout();
    }
  }

  @override
  Type get debugTypicalAncestorWidgetClass => _Cards;
}

typedef _Slots = List<List<(LayoutCardId, double)>>;

class _Cards extends MultiChildRenderObjectWidget {
  const _Cards({
    required this.rows,
    required this.motion,
    required this.dragged,
    required this.floating,
    required this.accent,
    required this.lift,
    required super.children,
    super.key,
  });

  final _Slots rows;
  final Animation<double> motion;
  final LayoutCardId? dragged;
  final Offset? floating;
  final Color accent;
  final bool lift;

  @override
  _RenderCards createRenderObject(BuildContext context) =>
      _RenderCards(motion)..configure(rows, dragged, floating, accent, lift);

  @override
  void updateRenderObject(BuildContext context, _RenderCards renderObject) {
    renderObject.configure(rows, dragged, floating, accent, lift);
  }
}

class _RenderCards extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _SlotData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _SlotData> {
  _RenderCards(this.motion);
  final Animation<double> motion;
  _Slots _rows = [];
  LayoutCardId? _dragged;
  Offset? _floating;
  Color _accent = Colors.transparent;
  bool _lift = true;
  Map<LayoutCardId, Rect> bounds = {};
  Map<LayoutCardId, Rect> _before = {};
  double? _beforeHeight;

  void capture() {
    _beforeHeight = hasSize ? size.height : null;
    _before = {...bounds};
    if (_dragged case final id? when bounds.containsKey(id)) {
      _before[id] = _floating! & bounds[id]!.size;
    }
  }

  void configure(
    _Slots rows,
    LayoutCardId? dragged,
    Offset? floating,
    Color accent,
    bool lift,
  ) {
    final changed =
        _rows.length != rows.length ||
        _rows.indexed.any((row) => !listEquals(row.$2, rows[row.$1]));
    _rows = rows;
    _dragged = dragged;
    _floating = floating;
    _accent = accent;
    _lift = lift;
    if (changed) {
      markNeedsLayout();
    } else {
      markNeedsPaint();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    motion.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    motion.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _SlotData) child.parentData = _SlotData();
  }

  @override
  void performLayout() {
    final children = <LayoutCardId, RenderBox>{};
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if ((child.parentData! as _SlotData).id case final id?) {
        children[id] = child;
      }
    }
    final next = <LayoutCardId, Rect>{};
    final progress = Curves.easeOutCubic.transform(motion.value);
    var top = 0.0;
    for (final row in _rows) {
      var left = 0.0;
      var height = 0.0;
      for (final (id, width) in row) {
        final child = children[id]!;
        child.layout(
          BoxConstraints.tightFor(width: width),
          parentUsesSize: true,
        );
        height = math.max(height, child.size.height);
      }
      for (final (id, width) in row) {
        final child = children[id]!;
        final target = Offset(left, top) & Size(width, height);
        final previous = _before[id];
        final rect = previous == null
            ? target
            : Rect.lerp(previous, target, progress)!;
        final minimum = row.length > 1
            ? lerpDouble(previous?.height ?? height, height, progress)!
            : 0.0;
        if (child.size.width != rect.width || child.size.height < minimum) {
          child.layout(
            BoxConstraints(
              minWidth: rect.width,
              maxWidth: rect.width,
              minHeight: minimum,
            ),
            parentUsesSize: true,
          );
        }
        (child.parentData! as _SlotData).offset = rect.topLeft;
        next[id] = rect.topLeft & child.size;
        left += width + OdinLayout.gap;
      }
      top += height + OdinLayout.gap;
    }
    bounds = next;
    size = constraints.constrain(
      Size(
        constraints.maxWidth,
        lerpDouble(
          _beforeHeight ?? math.max(0, top - OdinLayout.gap),
          math.max(0, top - OdinLayout.gap),
          progress,
        )!,
      ),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    RenderBox? floating;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as _SlotData;
      if (data.id == _dragged) {
        floating = child;
      } else {
        context.paintChild(child, offset + data.offset);
      }
    }
    if (floating != null) {
      final slot = bounds[_dragged]!.shift(offset);
      final canvas = context.canvas;
      canvas.drawRRect(
        RRect.fromRectAndRadius(slot.deflate(1), const Radius.circular(4)),
        Paint()..color = _accent.withValues(alpha: .10),
      );
      final origin = offset + _floating!;
      final rect = origin & floating.size;
      final outline = RRect.fromRectAndRadius(rect, const Radius.circular(4));
      if (_lift) {
        canvas.drawShadow(Path()..addRRect(outline), Colors.black54, 7, false);
        final transform = Matrix4.identity()
          ..translateByDouble(-rect.width * .012, -rect.height * .012, 0, 1)
          ..scaleByDouble(1.024, 1.024, 1, 1);
        context.pushTransform(needsCompositing, origin, transform, (
          context,
          offset,
        ) {
          context.paintChild(floating!, offset);
        });
      } else {
        context.paintChild(floating, origin);
      }
      context.canvas.drawRRect(
        outline,
        Paint()
          ..color = _accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
