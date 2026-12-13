import 'dart:math' as math;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/obsidian.dart';
import 'tracker.dart';

class TrackerGlyph extends StatelessWidget {
  const TrackerGlyph(this.icon, {this.size = 20, super.key});

  final TrackerIcon icon;
  final double size;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    'assets/tracker_icons/${icon.asset}.svg',
    width: size,
    height: size,
    colorFilter: ColorFilter.mode(
      Theme.of(context).colorScheme.primary,
      BlendMode.srcIn,
    ),
    excludeFromSemantics: true,
  );
}

Future<TrackerIcon?> chooseTrackerIcon(
  BuildContext context,
  TrackerIcon icon,
) => showDialog<TrackerIcon>(
  context: context,
  builder: (_) => LayoutBuilder(
    builder: (context, box) {
      final insets = MediaQuery.viewInsetsOf(context);
      final width = math.max(0.0, box.maxWidth - insets.horizontal);
      final height = math.max(0.0, box.maxHeight - insets.vertical);
      return Dialog(
        alignment: Alignment.center,
        insetPadding: EdgeInsets.zero,
        constraints: const BoxConstraints(),
        backgroundColor: context.odin.surface,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: context.odin.border),
          borderRadius: BorderRadius.circular(4),
        ),
        child: SizedBox(
          width: OdinLayout.windows
              ? math.min(440, width * .92)
              : math.min(420, width * .92),
          height: OdinLayout.windows
              ? math.min(520, height * .92)
              : height * .65,
          child: _TrackerIconPicker(icon),
        ),
      );
    },
  ),
);

class _TrackerIconPicker extends StatefulWidget {
  const _TrackerIconPicker(this.initial);

  final TrackerIcon initial;

  @override
  State<_TrackerIconPicker> createState() => _TrackerIconPickerState();
}

class _TrackerIconPickerState extends State<_TrackerIconPicker> {
  final initialCell = GlobalKey();
  final catalog = ScrollController();
  late TrackerIcon selected = widget.initial;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (initialCell.currentContext case final cell?) {
        Scrollable.ensureVisible(
          cell,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  @override
  void dispose() {
    catalog.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final categories = TrackerIcon.values.map((icon) => icon.category).toSet();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Choose icon',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: 'Close icon picker',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Divider(color: context.odin.border),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                const gap = 5.0;
                final gridWidth = math.max(0.0, box.maxWidth - 8);
                final columns = ((gridWidth + gap) / (44 + gap)).floor().clamp(
                  1,
                  7,
                );
                final side = math.min(
                  48.0,
                  (gridWidth - (columns - 1) * gap) / columns,
                );
                return ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context)
                      .copyWith(scrollbars: false),
                  child: Scrollbar(
                    controller: catalog,
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      controller: catalog,
                      padding: const EdgeInsets.only(right: 8, bottom: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final category in categories) ...[
                            Padding(
                              padding: const EdgeInsets.only(
                                top: 14,
                                bottom: 8,
                              ),
                              child: Text(
                                category,
                                style: TextStyle(color: context.odin.secondary),
                              ),
                            ),
                            Wrap(
                              spacing: gap,
                              runSpacing: gap,
                              children: [
                                for (final icon in TrackerIcon.values.where(
                                  (icon) => icon.category == category,
                                ))
                                  SizedBox.square(
                                    key: icon == widget.initial
                                        ? initialCell
                                        : null,
                                    dimension: side,
                                    child: Semantics(
                                      selected: icon == selected,
                                      button: true,
                                      label: icon.label,
                                      child: Tooltip(
                                        message: icon.label,
                                        excludeFromSemantics: true,
                                        child: Material(
                                          color: icon == selected
                                              ? Color.alphaBlend(
                                                  accent.withValues(alpha: .13),
                                                  context.odin.raised,
                                                )
                                              : context.odin.raised,
                                          shape: RoundedRectangleBorder(
                                            side: BorderSide(
                                              color: icon == selected
                                                  ? accent
                                                  : context.odin.border,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                          child: InkWell(
                                            key: ValueKey(icon),
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                            onTap: () =>
                                                setState(() => selected = icon),
                                            child: Center(
                                              child: TrackerGlyph(
                                                icon,
                                                size: 24,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Divider(color: context.odin.border),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 4,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, selected),
                child: const Text('Select icon'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
