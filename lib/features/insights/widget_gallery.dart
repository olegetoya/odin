import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import '../../app/obsidian.dart';

typedef GalleryEntry = ({
  String name,
  String description,
  IconData icon,
  String? value,
  bool added,
  Future<void> Function()? add,
  Future<void> Function()? open,
});

class WidgetGallery extends StatefulWidget {
  const WidgetGallery({
    required this.entries,
    required this.createWidget,
    required this.createGoal,
    required this.manageSources,
    super.key,
  });

  final Map<String, List<GalleryEntry>> Function(bool saved) entries;
  final Future<void> Function() createWidget, createGoal, manageSources;

  @override
  State<WidgetGallery> createState() => _WidgetGalleryState();
}

class _WidgetGalleryState extends State<WidgetGallery> {
  bool saved = false;
  bool busy = false;
  String search = '';
  String? error;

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
    final rows = <Widget>[];
    final wide = MediaQuery.sizeOf(context).width >= 580;
    for (final section in widget.entries(saved).entries) {
      final entries = section.value
          .where(
            (entry) => '${section.key} ${entry.name} ${entry.description}'
                .toLowerCase()
                .contains(query),
          )
          .toList();
      if (entries.isEmpty) continue;
      if (section.key.isNotEmpty) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Text(
              section.key,
              style: theme.textTheme.labelLarge?.copyWith(color: secondary),
            ),
          ),
        );
      }
      for (final entry in entries) {
        rows.add(
          Column(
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
                  child: entry.value == null
                      ? Icon(
                          entry.icon,
                          color: theme.colorScheme.primary,
                          size: 22,
                        )
                      : Padding(
                          padding: const EdgeInsets.all(4),
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                entry.value!,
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
                onTap: busy || entry.open == null
                    ? null
                    : () => run(entry.open!),
                trailing: entry.add == null && !entry.added
                    ? const Icon(Icons.chevron_right)
                    : OutlinedButton(
                        onPressed: busy || entry.added
                            ? null
                            : () => run(entry.add!),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6),
                          ),
                          minimumSize: const Size(44, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        child: Tooltip(
                          message: entry.added
                              ? 'Already added'
                              : 'Add ${entry.name}',
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 4,
                            children: [
                              Icon(
                                entry.added ? Icons.check : Icons.add,
                                size: 18,
                              ),
                              if (wide) Text(entry.added ? 'Added' : 'Add'),
                            ],
                          ),
                        ),
                      ),
              ),
              const Divider(height: 1, color: border),
            ],
          ),
        );
      }
    }
    final content = SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          spacing: 10,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Add widget',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close widget gallery',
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
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      spacing: 10,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        IntrinsicHeight(
                          child: Row(
                            spacing: 8,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: _action(
                                  Icons.add,
                                  'Create widget',
                                  'Build your own chart or statistic',
                                  widget.createWidget,
                                ),
                              ),
                              Expanded(
                                child: _action(
                                  Icons.adjust,
                                  'Create goal',
                                  'Set a target and track your progress',
                                  widget.createGoal,
                                ),
                              ),
                            ],
                          ),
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
                          segments: const [
                            ButtonSegment(
                              value: false,
                              label: Text('Templates'),
                            ),
                            ButtonSegment(
                              value: true,
                              label: Text('My widgets'),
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
                                : 'Search templates or trackers',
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
                          query.isNotEmpty ? 'No matching widgets.' : 'Saved, hidden and Today-only widgets appear here when they are absent from Insights.',
                        ),
                      ),
                    ),
                  if (!saved)
                    SliverToBoxAdapter(
                      child: TextButton.icon(
                        onPressed: busy
                            ? null
                            : () => run(widget.manageSources),
                        icon: const Icon(Icons.functions),
                        label: const Text('Create combined source'),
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
            child: SizedBox(
              width: 720,
              height: MediaQuery.sizeOf(context).height * .85,
              child: content,
            ),
          )
        : Dialog.fullscreen(child: content);
  }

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
