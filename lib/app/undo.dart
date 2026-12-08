import 'package:material_ui/material_ui.dart';

Future<void> runUndoableChange(
  BuildContext context,
  String message,
  Future<String?> Function() change,
  Future<bool> Function(String) undo,
) => showUndoableChange(ScaffoldMessenger.of(context), message, change, undo);

Future<void> showUndoableChange(
  ScaffoldMessengerState messenger,
  String message,
  Future<String?> Function() change,
  Future<bool> Function(String) undo,
) async {
  try {
    final operation = await change();
    if (!messenger.mounted || operation == null) return;
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 8),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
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
  } catch (_) {
    if (messenger.mounted) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save the change. Try again.')),
      );
    }
  }
}
