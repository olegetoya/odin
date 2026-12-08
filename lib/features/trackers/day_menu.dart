import 'package:material_ui/material_ui.dart';

import '../../app/undo.dart';
import 'day_conditions.dart';
import 'tracker.dart';
import 'tracker_repository.dart';

enum _DayAction { setRest, cancelRest, freeze }

class DayMenu extends StatelessWidget {
  const DayMenu({
    required this.day,
    required this.today,
    required this.rest,
    required this.repository,
    this.freeze,
    this.freezeEnabled = true,
    super.key,
  });

  final DateTime day;
  final DateTime today;
  final RestScope? rest;
  final TrackerRepository repository;
  final TrackerSnapshot? freeze;
  final bool freezeEnabled;

  @override
  Widget build(BuildContext context) {
    final editable = !day.isBefore(today);
    return PopupMenuButton<_DayAction>(
      tooltip: 'Day actions',
      icon: const Icon(Icons.more_horiz),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: _DayAction.setRest,
          enabled: editable,
          child: const Text('Set rest day'),
        ),
        if (freezeEnabled && freeze != null && day == today)
          PopupMenuItem(
            value: _DayAction.freeze,
            child: Text(
              freeze!.freezeActive
                  ? 'End Streak Freeze'
                  : 'Start Streak Freeze',
            ),
          ),
        if (rest != null)
          PopupMenuItem(
            value: _DayAction.cancelRest,
            enabled: editable,
            child: const Text('Cancel rest day'),
          ),
      ],
      onSelected: (action) async {
        if (action == _DayAction.freeze) {
          await changeStreakFreeze(context, freeze!, repository);
          return;
        }
        if (action == _DayAction.cancelRest) {
          await _save(context, null);
          return;
        }
        final scope = await showDialog<RestScope>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('Set rest day'),
            children: [
              for (final option in RestScope.values)
                SimpleDialogOption(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 14,
                  ),
                  onPressed: () => Navigator.pop(context, option),
                  child: Semantics(
                    selected: option == rest,
                    child: Text(
                      option == RestScope.tasks
                          ? 'Tasks only'
                          : 'Tasks & habits',
                    ),
                  ),
                ),
            ],
          ),
        );
        if (context.mounted && scope != null) await _save(context, scope);
      },
    );
  }

  Future<void> _save(BuildContext context, RestScope? scope) =>
      runUndoableChange(
        context,
        scope == null ? 'Rest day cancelled' : 'Rest day set',
        () => repository.setRest(day, scope),
        repository.undo,
      );
}
