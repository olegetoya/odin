import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

abstract final class OdinLayout {
  static bool get windows => defaultTargetPlatform == TargetPlatform.windows;
  static int get todayLimit => windows ? 5 : 3;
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
