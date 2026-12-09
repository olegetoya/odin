import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import 'dashboard_layout.dart';

typedef GridTile = ({Key id, PanelWidth width, Widget child});

class DashboardGrid extends StatelessWidget {
  const DashboardGrid(
    this.tiles, {
    this.metrics = false,
    this.buildPair,
    super.key,
  });
  final List<GridTile> tiles;
  final bool metrics;
  final Widget? Function(
    Key first,
    Key second,
    double firstWidth,
    double secondWidth,
  )?
  buildPair;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = OdinLayout.gap;
      final columns = metrics
          ? (box.maxWidth >= OdinLayout.workspaceMaxWidth
                ? tiles.length.clamp(1, 5)
                : box.maxWidth >= 380
                ? 2
                : 1)
          : box.maxWidth >= OdinLayout.workspaceMaxWidth
          ? 3
          : box.maxWidth >= 680
          ? 2
          : 1;
      final unit = (box.maxWidth - (columns - 1) * gap) / columns;
      int spanOf(PanelWidth width) => switch (width) {
        PanelWidth.single => 1,
        PanelWidth.wide when columns >= 3 => 2,
        _ => columns,
      };
      double widthOf(int span) => span * unit + (span - 1) * gap;
      final children = <Widget>[];
      var used = 0;
      for (var index = 0; index < tiles.length; index++) {
        final tile = tiles[index];
        final span = spanOf(tile.width);
        if (used + span > columns) used = 0;
        if (buildPair != null &&
            used + span < columns &&
            index + 1 < tiles.length) {
          final next = tiles[index + 1];
          final nextSpan = spanOf(next.width);
          final combined = span + nextSpan;
          final pair = used + combined <= columns
              ? buildPair!(tile.id, next.id, widthOf(span), widthOf(nextSpan))
              : null;
          if (pair != null) {
            children.add(
              SizedBox(
                key: ValueKey((tile.id, next.id)),
                width: widthOf(combined),
                child: pair,
              ),
            );
            used += combined;
            index++;
            continue;
          }
        }
        children.add(
          SizedBox(key: tile.id, width: widthOf(span), child: tile.child),
        );
        used += span;
      }
      return Wrap(spacing: gap, runSpacing: gap, children: children);
    },
  );
}
