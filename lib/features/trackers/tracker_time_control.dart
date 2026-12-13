import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/digital_input.dart';
import '../../app/obsidian.dart';
import '../../app/undo.dart';
import 'tracker.dart';
import 'tracker_repository.dart';
import 'tracker_time_dialog.dart';

class TrackerTimeControl extends StatelessWidget {
  const TrackerTimeControl({
    required this.duration,
    required this.value,
    required this.label,
    this.onSave,
    this.elapsed,
    super.key,
  });

  final bool duration;
  final int? value;
  final String label;
  final ValueChanged<int?>? onSave;
  final Widget? elapsed;

  static const holderWidth = 116.0;
  static const targetHeight = 48.0;
  static const faceHeight = 40.0;

  static ButtonStyle style(BuildContext context, double width) {
    final theme = Theme.of(context);
    return OutlinedButton.styleFrom(
      fixedSize: Size(width, faceHeight),
      minimumSize: Size(width, faceHeight),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.padded,
    ).copyWith(
      side: WidgetStateProperty.resolveWith(
        (states) => BorderSide(
          color: states.contains(WidgetState.focused)
              ? theme.colorScheme.primary
              : context.odin.border,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: holderWidth,
    height: targetHeight,
    child: Center(
      child: OutlinedButton(
        key: const ValueKey('tracker-time-holder'),
        style: style(context, holderWidth).copyWith(
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) =>
                elapsed != null || !states.contains(WidgetState.disabled)
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        onPressed: onSave == null || elapsed != null
            ? null
            : () async {
                final result = await editTrackerTime(
                  context,
                  value,
                  duration: duration,
                );
                if (context.mounted && result != null) onSave!(result.minutes);
              },
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: DefaultTextStyle.merge(
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
            child: elapsed ?? Text(label, maxLines: 1),
          ),
        ),
      ),
    ),
  );
}

class DurationQuickAction extends StatelessWidget {
  const DurationQuickAction({
    required this.trackerId,
    required this.day,
    required this.repository,
    required this.canStart,
    required this.session,
    super.key,
  });

  final String trackerId;
  final DateTime day;
  final TrackerRepository repository;
  final bool canStart;
  final DurationSession? session;

  @override
  Widget build(BuildContext context) {
    final running = session;
    return Tooltip(
      message: running != null
          ? 'Stop stopwatch'
          : canStart
          ? 'Start stopwatch'
          : 'Start stopwatch on Today',
      child: SizedBox.square(
        dimension: TrackerTimeControl.targetHeight,
        child: Center(
          child: OutlinedButton(
            style: TrackerTimeControl.style(
              context,
              TrackerTimeControl.faceHeight,
            ),
            onPressed: running != null
                ? () => _stop(context, running)
                : canStart
                ? () => runChange(context, () async {
                    await repository.startDuration(trackerId, day);
                    return null;
                  })
                : null,
            child: Icon(
              running == null ? Icons.play_arrow : Icons.stop,
              size: 20,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _stop(BuildContext context, DurationSession session) async {
    var capped = false, clockAdjusted = false;
    await saveChange(
      ScaffoldMessenger.of(context),
      () async {
        final result = await repository.stopDuration(trackerId, session);
        capped = result.capped;
        clockAdjusted = result.clockAdjusted;
        return result.operation;
      },
      undo: (message: 'Stopwatch stopped', restore: repository.undo),
      status: () {
        if (clockAdjusted) {
          return 'Some elapsed time could not be recovered after a clock change.';
        }
        if (capped) return 'Daily duration capped at 24 hours.';
        return null;
      },
    );
  }
}

class StopwatchLabel extends StatefulWidget {
  const StopwatchLabel(
    this.trackerId,
    this.session,
    this.repository, {
    super.key,
  });
  final String trackerId;
  final DurationSession session;
  final TrackerRepository repository;

  @override
  State<StopwatchLabel> createState() => _StopwatchLabelState();
}

class _StopwatchLabelState extends State<StopwatchLabel>
    with WidgetsBindingObserver {
  late final Timer _ticker;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() {}),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    try {
      await widget.repository.refreshDurationClock(
        widget.trackerId,
        widget.session,
      );
    } catch (_) {
      // The next stop retries the platform clock. Keep rendering the local estimate.
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ticker.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = widget.repository.elapsedDuration(widget.session);
    final display = [
      twoDigits(elapsed.inHours),
      twoDigits(elapsed.inMinutes % 60),
      twoDigits(elapsed.inSeconds % 60),
    ].join(':');
    return Text(
      display,
      semanticsLabel: 'Stopwatch elapsed $display',
      maxLines: 1,
    );
  }
}
