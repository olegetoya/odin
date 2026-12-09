import 'package:material_ui/material_ui.dart';

import 'day_conditions.dart';
import 'tracker.dart';
import 'tracker_repository.dart';

class DayMenu extends StatelessWidget {
  const DayMenu({
    required this.day,
    required this.today,
    required this.repository,
    this.freeze,
    this.freezeEnabled = true,
    this.extraActions = const [],
    super.key,
  });

  final DateTime day, today;
  final TrackerRepository repository;
  final TrackerSnapshot? freeze;
  final bool freezeEnabled;
  final List<({String label, VoidCallback run})> extraActions;

  @override
  Widget build(BuildContext context) {
    final canFreeze = freezeEnabled && freeze != null && day == today;
    if (!canFreeze && extraActions.isEmpty) return const SizedBox.shrink();
    return PopupMenuButton<int>(
      tooltip: 'Day actions',
      icon: const Icon(Icons.more_horiz),
      itemBuilder: (_) => [
        if (canFreeze)
          PopupMenuItem(
            value: -1,
            child: Text(
              freeze!.activeFreeze(today) != null
                  ? 'End Streak Freeze'
                  : 'Start Streak Freeze',
            ),
          ),
        if (canFreeze && extraActions.isNotEmpty) const PopupMenuDivider(),
        for (final (index, action) in extraActions.indexed)
          PopupMenuItem(value: index, child: Text(action.label)),
      ],
      onSelected: (index) {
        if (index == -1) {
          changeStreakFreeze(context, freeze!, repository, today);
        } else {
          extraActions[index].run();
        }
      },
    );
  }
}
