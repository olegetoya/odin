import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/layout.dart';
import 'review_facts.dart';
import 'review_workspace.dart';

class ReviewScreen extends StatefulWidget {
  const ReviewScreen(this.title, this.workspace, this.content, {super.key});
  final String title;
  final ReviewWorkspace workspace;
  final Widget Function(BuildContext, ReviewFacts) content;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  late var stream = widget.workspace.watch();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: SafeArea(
      child: StreamBuilder<ReviewFacts>(
        stream: stream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: TextButton(
                onPressed: () =>
                    setState(() => stream = widget.workspace.watch()),
                child: const Text('Could not load review. Retry'),
              ),
            );
          }
          final data = snapshot.data;
          if (data == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return SingleChildScrollView(
            // Leave room to scroll form actions above entry Undo messages.
            padding: const EdgeInsets.fromLTRB(
              OdinLayout.compactInset,
              OdinLayout.compactInset,
              OdinLayout.compactInset,
              80,
            ),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: OdinLayout.readingWidth,
                ),
                child: widget.content(context, data),
              ),
            ),
          );
        },
      ),
    ),
  );
}

class ReviewTextField extends StatefulWidget {
  const ReviewTextField(this.label, this.saved, this.onSave, {super.key});
  final String label;
  final String? saved;
  final Future<void> Function(String) onSave;

  @override
  State<ReviewTextField> createState() => ReviewTextFieldState();
}

class ReviewTextFieldState extends State<ReviewTextField> {
  late final text = TextEditingController(text: widget.saved ?? '');
  late ScaffoldMessengerState messenger;
  Timer? timer;
  String? pending;
  late String _committedText = widget.saved ?? '';

  @override
  void initState() {
    super.initState();
    text.addListener(_changed);
  }

  void _changed() {
    final value = text.value;
    if (!value.composing.isCollapsed || value.text == _committedText) return;
    _committedText = value.text;
    pending = value.text;
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 350), _saveInBackground);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    messenger = ScaffoldMessenger.of(context);
  }

  Future<void> flush() async {
    timer?.cancel();
    final value = pending;
    if (value == null) return;
    pending = null;
    try {
      await widget.onSave(value);
    } catch (_) {
      pending ??= value;
      if (messenger.mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Could not save the note.')),
        );
      }
      rethrow;
    }
  }

  void _saveInBackground() => unawaited(flush().onError((_, _) {}));

  @override
  void dispose() {
    _saveInBackground();
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: text,
    textCapitalization: TextCapitalization.sentences,
    minLines: 1,
    maxLines: 4,
    decoration: InputDecoration(labelText: widget.label),
  );
}
