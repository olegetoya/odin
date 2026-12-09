import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

abstract final class OdinLayout {
  static bool get windows => defaultTargetPlatform == TargetPlatform.windows;
  static int get todayLimit => windows ? 5 : 3;
  static const workspaceMaxWidth = 1200.0;
  static const sidebarBreakpoint = 760.0;
  static const sidebarWidth = 184.0;
  static const compactInset = 16.0;
  static const desktopInset = 24.0;
  static const readingWidth = 600.0;
  static const pairBreakpoint = 680.0;
  static const summaryBreakpoint = 300.0;
  static const gap = 14.0;
  static const boardGap = 4.0;
  static const compactCell = 20.0;
  static const comfortableCell = 24.0;
  static const desktopClientWidth =
      sidebarWidth + 2 * desktopInset + workspaceMaxWidth;
}

class OdinWorkspace extends StatelessWidget {
  const OdinWorkspace({required this.child, super.key});

  static const contentKey = ValueKey('ODIN workspace');
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: OdinLayout.workspaceMaxWidth),
      child: SizedBox(key: contentKey, width: double.infinity, child: child),
    ),
  );
}

class OdinScrollBehavior extends MaterialScrollBehavior {
  const OdinScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

/// Keep children mounted when their columns wrap across a breakpoint.
class PanelPair extends StatelessWidget {
  const PanelPair(
    this.first,
    this.second, {
    this.breakpoint = OdinLayout.pairBreakpoint,
    super.key,
  });
  final Widget first;
  final Widget second;
  final double breakpoint;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth >= breakpoint
          ? (box.maxWidth - OdinLayout.gap) / 2
          : box.maxWidth;
      return Wrap(
        spacing: OdinLayout.gap,
        runSpacing: OdinLayout.gap,
        children: [
          SizedBox(width: width, child: first),
          SizedBox(width: width, child: second),
        ],
      );
    },
  );
}

/// Measures both panels at their final widths, then extends the shorter one.
/// The panels can contain shrink-wrapped lists that have no intrinsic height.
class EqualHeightPanels extends MultiChildRenderObjectWidget {
  EqualHeightPanels({
    required Widget first,
    required Widget second,
    required this.secondWidth,
    this.firstDefinesHeight = false,
    super.key,
  }) : super(children: [first, second]);

  final double secondWidth;
  final bool firstDefinesHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _EqualHeightRenderBox(secondWidth, firstDefinesHeight);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _EqualHeightRenderBox)
      ..secondWidth = secondWidth
      ..firstDefinesHeight = firstDefinesHeight;
  }
}

class _PanelParentData extends ContainerBoxParentData<RenderBox> {}

class _EqualHeightRenderBox extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _PanelParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _PanelParentData> {
  _EqualHeightRenderBox(this._secondWidth, this._firstDefinesHeight);
  bool _firstDefinesHeight;

  set firstDefinesHeight(bool value) {
    if (_firstDefinesHeight == value) return;
    _firstDefinesHeight = value;
    markNeedsLayout();
  }

  double _secondWidth;

  set secondWidth(double value) {
    if (_secondWidth == value) return;
    _secondWidth = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _PanelParentData) {
      child.parentData = _PanelParentData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final firstWidth = width - OdinLayout.gap - _secondWidth;
    final first = firstChild!;
    final second = lastChild!;
    first.layout(
      BoxConstraints.tightFor(width: firstWidth),
      parentUsesSize: true,
    );
    double height;
    if (_firstDefinesHeight) {
      height = constraints.constrainHeight(first.size.height);
      second.layout(
        BoxConstraints.tightFor(width: _secondWidth, height: height),
      );
    } else {
      second.layout(
        BoxConstraints.tightFor(width: _secondWidth),
        parentUsesSize: true,
      );
      height = constraints.constrainHeight(
        first.size.height > second.size.height
            ? first.size.height
            : second.size.height,
      );
      if (first.size.height != height) {
        first.layout(
          BoxConstraints(
            minWidth: firstWidth,
            maxWidth: firstWidth,
            minHeight: height,
          ),
          parentUsesSize: true,
        );
      }
      if (second.size.height != height) {
        second.layout(
          BoxConstraints(
            minWidth: _secondWidth,
            maxWidth: _secondWidth,
            minHeight: height,
          ),
          parentUsesSize: true,
        );
      }
    }
    (second.parentData! as _PanelParentData).offset = Offset(
      firstWidth + OdinLayout.gap,
      0,
    );
    size = Size(width, height);
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
