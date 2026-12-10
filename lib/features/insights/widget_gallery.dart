import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/obsidian.dart';
import '../trackers/tracker.dart';
import '../trackers/tracker_icon_picker.dart';

typedef GalleryEntry = ({
  String name,
  String description,
  IconData icon,
  String? Function()? value,
  bool added,
  Future<void> Function() toggle,
  Future<void> Function()? open,
});

typedef GallerySource = ({
  String id,
  String name,
  String description,
  TrackerIcon icon,
  bool archived,
  bool available,
  List<GalleryEntry> Function() presets,
});

typedef GalleryTemplates = ({
  List<GalleryEntry> general,
  List<GallerySource> active,
  List<GallerySource> archived,
});

class WidgetGallery extends StatefulWidget {
  const WidgetGallery({
    required this.templates,
    required this.savedWidgets,
    required this.createWidget,
    this.goals = false,
    super.key,
  });

  final GalleryTemplates Function() templates;
  final List<GalleryEntry> Function() savedWidgets;
  final Future<void> Function() createWidget;
  final bool goals;

  @override
  State<WidgetGallery> createState() => _WidgetGalleryState();
}

class _WidgetGalleryState extends State<WidgetGallery> {
  bool saved = false;
  bool busy = false;
  String search = '';
  String? error;
  bool moreTemplates = false;
  bool moreActive = false;
  bool showArchived = false;
  final expandedSources = <String>{};

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not save widget changes. Try again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = search.trim().toLowerCase();
    final rows = saved
        ? [
            for (final entry in widget.savedWidgets())
              if (_matches(query, entry.name, entry.description)) _entry(entry),
          ]
        : _templateRows(query);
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
                  SliverToBoxAdapter(
                    child: Column(
                      spacing: 10,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _action(
                          widget.goals ? Icons.adjust : Icons.add,
                          widget.goals
                              ? 'Create custom goal'
                              : 'Create custom analysis',
                          widget.goals
                              ? 'Build a goal from scratch'
                              : 'Build your own statistics and charts',
                          widget.createWidget,
                        ),
                        SegmentedButton<bool>(
                          style: ButtonStyle(
                            shape: WidgetStatePropertyAll(
                              RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                            backgroundColor: WidgetStateProperty.resolveWith(
                              (states) => states.contains(WidgetState.selected)
                                  ? Color.alphaBlend(
                                      theme.colorScheme.primary.withValues(
                                        alpha: .18,
                                      ),
                                      raised,
                                    )
                                  : raised,
                            ),
                            foregroundColor: WidgetStatePropertyAll(
                              theme.colorScheme.onSurface,
                            ),
                          ),
                          showSelectedIcon: false,
                          segments: [
                            ButtonSegment(
                              value: false,
                              label: Text('Templates'),
                            ),
                            ButtonSegment(
                              value: true,
                              label: Text(
                                widget.goals ? 'My goals' : 'My widgets',
                              ),
                            ),
                          ],
                          selected: {saved},
                          onSelectionChanged: busy
                              ? null
                              : (values) =>
                                    setState(() => saved = values.single),
                        ),
                        TextField(
                          onChanged: (value) => setState(() => search = value),
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search),
                            hintText: saved
                                ? 'Search saved widgets'
                                : MediaQuery.sizeOf(context).width <
                                      340 *
                                          MediaQuery.textScalerOf(context)
                                              .scale(1)
                                ? 'Search templates'
                                : widget.goals
                                ? 'Search goals or trackers'
                                : 'Search widgets or trackers',
                          ),
                        ),
                      ],
                    ),
                  ),
                  SliverList.builder(
                    itemCount: rows.length,
                    itemBuilder: (_, index) => rows[index],
                  ),
                  if (rows.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          query.isNotEmpty
                              ? widget.goals
                                    ? 'No matching goals.'
                                    : 'No matching widgets.'
                              : widget.goals
                              ? 'Goals you create appear here.'
                              : 'Widgets you create appear here.',
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return OdinLayout.windows
        ? Dialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: border),
            ),
            child: SizedBox(width: 720, child: content),
          )
        : Dialog.fullscreen(child: content);
  }

  bool _matches(String query, String name, String description) =>
      '$name $description'.toLowerCase().contains(query);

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

  List<Widget> _templateRows(String query) {
    final (:general, :active, :archived) = widget.templates();
    final searching = query.isNotEmpty;
    final visibleGeneral = searching
        ? general.where(
            (entry) =>
                _matches(query, entry.name, '${entry.description} General'),
          )
        : moreTemplates
        ? general
        : general.take(3);
    final activeRows = [
      for (final source in searching || moreActive ? active : active.take(3))
        ..._sourceRows(source, query),
    ];
    final archivedRows = [
      if (searching || showArchived)
        for (final source in archived) ..._sourceRows(source, query),
    ];
    final allActiveVisible = moreActive || active.length <= 3;
    return [
      if (visibleGeneral.isNotEmpty) ...[
        _heading('General'),
        for (final entry in visibleGeneral) _entry(entry),
        if (!searching && general.length > 3)
          _disclosure(
            moreTemplates ? 'Show less' : 'More templates',
            moreTemplates,
            () => setState(() => moreTemplates = !moreTemplates),
          ),
      ],
      if (activeRows.isNotEmpty) ...[_heading('Your trackers'), ...activeRows],
      if (!searching && !allActiveVisible)
        _disclosure(
          'More active trackers',
          false,
          () => setState(() => moreActive = true),
        ),
      if (archivedRows.isNotEmpty) ...[
        _heading('Archived trackers'),
        ...archivedRows,
      ],
      if (!searching && allActiveVisible && archived.isNotEmpty)
        _disclosure(
          showArchived ? 'Hide archived trackers' : 'Show archived trackers',
          showArchived,
          () => setState(() => showArchived = !showArchived),
        ),
      if (!searching && moreActive)
        _disclosure(
          'Show less',
          true,
          () => setState(() {
            moreActive = false;
            showArchived = false;
          }),
        ),
    ];
  }

  Iterable<Widget> _sourceRows(GallerySource source, String query) sync* {
    final searching = query.isNotEmpty;
    final expanded = searching || expandedSources.contains(source.id);
    final variants = source.available
        ? source.presets()
        : const <GalleryEntry>[];
    final entries =
        searching && !_matches(query, source.name, source.description)
        ? variants
              .where((item) => _matches(query, item.name, item.description))
              .toList()
        : expanded
        ? variants
        : const <GalleryEntry>[];
    final available = variants.isNotEmpty;
    if (searching &&
        entries.isEmpty &&
        !_matches(query, source.name, source.description)) {
      return;
    }
    final theme = Theme.of(context);
    yield Semantics(
      expanded: available ? expanded : null,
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
        trailing: available
            ? Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  Text(
                    '${variants.length} ${variants.length == 1 ? 'template' : 'templates'}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: secondary,
                    ),
                  ),
                  Icon(expanded ? Icons.expand_less : Icons.expand_more),
                ],
              )
            : null,
        onTap: busy || searching || !available
            ? null
            : () => setState(() {
                if (!expandedSources.remove(source.id)) {
                  expandedSources.add(source.id);
                }
              }),
      ),
    );
    yield const Divider(height: 1, color: border);
    for (final entry in entries) {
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

  Widget _entry(GalleryEntry entry) => Builder(
    builder: (context) {
      final theme = Theme.of(context);
      final goalTemplate = widget.goals && !saved;
      final wide = MediaQuery.sizeOf(context).width >= 580;
      final value = entry.value?.call();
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
            onTap: busy || entry.open == null ? null : () => run(entry.open!),
            trailing: SizedBox(
              width: wide
                  ? 44 + MediaQuery.textScalerOf(context).scale(44)
                  : 44,
              child: Tooltip(
                message: entry.added
                    ? (widget.goals
                          ? 'Remove from Goals'
                          : 'Remove from Statistics')
                    : goalTemplate
                    ? 'Set goal for ${entry.name}'
                    : 'Add ${entry.name}',
                child: OutlinedButton(
                  onPressed: busy ? null : () => run(entry.toggle),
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
                      Icon(entry.added ? Icons.check : Icons.add, size: 18),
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
    },
  );

  Widget _action(
    IconData icon,
    String title,
    String detail,
    Future<void> Function() action,
  ) => Material(
    color: raised,
    borderRadius: BorderRadius.circular(6),
    child: InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: busy ? null : () => run(action),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          spacing: 4,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary),
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            Text(detail, style: const TextStyle(color: secondary)),
          ],
        ),
      ),
    ),
  );
}
