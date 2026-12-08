import 'dart:async';

import 'package:material_ui/material_ui.dart';

Future<void> runUndoableChange(
  BuildContext context,
  String message,
  Future<String?> Function() change,
  Future<bool> Function(String) undo,
) => showUndoableChange(ScaffoldMessenger.of(context), message, change, undo);

final _offers = Expando<_UndoOffer>();

class _UndoOffer {
  final elapsed = Stopwatch()..start();
  bool active = true;

  void cancel() {
    active = false;
  }
}

const _undoWindow = Duration(seconds: 5);

class _UndoMessage extends StatefulWidget {
  const _UndoMessage(this.message, this.offer, this.expire);
  final String message;
  final _UndoOffer offer;
  final VoidCallback expire;

  @override
  State<_UndoMessage> createState() => _UndoMessageState();
}

class _UndoMessageState extends State<_UndoMessage> {
  late final Timer timer;

  @override
  void initState() {
    super.initState();
    timer = Timer(_undoWindow - widget.offer.elapsed.elapsed, widget.expire);
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(widget.message);
}

Future<void> showUndoableChange(
  ScaffoldMessengerState messenger,
  String message,
  Future<String?> Function() change,
  Future<bool> Function(String) undo,
) async {
  try {
    final operation = await change();
    if (!messenger.mounted || operation == null) return;
    _offers[messenger]?.cancel();
    messenger.clearSnackBars();
    messenger.removeCurrentSnackBar();
    final offer = _UndoOffer();
    _offers[messenger] = offer;
    final controller = messenger.showSnackBar(
      SnackBar(
        content: _UndoMessage(message, offer, () {
          if (!offer.active || !messenger.mounted) return;
          offer.cancel();
          messenger.removeCurrentSnackBar();
        }),
        duration: _undoWindow,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            if (!offer.active || offer.elapsed.elapsed >= _undoWindow) return;
            offer.cancel();
            try {
              if (await undo(operation)) return;
            } catch (_) {
              if (messenger.mounted) {
                messenger.showSnackBar(
                  const SnackBar(content: Text('Could not undo the change.')),
                );
              }
              return;
            }
            if (messenger.mounted) {
              messenger.showSnackBar(
                const SnackBar(
                  content: Text('This change can no longer be undone.'),
                ),
              );
            }
          },
        ),
      ),
    );
    unawaited(controller.closed.then((_) => offer.cancel()));
  } catch (_) {
    if (messenger.mounted) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save the change. Try again.')),
      );
    }
  }
}
