import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'layout.dart';
import 'sticky_disclosure.dart';

/// Measures the collapsed rows at their real width. The pair supplies the
/// shared height on its second layout pass.
class PanelPreview extends StatelessWidget {
  const PanelPreview({
    required this.header,
    required this.rows,
    required this.empty,
    required this.expanded,
    required this.toggle,
    required this.label,
    this.expandedRows,
    this.morePage,
    super.key,
  });

  final Widget header, empty;
  final List<Widget> rows;
  final bool expanded;
  final VoidCallback toggle;
  final String label;
  final int? expandedRows;
  final Widget? morePage;

  Widget footer(int count, {VoidCallback? onPressed}) => TextButton(
    key: ValueKey((label, expanded)),
    onPressed: onPressed ?? toggle,
    child: Text(expanded ? 'Show less' : '$count more'),
  );

  Widget content(int count) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      header,
      if (rows.isEmpty) empty,
      ...rows.take(count),
      if (expanded && count < rows.length) ?morePage,
    ],
  );

  Widget place(Widget body, Widget? disclosure) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      body,
      if (disclosure != null)
        if (OdinLayout.windows) Center(child: disclosure) else disclosure,
    ],
  );

  @override
  Widget build(BuildContext context) {
    final base = rows.length.clamp(0, OdinLayout.todayLimit);
    if (!OdinLayout.windows || expanded || rows.length <= base) {
      final count = expanded ? expandedRows ?? rows.length : base;
      final body = content(count);
      if (expanded && rows.length > base) {
        return StickyDisclosure(
          body: body,
          collapse: toggle,
          footer: (collapse) => Align(
            alignment: OdinLayout.windows
                ? Alignment.center
                : AlignmentDirectional.centerStart,
            child: footer(rows.length - count, onPressed: collapse),
          ),
        );
      }
      return place(
        body,
        rows.length > base ? footer(rows.length - count) : null,
      );
    }
    return _PreviewLayout(
      base: base,
      children: [
        _Measure(child: ExcludeFocus(child: header)),
        _Measure(
          child: ExcludeFocus(child: Center(child: footer(rows.length - base))),
        ),
        for (final row in rows) _Measure(child: ExcludeFocus(child: row)),
        LayoutBuilder(
          builder: (_, box) {
            final count = (box as _PreviewConstraints).count;
            return place(
              content(count),
              count == rows.length ? null : footer(rows.length - count),
            );
          },
        ),
      ],
    );
  }
}

class _PreviewConstraints extends BoxConstraints {
  const _PreviewConstraints(double width, double height, this.count)
    : super(minWidth: width, maxWidth: width, minHeight: height);

  final int count;

  @override
  bool operator ==(Object other) =>
      other is _PreviewConstraints && count == other.count && super == other;

  @override
  int get hashCode => Object.hash(super.hashCode, count);
}

class _PreviewLayout extends MultiChildRenderObjectWidget {
  const _PreviewLayout({required this.base, required super.children});

  final int base;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderPreview(base);

  @override
  void updateRenderObject(BuildContext context, _RenderPreview renderObject) {
    renderObject.base = base;
  }
}

class _PreviewParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderPreview extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _PreviewParentData> {
  _RenderPreview(this._base);

  int _base;

  set base(int value) {
    if (_base == value) return;
    _base = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _PreviewParentData) {
      child.parentData = _PreviewParentData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    double measure(RenderBox box) {
      final probe = box as _RenderMeasure;
      probe.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
      // The Offstage wrapper forwards the actual width to its child.
      return probe.height;
    }

    var row = firstChild!;
    var bodyHeight = measure(row);
    row = childAfter(row)!;
    final footerHeight = measure(row);
    var count = 0;
    final total = childCount - 3;
    while (count < _base) {
      row = childAfter(row)!;
      bodyHeight += measure(row);
      count++;
    }
    final height = constraints.constrainHeight(bodyHeight + footerHeight);
    var visibleCount = count;
    while (count < total) {
      row = childAfter(row)!;
      bodyHeight += measure(row);
      if (bodyHeight > height) break;
      count++;
      if (count == total || bodyHeight + footerHeight <= height) {
        visibleCount = count;
      }
    }
    final visible = lastChild!;
    visible.layout(
      _PreviewConstraints(width, height, visibleCount),
      parentUsesSize: true,
    );
    size = constraints.constrain(visible.size);
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) =>
      visitor(lastChild!);

  @override
  void paint(PaintingContext context, Offset offset) =>
      context.paintChild(lastChild!, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      lastChild!.hitTest(result, position: position);
}

class _Measure extends Offstage {
  const _Measure({required super.child});

  @override
  RenderOffstage createRenderObject(BuildContext context) => _RenderMeasure();
}

class _RenderMeasure extends RenderOffstage {
  double height = 0;

  @override
  bool get sizedByParent => false;

  @override
  void performLayout() {
    child!.layout(constraints, parentUsesSize: true);
    height = child!.size.height;
    size = constraints.smallest;
  }
}
