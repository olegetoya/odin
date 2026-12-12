import 'dart:async';

import 'package:material_ui/material_ui.dart';

typedef UndoFeedback = ({
  String message,
  Future<bool> Function(String) restore,
});

Future<void> runChange(
  BuildContext context,
  Future<String?> Function() change, {
  UndoFeedback? undo,
}) => saveChange(ScaffoldMessenger.of(context), change, undo: undo);

typedef CreationUndo = Future<bool> Function();

Future<void> offerCreationUndo(
  BuildContext context,
  String message,
  CreationUndo undo,
) => runChange(
  context,
  () async => message,
  undo: (message: message, restore: (_) => undo()),
);

final _offers = Expando<_UndoOffer>();
final _pageRevisions = Expando<int>();

void dismissPageUndo(ScaffoldMessengerState? messenger) {
  if (messenger == null) return;
  _pageRevisions[messenger] = (_pageRevisions[messenger] ?? 0) + 1;
  final offer = _offers[messenger];
  if (offer?.active == true) {
    offer!.cancel();
    messenger.removeCurrentSnackBar();
  }
}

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

Future<void> saveChange(
  ScaffoldMessengerState messenger,
  Future<String?> Function() change, {
  UndoFeedback? undo,
  String? Function()? status,
}) async {
  final page = _pageRevisions[messenger];
  try {
    final operation = await change();
    if (!messenger.mounted || _pageRevisions[messenger] != page) return;
    final message = status?.call();
    if (operation == null || undo == null) {
      if (message != null) {
        messenger.showSnackBar(SnackBar(content: Text(message)));
      }
      return;
    }
    _offers[messenger]?.cancel();
    messenger.clearSnackBars();
    messenger.removeCurrentSnackBar();
    final offer = _UndoOffer();
    _offers[messenger] = offer;
    final controller = messenger.showSnackBar(
      SnackBar(
        content: _UndoMessage(message ?? undo.message, offer, () {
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
              if (await undo.restore(operation)) return;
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
