import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/obsidian.dart';
import '../../app/undo.dart';
import '../../app/sticky_disclosure.dart';
import '../trackers/tracker.dart';
import '../trackers/tracker_icon_picker.dart';

typedef GalleryEntry = ({
  String name,
  String description,
  IconData icon,
  String? Function()? value,
  bool added,
  Future<CreationUndo?> Function() toggle,
  Future<CreationUndo?> Function()? open,
});

typedef GallerySource = ({
  String id,
  String name,
  String description,
  TrackerIcon icon,
  bool archived,
  List<GalleryEntry> Function() presets,
});

typedef GalleryTemplates = ({
  List<GallerySource> active,
  List<GallerySource> archived,
});

class WidgetGallery extends StatefulWidget {
  const WidgetGallery({
    required this.templates,
    required this.createWidget,
    this.goals = false,
    super.key,
  });

  final GalleryTemplates Function() templates;
  final Future<CreationUndo?> Function() createWidget;
  final bool goals;

  @override
  State<WidgetGallery> createState() => _WidgetGalleryState();
}

class _WidgetGalleryState extends State<WidgetGallery> {
  bool busy = false;
  String? error;
  bool moreActive = false;
  bool showArchived = false;
  final expandedSources = <String>{};

  Future<void> run(Future<CreationUndo?> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final undo = await action();
      if (mounted &&
          undo != null &&
          ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, undo);
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not save your changes. Try again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = _templateRows();
    final content = SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: OdinLayout.windows
              ? MainAxisSize.min
              : MainAxisSize.max,
          spacing: 10,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.goals ? 'Add goal' : 'Add widget',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: widget.goals
                      ? 'Close goal gallery'
                      : 'Close widget gallery',
                  onPressed: busy ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            if (error case final message?)
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            Flexible(
              child: CustomScrollView(
                shrinkWrap: OdinLayout.windows,
                slivers: [
                  SliverList.list(
                    children: [
                      _heading('Use a template'),
                      ...rows,
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Row(
                          spacing: 10,
                          children: [
                            Expanded(child: Divider(color: border)),
                            Text('or', style: TextStyle(color: secondary)),
                            Expanded(child: Divider(color: border)),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: busy ? null : () => run(widget.createWidget),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          visualDensity: VisualDensity.standard,
                          side: BorderSide(color: theme.colorScheme.primary),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        icon: const Icon(Icons.add),
                        label: const Text('Create from scratch'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return PopScope(
      canPop: !busy,
      child: OdinLayout.windows
          ? Dialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: const BorderSide(color: border),
              ),
              child: SizedBox(width: 720, child: content),
            )
          : Dialog.fullscreen(child: content),
    );
  }

  Widget _heading(String name) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 4),
    child: Text(
      name,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(color: secondary),
    ),
  );

  Widget _disclosure(String name, bool expanded, VoidCallback onPressed) =>
      Center(
        child: TextButton.icon(
          onPressed: busy ? null : onPressed,
          iconAlignment: IconAlignment.end,
          icon: Icon(
            expanded ? Icons.expand_less : Icons.expand_more,
            size: 18,
          ),
          label: Text(name),
        ),
      );

  List<Widget> _templateRows() {
    final templates = widget.templates();
    final active = templates.active
        .where((source) => source.presets().isNotEmpty)
        .toList();
    final archived = templates.archived
        .where((source) => source.presets().isNotEmpty)
        .toList();
    final allActiveVisible = moreActive || active.length <= 3;
    void collapseActive() => setState(() {
      moreActive = false;
      showArchived = false;
    });
    void toggleArchived() => setState(() => showArchived = !showArchived);
    final rows = [
      for (final source in moreActive ? active : active.take(3))
        ..._sourceRows(source),
      if (!allActiveVisible)
        _disclosure(
          'More active trackers',
          false,
          () => setState(() => moreActive = true),
        ),
      if (allActiveVisible && archived.isNotEmpty)
        if (showArchived && moreActive) ...[
          _heading('Archived trackers'),
          for (final source in archived) ..._sourceRows(source),
          _disclosure('Hide archived trackers', true, toggleArchived),
        ] else if (showArchived)
          StickyDisclosure(
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _heading('Archived trackers'),
                for (final source in archived) ..._sourceRows(source),
              ],
            ),
            collapse: toggleArchived,
            footer: (collapse) =>
                _disclosure('Hide archived trackers', true, collapse),
          )
        else
          _disclosure('Show archived trackers', false, toggleArchived),
    ];
    return moreActive
        ? [
            StickyDisclosure(
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: rows,
              ),
              collapse: collapseActive,
              footer: (collapse) => _disclosure('Show less', true, collapse),
            ),
          ]
        : rows;
  }

  Iterable<Widget> _sourceRows(GallerySource source) sync* {
    final expanded = expandedSources.contains(source.id);
    final variants = source.presets();
    final theme = Theme.of(context);
    yield Semantics(
      expanded: expanded,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: _thumbnail(
          Opacity(
            opacity: source.archived ? .58 : 1,
            child: TrackerGlyph(source.icon, size: 22),
          ),
        ),
        title: Text(
          source.name,
          style: theme.textTheme.titleSmall?.copyWith(
            color: source.archived ? secondary : null,
          ),
        ),
        subtitle: Text(
          source.description,
          style: const TextStyle(color: secondary),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Text(
              '${variants.length} ${variants.length == 1 ? 'template' : 'templates'}',
              style: theme.textTheme.bodySmall?.copyWith(color: secondary),
            ),
            Icon(expanded ? Icons.expand_less : Icons.expand_more),
          ],
        ),
        onTap: busy
            ? null
            : () => setState(() {
                if (!expandedSources.remove(source.id)) {
                  expandedSources.add(source.id);
                }
              }),
      ),
    );
    yield const Divider(height: 1, color: border);
    for (final entry in expanded ? variants : const <GalleryEntry>[]) {
      yield Padding(
        padding: const EdgeInsetsDirectional.only(start: 16),
        child: _entry(entry),
      );
    }
  }

  Widget _thumbnail(Widget child) => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: raised,
      borderRadius: BorderRadius.circular(5),
    ),
    child: Center(child: child),
  );

  Widget _entry(GalleryEntry entry) => GalleryEntryRow(
    entry,
    goalTemplate: widget.goals,
    run: busy ? null : run,
  );
}

class GalleryEntryRow extends StatelessWidget {
  const GalleryEntryRow(
    this.entry, {
    this.goalTemplate = false,
    this.run,
    super.key,
  });

  final GalleryEntry entry;
  final bool goalTemplate;
  final void Function(Future<CreationUndo?> Function())? run;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 580;
    final value = entry.value?.call();
    final actionLabel = entry.added
        ? 'Remove from Statistics'
        : goalTemplate
        ? 'Set goal for ${entry.name}'
        : 'Add ${entry.name}';
    return Column(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: raised,
              borderRadius: BorderRadius.circular(5),
            ),
            child: value == null
                ? Icon(entry.icon, color: theme.colorScheme.primary, size: 22)
                : Padding(
                    padding: const EdgeInsets.all(4),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          value,
                          style: TextStyle(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
          title: Text(entry.name, style: theme.textTheme.titleSmall),
          subtitle: Text(
            entry.description,
            style: const TextStyle(color: secondary),
          ),
          onTap: run == null || entry.open == null
              ? null
              : () => run!(entry.open!),
          trailing: SizedBox(
            width: wide ? 44 + MediaQuery.textScalerOf(context).scale(44) : 44,
            child: Tooltip(
              message: actionLabel,
              excludeFromSemantics: true,
              child: OutlinedButton(
                onPressed: run == null ? null : () => run!(entry.toggle),
                style: OutlinedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  backgroundColor: entry.added ? raised : null,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    Icon(
                      entry.added ? Icons.check : Icons.add,
                      size: 18,
                      semanticLabel: wide ? null : actionLabel,
                    ),
                    if (wide)
                      Flexible(
                        child: Text(
                          entry.added
                              ? 'Added'
                              : goalTemplate
                              ? 'Set goal'
                              : 'Add',
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const Divider(height: 1, color: border),
      ],
    );
  }
}
