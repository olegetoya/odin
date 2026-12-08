import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import 'dashboard_layout.dart';

typedef GridTile = ({Key id, PanelWidth width, Widget child});

class DashboardGrid extends StatelessWidget {
  const DashboardGrid(this.tiles, {this.metrics = false, super.key});
  final List<GridTile> tiles;
  final bool metrics;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = OdinLayout.gap;
      final columns = metrics
          ? (box.maxWidth >= 1240
                ? tiles.length.clamp(1, 5)
                : box.maxWidth >= 380
                ? 2
                : 1)
          : box.maxWidth >= 1280
          ? 3
          : box.maxWidth >= 680
          ? 2
          : 1;
      final unit = (box.maxWidth - (columns - 1) * gap) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final tile in tiles)
            SizedBox(
              key: tile.id,
              width: switch (tile.width) {
                PanelWidth.single => unit,
                PanelWidth.wide when columns >= 3 => 2 * unit + gap,
                _ => box.maxWidth,
              },
              child: tile.child,
            ),
        ],
      );
    },
  );
}
