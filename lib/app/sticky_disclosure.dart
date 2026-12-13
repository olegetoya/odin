import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'obsidian.dart';

class DisclosureButton extends StatelessWidget {
  const DisclosureButton(
    this.label,
    this.expanded,
    this.onPressed, {
    super.key,
  });

  final String label;
  final bool expanded;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Center(
    child: Semantics(
      expanded: expanded,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: context.odin.secondary,
          minimumSize: const Size(48, 48),
          visualDensity: VisualDensity.standard,
        ),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          children: [
            Text(label, textAlign: TextAlign.center),
            Icon(expanded ? Icons.expand_less : Icons.expand_more, size: 18),
          ],
        ),
      ),
    ),
  );
}

/// Keeps the natural footer in the same scrollable and reserves its visible
/// strip by clipping the list's paint, hit testing and semantics above it.
class StickyDisclosure extends StatefulWidget {
  const StickyDisclosure({
    required this.body,
    required this.footer,
    required this.collapse,
    super.key,
  });

  final Widget body;
  final Widget Function(VoidCallback) footer;
  final VoidCallback collapse;

  @override
  State<StickyDisclosure> createState() => _StickyDisclosureState();
}

class _StickyDisclosureState extends State<StickyDisclosure> {
  void _collapse() {
    final box = context.findRenderObject();
    final position = Scrollable.maybeOf(context)?.position;
    final viewport = box == null ? null : RenderAbstractViewport.maybeOf(box);
    final anchor = box == null || viewport == null
        ? null
        : viewport.getOffsetToReveal(box, 0).offset;
    widget.collapse();
    if (position == null || anchor == null || position.pixels <= anchor) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!position.hasPixels || !position.hasContentDimensions) return;
      position.jumpTo(
        anchor.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
    });
  }

  @override
  Widget build(BuildContext context) => _StickyLayout(
    Scrollable.maybeOf(context)?.position,
    [widget.body, widget.footer(_collapse)],
  );
}

class _StickyLayout extends MultiChildRenderObjectWidget {
  const _StickyLayout(this.position, List<Widget> children)
    : super(children: children);

  final ScrollPosition? position;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSticky(position);

  @override
  void updateRenderObject(BuildContext context, _RenderSticky renderObject) {
    renderObject.position = position;
  }
}

class _StickyParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderSticky extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _StickyParentData> {
  _RenderSticky(this._position);

  ScrollPosition? _position;

  set position(ScrollPosition? value) {
    if (identical(_position, value)) return;
    if (attached) _position?.removeListener(_scroll);
    _position = value;
    if (attached) _position?.addListener(_scroll);
    _scroll();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _position?.addListener(_scroll);
  }

  @override
  void detach() {
    _position?.removeListener(_scroll);
    super.detach();
  }

  void _scroll() {
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _StickyParentData) {
      child.parentData = _StickyParentData();
    }
  }

  @override
  void performLayout() {
    final childBox = BoxConstraints.tightFor(width: constraints.maxWidth);
    firstChild!.layout(childBox, parentUsesSize: true);
    lastChild!.layout(childBox, parentUsesSize: true);
    size = constraints.constrain(
      Size(
        constraints.maxWidth,
        firstChild!.size.height + lastChild!.size.height,
      ),
    );
  }

  // The Statistics dashboard can place the whole panel in IntrinsicHeight.
  @override
  double computeMaxIntrinsicHeight(double width) =>
      firstChild!.getMaxIntrinsicHeight(width) +
      lastChild!.getMaxIntrinsicHeight(width);

  @override
  double computeMinIntrinsicHeight(double width) =>
      firstChild!.getMinIntrinsicHeight(width) +
      lastChild!.getMinIntrinsicHeight(width);

  double get _naturalFooter => size.height - lastChild!.size.height;

  double get _footerTop {
    final viewport = RenderAbstractViewport.maybeOf(this);
    if (viewport == null) return _naturalFooter;
    final transform = getTransformTo(viewport);
    final inverse = Matrix4.tryInvert(transform);
    if (inverse == null) return _naturalFooter;
    final visible = MatrixUtils.transformRect(inverse, viewport.paintBounds);
    final bottom = math.min(visible.bottom, size.height);
    final top = math.max(visible.top, 0);
    if (bottom - top < lastChild!.size.height + 32) return _naturalFooter;
    return math.min(_naturalFooter, bottom - lastChild!.size.height);
  }

  Rect get _bodyClip => Rect.fromLTWH(0, 0, size.width, _footerTop);

  @override
  void paint(PaintingContext context, Offset offset) {
    final y = _footerTop;
    if (y < _naturalFooter) {
      context.pushClipRect(
        needsCompositing,
        offset,
        _bodyClip,
        (context, offset) => context.paintChild(firstChild!, offset),
      );
    } else {
      context.paintChild(firstChild!, offset);
    }
    context.paintChild(lastChild!, offset.translate(0, y));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final y = _footerTop;
    if (position.dy < y) return firstChild!.hitTest(result, position: position);
    return result.addWithPaintOffset(
      offset: Offset(0, y),
      position: position,
      hitTest: (result, point) => lastChild!.hitTest(result, position: point),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (child == lastChild) transform.translateByDouble(0, _footerTop, 0, 1);
  }

  @override
  Rect? describeApproximatePaintClip(RenderObject child) =>
      child == firstChild && _footerTop < _naturalFooter ? _bodyClip : null;
}
