import 'package:material_ui/material_ui.dart';

import 'review_facts.dart';
import 'review_schedule.dart';
import 'review_workspace.dart';

class WelcomeAnchor extends StatefulWidget {
  const WelcomeAnchor(
    this.now,
    this.facts,
    this.workspace,
    this.openDay, {
    super.key,
  });
  final DateTime now;
  final ReviewFacts facts;
  final ReviewWorkspace workspace;
  final ValueChanged<DateTime> openDay;

  @override
  State<WelcomeAnchor> createState() => _WelcomeAnchorState();
}

class _WelcomeAnchorState extends State<WelcomeAnchor> {
  bool shown = false;

  @override
  Widget build(BuildContext context) {
    final missed = widget.facts.missedSinceLastReview(
      widget.now,
      graceEndMinute: ReviewSchedule(widget.facts.history.preferences)
          .lateCutoff,
    );
    if (!shown && missed.length >= 3) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !shown && ModalRoute.of(context)?.isCurrent == true) {
          shown = true;
          _welcome(missed);
        }
      });
    }
    return const SizedBox.shrink();
  }

  Future<void> _welcome(List<DateTime> missed) async {
    final streak = widget.facts.consistency(widget.now);
    final review = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Welcome back'),
        content: Text(
          '${missed.length} days without a full review.'
          '${streak.best > 0 ? '\nBest review streak: ${streak.best} days.' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Review missed days'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Continue from today'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    try {
      await widget.workspace.reviews.acknowledgeWelcome(widget.now);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save your choice.')),
        );
      }
    }
    if (!mounted || review != true) return;
    final date = await showDialog<DateTime>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Missed days'),
        content: SizedBox(
          width: 360,
          height: 300,
          child: ListView.builder(
            itemCount: missed.length,
            itemBuilder: (context, index) {
              final day = missed[index];
              return ListTile(
                title: Text(
                  MaterialLocalizations.of(context).formatFullDate(day),
                ),
                subtitle: Text(widget.facts.on(day).reviewLabel),
                onTap: () => Navigator.pop(context, day),
              );
            },
          ),
        ),
      ),
    );
    if (mounted && date != null) widget.openDay(date);
  }
}
