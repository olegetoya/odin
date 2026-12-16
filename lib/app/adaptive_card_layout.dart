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
  static const defaultActionWidth = 68.0;

  const LayoutCard({
    required this.id,
    required this.title,
    required this.child,
    this.family = CardFamily.solo,
    this.width = PanelWidth.full,
    this.minimumWidth = 0,
    this.actionWidth = defaultActionWidth,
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

  LayoutCard withWidth(PanelWidth width) => LayoutCard(
    id: id,
    title: title,
    child: child,
    family: family,
    width: width,
    minimumWidth: minimumWidth,
    actionWidth: actionWidth,
    editable: editable,
    action: action,
  );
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
    this.canEnter,
    this.reorder,
    this.resize,
    this.enabled = true,
    super.key,
  });

  final List<LayoutCard> cards;
  final bool editing, enabled;
  final VoidCallback? enter;
  final bool Function()? canEnter;
  final ValueChanged<List<LayoutCardId>>? reorder;
  final void Function(LayoutCardId, PanelWidth)? resize;

  @override
  State<AdaptiveCardLayout> createState() => _AdaptiveCardLayoutState();
}

typedef _ResizeEdge = ({LayoutCardId id, bool right});

class _LayoutGesture {
  _LayoutGesture(
    this.id,
    this.start,
    this.baseline,
    this.bounds,
    this.domain, {
    this.edge,
    this.sizes,
    this.pointer,
  });
  final LayoutCardId id;
  final Offset start;
  List<LayoutCardId> baseline;
  Map<LayoutCardId, Rect> bounds;
  Rect domain;
  final _ResizeEdge? edge;
  final List<PanelWidth>? sizes;
  final int? pointer;
  LayoutCardId? target;
  PanelWidth? width;
  Offset? pointerPosition;
  Offset? pickup;
  bool lifted = false;
  double resizeAnchor = 0;
}

class _AdaptiveCardLayoutState extends State<AdaptiveCardLayout>
    with SingleTickerProviderStateMixin {
  final _key = GlobalKey();
  final _focus = FocusNode();
  final _editorTraversal = _EditorControlTraversal();
  final _portal = OverlayPortalController();
  final _actions = <LayoutCardId, Set<RenderBox>>{};
  late final _motion = AnimationController(vsync: this, value: 1)
    ..addStatusListener(_motionStatus);
  _LayoutGesture? _gesture;
  _ResizeEdge? _hover;
  LayoutCardId? _landing;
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

  void _motionStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _landing != null) {
      _portal.hide();
      setState(() => _landing = null);
    }
  }

  void _animate({bool resize = false, Offset? pickup, LayoutCardId? id}) {
    _render?.capture(id, pickup);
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
    if ((!widget.editing && oldWidget.editing) ||
        (_gesture != null &&
            !widget.cards.any((card) => card.id == _gesture!.id))) {
      _gesture = null;
      _hover = null;
      _landing = null;
      _scroll?.cancel();
      if (_portal.isShowing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _gesture == null && _landing == null) _portal.hide();
        });
      }
    }
    final gesture = _gesture;
    if (widget.editing && !oldWidget.editing && gesture?.lifted == true) {
      final active = gesture!;
      final next = widget.cards.map((card) => card.id).toList();
      if (!listEquals(active.baseline, next)) {
        // Entering Goals can reveal the rest of the active cards. Keep the
        // original pickup point, but allow dropping onto the revealed slots.
        active.baseline = next;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final render = _render;
          if (!mounted || !identical(_gesture, active) || render == null) {
            return;
          }
          active.bounds = render.bounds;
          active.domain = Rect.fromLTWH(
            0,
            0,
            render.size.width,
            render.bounds.values.fold(
              0.0,
              (bottom, rect) => math.max(bottom, rect.bottom),
            ),
          );
        });
      }
    }
    if (!listEquals(
          oldWidget.cards.map((card) => (card.id, card.width)).toList(),
          widget.cards.map((card) => (card.id, card.width)).toList(),
        ) &&
        _motion.isCompleted) {
      _animate();
    }
  }

  void _start(
    LayoutCard card,
    Offset position, {
    _ResizeEdge? edge,
    int? pointer,
    bool held = false,
  }) {
    final render = _render;
    if (!widget.enabled || _gesture != null || render == null) return;
    if (!widget.editing &&
        (widget.enter == null || widget.canEnter?.call() == false)) {
      return;
    }
    final rect = render.bounds[card.id];
    if (rect == null) return;
    final sizes = edge == null ? null : _policy.choices(card);
    if (sizes != null && sizes.length < 2) return;
    final local = render.globalToLocal(position);
    final gesture =
        _LayoutGesture(
            card.id,
            local,
            widget.cards.map((card) => card.id).toList(),
            render.bounds,
            Offset.zero & render.size,
            edge: edge,
            sizes: sizes,
            pointer: pointer,
          )
          ..pickup = local - rect.topLeft
          ..pointerPosition = position
          ..target = card.id;
    if (!widget.editing) widget.enter!();
    if (_landing != null) {
      _landing = null;
      _portal.hide();
    }
    _focus.requestFocus();
    setState(() {
      _hover = null;
      _gesture = gesture;
    });
    if (held) _lift(gesture);
  }

  void _lift(_LayoutGesture gesture) {
    gesture.lifted = true;
    if (Overlay.maybeOf(context) != null) _portal.show();
    _scroll = Timer.periodic(const Duration(milliseconds: 16), _autoscroll);
  }

  void _autoscroll(Timer timer) {
    final global = _gesture?.pointerPosition;
    final scroll = Scrollable.maybeOf(context);
    if (global == null || scroll == null) return;
    final viewport = scroll.context.findRenderObject();
    if (viewport is! RenderBox || !viewport.hasSize) return;
    final position = scroll.position;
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
        if (mounted && _gesture?.lifted == true) _update(global);
      });
    }
  }

  void _update(Offset position) {
    final gesture = _gesture;
    final render = _render;
    if (gesture == null || render == null) return;
    gesture.pointerPosition = position;
    final local = render.globalToLocal(position);
    if (gesture.edge case final edge?) {
      _updateSize(gesture, edge, local.dx);
      return;
    }
    if (!gesture.lifted) {
      if ((local - gesture.start).distance < 4) return;
      _lift(gesture);
    }
    final oldTarget = gesture.target;
    LayoutCardId? target;
    if (gesture.domain.contains(local)) {
      if (oldTarget != null &&
          gesture.bounds[oldTarget]?.inflate(3).contains(local) == true) {
        target = oldTarget;
      } else {
        target = gesture.bounds.entries
            .where((entry) => entry.value.contains(local))
            .firstOrNull
            ?.key;
      }
      final last = gesture.bounds[gesture.baseline.last];
      if (target == null &&
          last != null &&
          local.dx >= last.right &&
          local.dy >= last.top &&
          local.dy < last.bottom) {
        target = gesture.baseline.last;
      }
    }
    if (target != oldTarget) _animate();
    setState(() => gesture.target = target);
  }

  void _updateSize(_LayoutGesture gesture, _ResizeEdge edge, double localX) {
    final card = widget.cards.firstWhere((item) => item.id == gesture.id);
    final sizes = gesture.sizes!;
    final original = sizes.indexWhere(
      (size) =>
          _policy.effective(card, size) == _policy.effective(card, card.width),
    );
    if (original < 0) return;
    final index = sizes.indexOf(gesture.width ?? sizes[original]);
    final signed = (localX - gesture.start.dx) * (edge.right ? 1 : -1);
    // Initial travel selects the adjacent size. Once selected, the furthest
    // point in that direction is the anchor for a shorter reverse movement.
    final threshold = index == original ? 32.0 : 20.0;
    if (index != original) {
      gesture.resizeAnchor = index > original
          ? math.max(gesture.resizeAnchor, signed)
          : math.min(gesture.resizeAnchor, signed);
    }
    final delta = signed - gesture.resizeAnchor;
    final next =
        index +
        (delta >= threshold
            ? 1
            : delta <= -threshold
            ? -1
            : 0);
    if (next == index || next < 0 || next >= sizes.length) return;
    _animate(resize: true);
    setState(() {
      gesture.width = next == original ? null : sizes[next];
      gesture.resizeAnchor = signed;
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
    final render = _render;
    final floating = gesture.lifted && render != null
        ? render.globalToLocal(gesture.pointerPosition!) - gesture.pickup!
        : null;
    final landing =
        floating != null &&
        _portal.isShowing &&
        !MediaQuery.disableAnimationsOf(context);
    if (floating != null || gesture.width != null) {
      _animate(resize: gesture.edge != null, pickup: floating, id: gesture.id);
    }
    if (!landing && _portal.isShowing) _portal.hide();
    setState(() {
      _landing = landing ? gesture.id : null;
      _gesture = null;
      _hover = null;
    });
    if (cancel) return;
    if (gesture.width case final width?) {
      widget.resize?.call(gesture.id, width);
    } else if (gesture.target case final target?
        when gesture.lifted && target != gesture.id) {
      widget.reorder?.call(
        swapLayoutCards(gesture.baseline, gesture.id, target),
      );
    }
  }

  Widget _pointerRegion(LayoutCard card, Widget child, {_ResizeEdge? edge}) =>
      RawGestureDetector(
        gestures: {
          EagerGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                EagerGestureRecognizer.new,
                (_) {},
              ),
        },
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) {
            if (event.buttons == kPrimaryButton) {
              _start(card, event.position, edge: edge, pointer: event.pointer);
            }
          },
          onPointerMove: (event) {
            if (_gesture?.pointer == event.pointer) _update(event.position);
          },
          onPointerUp: (event) {
            if (_gesture?.pointer == event.pointer) _release();
          },
          onPointerCancel: (event) {
            if (_gesture?.pointer == event.pointer) _finish(cancel: true);
          },
          child: child,
        ),
      );

  Widget _body(LayoutCard card, int index, Set<RenderBox> action) {
    void move(int delta) {
      if (_gesture != null) return;
      final ids = widget.cards.map((item) => item.id).toList();
      final to = index + delta;
      if (to >= 0 && to < ids.length) {
        widget.reorder?.call(swapLayoutCards(ids, card.id, ids[to]));
      }
    }

    return _EditorBodyRegion(
      action: action,
      child: Focus(
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          final offset = switch (event.logicalKey) {
            LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowLeft => -1,
            LogicalKeyboardKey.arrowDown || LogicalKeyboardKey.arrowRight => 1,
            _ => 0,
          };
          if (offset == 0) return KeyEventResult.ignored;
          move(offset);
          return KeyEventResult.handled;
        },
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
          child: MouseRegion(
            cursor: _gesture?.id == card.id && _gesture?.lifted == true
                ? SystemMouseCursors.grabbing
                : SystemMouseCursors.grab,
            child: _pointerRegion(card, const SizedBox.expand()),
          ),
        ),
      ),
    );
  }

  Widget _edge(
    LayoutCard card,
    bool right,
    Color accent,
    Set<RenderBox> action,
  ) {
    final edge = (id: card.id, right: right);
    final active = _hover == edge || _gesture?.edge == edge;
    return Positioned(
      left: right ? null : 0,
      right: right ? 0 : null,
      top: 0,
      bottom: 0,
      child: Align(
        widthFactor: 1,
        alignment: Alignment.center,
        child: _EditorBodyRegion(
          action: action,
          child: MouseRegion(
            cursor: SystemMouseCursors.resizeLeftRight,
            onEnter: (_) {
              if (_gesture == null) setState(() => _hover = edge);
            },
            onExit: (_) {
              if (_hover == edge) setState(() => _hover = null);
            },
            child: Semantics(
              label:
                  'Resize ${card.title} from ${right ? 'right' : 'left'} edge',
              child: _pointerRegion(
                card,
                SizedBox(
                  key: ValueKey((card.id, right)),
                  width: 16,
                  height: 56,
                  child: Align(
                    alignment: right
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Container(
                      width: active ? 6 : 4,
                      height: 38,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: active ? .90 : .58),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ),
                edge: edge,
              ),
            ),
          ),
        ),
      ),
    );
  }

  _WidthGuide? _guide(
    List<LayoutCard> cards,
    _ResizeEdge? edge,
    PanelWidth? width,
  ) {
    if (edge == null) return null;
    final selected = cards.where((card) => card.id == edge.id).firstOrNull;
    if (selected == null) return null;
    final current = _policy.effective(selected, width ?? selected.width);
    final other = _policy
        .choices(selected)
        .where((choice) => _policy.effective(selected, choice) != current)
        .firstOrNull;
    if (other == null) return null;
    final effective = _policy.effective(selected, other);
    final grow = effective > current;
    final direction = (edge.right == grow) ? '→' : '←';
    return (
      id: edge.id,
      rows: _slots(
        _policy.rows([
          for (final card in cards)
            card.id == edge.id ? card.withWidth(other) : card,
        ]),
      ),
      label:
          "${grow ? 'Expand' : 'Shrink'} · ${effective == _policy.space
              ? 100
              : effective == _policy.width(PanelWidth.wide)
              ? 50
              : 25}% $direction",
      right: edge.right,
    );
  }

  _Slots _slots(List<List<({LayoutCard card, double width})>> rows) => [
    for (final row in rows)
      [for (final slot in row) (slot.card.id, slot.width)],
  ];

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
      _actions.removeWhere((id, _) => !cards.containsKey(id));
      final target = gesture?.target;
      final preview = gesture == null || target == null || !gesture.lifted
          ? cards.keys
          : {
              ...swapLayoutCards(gesture.baseline, gesture.id, target),
              ...cards.keys,
            };
      final rows = _policy.rows([
        for (final id in preview)
          if (cards[id] case final card?)
            if (id == gesture?.id && gesture?.width != null)
              card.withWidth(gesture!.width!)
            else
              card,
      ]);
      final colors = Theme.of(context).colorScheme;
      final rendering = Focus(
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
          rows: _slots(rows),
          motion: _motion,
          dragged: gesture?.lifted == true ? gesture : null,
          landing: _landing,
          overlay: _portal.isShowing,
          guide: _guide(widget.cards, gesture?.edge ?? _hover, gesture?.width),
          colors: colors,
          lift: !MediaQuery.disableAnimationsOf(context),
          children: [
            for (final (index, card) in widget.cards.indexed)
              _card(card, index, colors.primary),
          ],
        ),
      );
      if (Overlay.maybeOf(context) == null) return rendering;
      return OverlayPortal(
        controller: _portal,
        overlayLocation: OverlayChildLocation.rootOverlay,
        overlayChildBuilder: (_) => IgnorePointer(
          child: SizedBox.expand(
            child: _FloatingCard(grid: () => _render, motion: _motion),
          ),
        ),
        child: rendering,
      );
    },
  );

  Widget _card(LayoutCard card, int index, Color accent) {
    final action = _actions.putIfAbsent(card.id, () => <RenderBox>{});
    final editable = card.editable && widget.enabled;
    final longPress =
        editable &&
        ((!widget.editing && widget.enter != null) ||
            (_gesture?.id == card.id && _gesture?.pointer == null));
    final resizable =
        widget.editing &&
        editable &&
        widget.resize != null &&
        _policy.choices(card).length > 1;
    return _CardSlot(
      key: ValueKey(card.id),
      id: card.id,
      child: RepaintBoundary(
        child: LayoutCardControls(
          editing: widget.editing,
          actionWidth: card.actionWidth,
          compactHeader: card.family == CardFamily.metric,
          controls: widget.editing && editable && card.action != null
              ? _EditorActionRegion(targets: action, child: card.action!)
              : null,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onLongPressStart: longPress
                ? (event) => _start(card, event.globalPosition, held: true)
                : null,
            onLongPressMoveUpdate: longPress
                ? (event) => _update(event.globalPosition)
                : null,
            onLongPressEnd: longPress ? (_) => _release() : null,
            onLongPressCancel: longPress ? () => _finish(cancel: true) : null,
            child: Stack(
              clipBehavior: Clip.none,
              fit: StackFit.passthrough,
              children: [
                FocusTraversalGroup(
                  policy: widget.editing ? _editorTraversal : null,
                  child: card.child,
                ),
                if (widget.editing)
                  Positioned.fill(
                    child: editable
                        ? _body(card, index, action)
                        : const AbsorbPointer(child: SizedBox.expand()),
                  ),
                if (resizable) ...[
                  _edge(card, false, accent, action),
                  _edge(card, true, accent, action),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EditorControlTraversal extends WidgetOrderTraversalPolicy {
  @override
  Iterable<FocusNode> sortDescendants(
    Iterable<FocusNode> descendants,
    FocusNode currentNode,
  ) => descendants.where(
    (node) =>
        node.context?.findAncestorWidgetOfExactType<_EditorActionRegion>() !=
        null,
  );
}

/// Let only the editor action receive hits through the card-body drag surface.
class _EditorBodyRegion extends SingleChildRenderObjectWidget {
  const _EditorBodyRegion({required this.action, required super.child});
  final Set<RenderBox> action;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEditorBody(action);
}

class _RenderEditorBody extends RenderProxyBox {
  _RenderEditorBody(this.action);
  final Set<RenderBox> action;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final global = localToGlobal(position);
    for (final control in action) {
      // Today measures a second, offstage copy of its header.
      RenderObject? ancestor = control;
      while (ancestor != null && ancestor is! _RenderCards) {
        if (ancestor is RenderOffstage && ancestor.offstage) break;
        ancestor = ancestor.parent;
      }
      if (ancestor is _RenderCards &&
          control.hasSize &&
          (Offset.zero & control.size).contains(
            control.globalToLocal(global),
          )) {
        return false;
      }
    }
    return super.hitTest(result, position: position);
  }
}

class _EditorActionRegion extends SingleChildRenderObjectWidget {
  const _EditorActionRegion({required this.targets, required super.child});
  final Set<RenderBox> targets;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEditorAction(targets);
}

class _RenderEditorAction extends RenderProxyBox {
  _RenderEditorAction(this.targets);
  final Set<RenderBox> targets;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    targets.add(this);
  }

  @override
  void detach() {
    targets.remove(this);
    super.detach();
  }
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

typedef _WidthGuide = ({
  LayoutCardId id,
  _Slots rows,
  String label,
  bool right,
});

class _Cards extends MultiChildRenderObjectWidget {
  const _Cards({
    required this.rows,
    required this.motion,
    required this.dragged,
    required this.landing,
    required this.overlay,
    required this.guide,
    required this.colors,
    required this.lift,
    required super.children,
    super.key,
  });

  final _Slots rows;
  final Animation<double> motion;
  final _LayoutGesture? dragged;
  final LayoutCardId? landing;
  final bool overlay, lift;
  final _WidthGuide? guide;
  final ColorScheme colors;

  @override
  _RenderCards createRenderObject(BuildContext context) =>
      _RenderCards(motion)..configure(this);

  @override
  void updateRenderObject(BuildContext context, _RenderCards renderObject) {
    renderObject.configure(this);
  }
}

class _RenderCards extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _SlotData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _SlotData> {
  _RenderCards(this.motion);
  final Animation<double> motion;
  _Slots _rows = [];
  late _Cards _configuration;
  Map<LayoutCardId, Rect> bounds = {};
  Map<LayoutCardId, double> _naturalHeights = {};
  Map<LayoutCardId, Rect> _before = {};
  double? _beforeHeight;
  LayoutCardId? get _floatingCard =>
      _configuration.dragged?.id ?? _configuration.landing;

  void capture(LayoutCardId? id, Offset? pickup) {
    _beforeHeight = hasSize ? size.height : null;
    _before = {...bounds};
    if (bounds[id] case final rect? when pickup != null) {
      _before[id!] = pickup & rect.size;
    }
  }

  void configure(_Cards configuration) {
    final rows = configuration.rows;
    final changed =
        _rows.length != rows.length ||
        _rows.indexed.any((row) => !listEquals(row.$2, rows[row.$1]));
    _rows = rows;
    _configuration = configuration;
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
    final natural = <LayoutCardId, double>{};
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
        natural[id] = child.size.height;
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
    _naturalHeights = natural;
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
    final floating = _floatingCard;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as _SlotData;
      if (floating == null || data.id != floating) {
        context.paintChild(child, offset + data.offset);
      }
    }
    if (_configuration.dragged case final dragged?) {
      if (bounds[dragged.id] case final slot?) {
        context.canvas.drawRRect(
          RRect.fromRectAndRadius(
            slot.shift(offset).deflate(1),
            const Radius.circular(4),
          ),
          Paint()..color = _configuration.colors.primary.withValues(alpha: .10),
        );
      }
    }
    if (!_configuration.overlay) paintFloating(context, offset);
    if (_configuration.guide case final guide?) {
      _paintGuide(context.canvas, offset, guide);
    }
  }

  void paintFloating(PaintingContext context, Offset offset, {Rect? viewport}) {
    final id = _floatingCard;
    if (id == null || bounds[id] == null) return;
    RenderBox? card = firstChild;
    while (card != null && (card.parentData! as _SlotData).id != id) {
      card = childAfter(card);
    }
    if (card == null) return;
    final child = card;
    final drag = _configuration.dragged;
    final resting = bounds[id]!.topLeft;
    final location = drag == null
        ? resting
        : globalToLocal(drag.pointerPosition!) - drag.pickup!;
    final origin = offset + location;
    final rect = origin & child.size;
    final colors = _configuration.colors;
    final ink = drag != null && drag.target == null
        ? colors.error
        : colors.primary;
    final outline = RRect.fromRectAndRadius(rect, const Radius.circular(4));
    if (drag != null && _configuration.lift) {
      final grow = (Matrix4.identity()
        ..translateByDouble(-rect.width * .012, -rect.height * .012, 0, 1)
        ..scaleByDouble(1.024, 1.024, 1, 1));
      context.pushTransform(true, origin, grow, (context, offset) {
        final lifted = RRect.fromRectAndRadius(
          offset & child.size,
          const Radius.circular(4),
        );
        context.canvas.drawShadow(
          Path()..addRRect(lifted),
          Colors.black54,
          7,
          false,
        );
        context.paintChild(child, offset);
        context.canvas.drawRRect(
          lifted,
          Paint()
            ..color = ink
            ..style = PaintingStyle.stroke,
        );
        if (drag.target == null) {
          _paintLabel(
            context.canvas,
            (offset & child.size).intersect(viewport ?? (offset & child.size)),
            'Invalid drop area',
            ink,
            right: true,
            bottom: true,
          );
        }
      });
    } else {
      context.paintChild(child, origin);
      if (drag != null) {
        context.canvas.drawRRect(
          outline,
          Paint()
            ..color = ink
            ..style = PaintingStyle.stroke,
        );
        if (drag.target == null) {
          _paintLabel(
            context.canvas,
            rect.intersect(viewport ?? rect),
            'Invalid drop area',
            ink,
            right: true,
            bottom: true,
          );
        }
      }
    }
  }

  void _paintGuide(Canvas canvas, Offset offset, _WidthGuide guide) {
    var top = 0.0;
    for (final row in guide.rows) {
      final height = row.fold<double>(
        0,
        (maxHeight, slot) => math.max(maxHeight, _naturalHeights[slot.$1] ?? 0),
      );
      var left = 0.0;
      for (final (id, width) in row) {
        if (id == guide.id) {
          final rect = (Offset(left, top) & Size(width, height))
              .shift(offset)
              .deflate(1);
          final accent = _configuration.colors.primary;
          final shape = RRect.fromRectAndRadius(rect, const Radius.circular(4));
          canvas.drawRRect(
            shape,
            Paint()..color = accent.withValues(alpha: .07),
          );
          final line = Paint()
            ..color = accent.withValues(alpha: .8)
            ..style = PaintingStyle.stroke;
          for (final metric in (Path()..addRRect(shape)).computeMetrics()) {
            for (var start = 0.0; start < metric.length; start += 8) {
              canvas.drawPath(
                metric.extractPath(start, math.min(start + 4, metric.length)),
                line,
              );
            }
          }
          _paintLabel(canvas, rect, guide.label, accent, right: guide.right);
          return;
        }
        left += width + OdinLayout.gap;
      }
      top += height + OdinLayout.gap;
    }
  }

  void _paintLabel(
    Canvas canvas,
    Rect rect,
    String label,
    Color ink, {
    required bool right,
    bool bottom = false,
  }) {
    if (rect.width < 18 || rect.height < 18) return;
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(color: ink, fontSize: 11, fontWeight: FontWeight.w600),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: math.max(0, rect.width - 18));
    final left = right ? rect.right - painter.width - 8 : rect.left + 8;
    final top = bottom ? rect.bottom - painter.height - 6 : rect.top + 2;
    final point = Offset(left, top);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (point & painter.size).inflate(3),
        const Radius.circular(3),
      ),
      Paint()..color = _configuration.colors.surface,
    );
    painter.paint(canvas, point);
    painter.dispose();
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

// Paint the mounted card's retained layer above the entire page. Its render
// object stays in the grid for layout, so chart/board state survives the drag.
class _FloatingCard extends LeafRenderObjectWidget {
  const _FloatingCard({required this.grid, required this.motion});
  final _RenderCards? Function() grid;
  final Animation<double> motion;

  @override
  _RenderFloatingCard createRenderObject(BuildContext context) =>
      _RenderFloatingCard(grid, motion);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFloatingCard renderObject,
  ) {
    renderObject
      ..grid = grid
      ..markNeedsPaint();
  }
}

class _RenderFloatingCard extends RenderBox {
  _RenderFloatingCard(this.grid, this.motion);
  _RenderCards? Function() grid;
  final Animation<double> motion;

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    motion.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    motion.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void performLayout() => size = constraints.biggest;

  @override
  void paint(PaintingContext context, Offset offset) {
    final source = grid();
    if (source == null || !source.attached) return;
    final viewport = MatrixUtils.transformRect(
      getTransformTo(source),
      paintBounds,
    );
    context.pushTransform(
      true,
      offset,
      source.getTransformTo(this),
      (context, offset) => source.paintFloating(
        context,
        offset,
        viewport: viewport.shift(offset),
      ),
    );
  }
}
