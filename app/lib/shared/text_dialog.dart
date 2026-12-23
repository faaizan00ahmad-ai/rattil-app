import 'package:material_ui/material_ui.dart';

/// Asks for a short text. Returns the chosen action's value and the text, or
/// null if dismissed. The dialog owns its controller, so it stays valid
/// while the dialog animates closed.
Future<(T, String)?> showTextDialog<T>(
  BuildContext context, {
  required String title,
  String? message,
  String? label,
  String? hint,
  String initial = '',
  required List<(String, T)> actions,
}) =>
    showDialog<(T, String)>(
      context: context,
      builder: (_) => _TextDialog<T>(title: title, message: message, label: label, hint: hint, initial: initial, actions: actions),
    );

class _TextDialog<T> extends StatefulWidget {
  const _TextDialog({required this.title, this.message, this.label, this.hint, this.initial = '', required this.actions});
  final String title;
  final String? message;
  final String? label;
  final String? hint;

  /// Text already in the field (editing something saved).
  final String initial;
  final List<(String, T)> actions;

  @override
  State<_TextDialog<T>> createState() => _TextDialogState<T>();
}

class _TextDialogState<T> extends State<_TextDialog<T>> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (widget.message != null) ...[Text(widget.message!), const SizedBox(height: 12)],
            TextField(
              controller: _controller,
              minLines: 2,
              maxLines: 5,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: widget.label, hintText: widget.hint),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          for (final (i, (label, value)) in widget.actions.indexed)
            i == widget.actions.length - 1
                ? FilledButton(onPressed: () => Navigator.of(context).pop((value, _controller.text.trim())), child: Text(label))
                : TextButton(onPressed: () => Navigator.of(context).pop((value, _controller.text.trim())), child: Text(label)),
        ],
      );
}

/// Shows [text] at once, replacing any message still on screen.
void showMessage(ScaffoldMessengerState messenger, String text) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Asks before a high-impact change and says what it will do. True to go on.
Future<bool> confirmAction(BuildContext context, {required String title, required String message, required String confirm, String cancel = 'Cancel'}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(cancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(confirm)),
        ],
      ),
    ) ??
    false;
