import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/obsidian.dart';
import '../../app/undo.dart';
import '../../app/sticky_disclosure.dart';
import '../../core/persistence/database.dart';
import '../trackers/tracker.dart';
import '../trackers/tracker_icon_picker.dart';

typedef GalleryEntry = ({
  String name,
  String description,
  IconData icon,
  String? Function()? value,
  bool added,
  String? presetKey,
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

Future<void> showWidgetGallery(
  BuildContext context,
  OdinDatabase db, {
  required GalleryTemplates Function() templates,
  required Future<CreationUndo?> Function() create,
  required Future<void> Function() refresh,
  bool goals = false,
}) async {
  final session = <Object, CreationUndo>{};
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => WidgetGallery(
      templates: templates,
      createWidget: create,
      session: session,
      refresh: refresh,
      goals: goals,
    ),
  );
  if (!context.mounted || session.isEmpty) return;
  final count = session.length;
  final noun = goals
      ? (count == 1 ? 'goal' : 'goals')
      : (count == 1 ? 'statistic' : 'statistics');
  await offerCreationUndo(context, '$count $noun added', () async {
    try {
      await db.transaction(() async {
        for (final undo in session.values.toList().reversed) {
          if (!await undo()) throw const _GalleryChanged();
        }
      });
      await refresh();
      return true;
    } on _GalleryChanged {
      return false;
    }
  });
}

class _GalleryChanged implements Exception {
  const _GalleryChanged();
}

class WidgetGallery extends StatefulWidget {
  const WidgetGallery({
    required this.templates,
    required this.createWidget,
    required this.session,
    required this.refresh,
    this.goals = false,
    super.key,
  });

  final GalleryTemplates Function() templates;
  final Future<CreationUndo?> Function() createWidget;
  final bool goals;
  final Map<Object, CreationUndo> session;
  final Future<void> Function() refresh;

  @override
  State<WidgetGallery> createState() => _WidgetGalleryState();
}

class _WidgetGalleryState extends State<WidgetGallery> {
  bool busy = false;
  String? error;
  bool moreActive = false;
  bool showArchived = false;
  final expandedSources = <String>{};

  Future<void> run(
    Future<CreationUndo?> Function() action, {
    String? presetKey,
    bool closeAfter = false,
  }) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final key = presetKey ?? Object();
      if (widget.session[key] case final remove?) {
        if (!await remove()) throw const _GalleryChanged();
        widget.session.remove(key);
      } else {
        final undo = await action();
        if (undo == null) return;
        widget.session[key] = undo;
      }
      await widget.refresh();
      if (mounted && closeAfter && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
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
                    widget.goals ? 'Add goal' : 'Add statistic',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: widget.goals
                      ? 'Close goal gallery'
                      : 'Close statistic gallery',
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
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Row(
                          spacing: 10,
                          children: [
                            Expanded(
                              child: Divider(color: context.odin.border),
                            ),
                            Text(
                              'or',
                              style: TextStyle(color: context.odin.secondary),
                            ),
                            Expanded(
                              child: Divider(color: context.odin.border),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () => run(widget.createWidget, closeAfter: true),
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
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.session.isEmpty
                        ? ''
                        : '${widget.session.length} added',
                    style: TextStyle(color: context.odin.secondary),
                    semanticsLabel: widget.session.isEmpty
                        ? null
                        : '${widget.session.length} added in this session',
                  ),
                ),
                FilledButton(
                  onPressed: busy ? null : () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
              ],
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
                side: BorderSide(color: context.odin.border),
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
      style: Theme.of(context).textTheme.labelLarge
          ?.copyWith(color: context.odin.secondary),
    ),
  );

  Widget _disclosure(String name, bool expanded, VoidCallback onPressed) =>
      DisclosureButton(name, expanded, busy ? null : onPressed);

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
            color: source.archived ? context.odin.secondary : null,
          ),
        ),
        subtitle: Text(
          source.description,
          style: TextStyle(color: context.odin.secondary),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Text(
              '${variants.length} ${variants.length == 1 ? 'template' : 'templates'}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: context.odin.secondary,
              ),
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
    yield Divider(height: 1, color: context.odin.border);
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
      color: context.odin.raised,
      borderRadius: BorderRadius.circular(5),
    ),
    child: Center(child: child),
  );

  Widget _entry(GalleryEntry entry) => GalleryEntryRow(
    entry,
    goalTemplate: widget.goals,
    sessionAdded: widget.session.containsKey(entry.presetKey),
    run: busy ? null : (action) => run(action, presetKey: entry.presetKey),
  );
}

class GalleryEntryRow extends StatelessWidget {
  const GalleryEntryRow(
    this.entry, {
    this.goalTemplate = false,
    this.sessionAdded = false,
    this.run,
    super.key,
  });

  final GalleryEntry entry;
  final bool goalTemplate, sessionAdded;
  final void Function(Future<CreationUndo?> Function())? run;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 580;
    final value = entry.value?.call();
    final added = entry.added || sessionAdded;
    final actionLabel = sessionAdded
        ? 'Remove from this session'
        : entry.added
        ? 'Already added'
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
              color: context.odin.raised,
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
            style: TextStyle(color: context.odin.secondary),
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
                onPressed: run == null || (entry.added && !sessionAdded)
                    ? null
                    : () => run!(entry.toggle),
                style: OutlinedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  backgroundColor: added ? context.odin.raised : null,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    Icon(
                      added ? Icons.check : Icons.add,
                      size: 18,
                      semanticLabel: wide ? null : actionLabel,
                    ),
                    if (wide)
                      Flexible(
                        child: Text(
                          added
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
        Divider(height: 1, color: context.odin.border),
      ],
    );
  }
}
