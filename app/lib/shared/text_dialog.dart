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
  required List<(String, T)> actions,
}) =>
    showDialog<(T, String)>(
      context: context,
      builder: (_) => _TextDialog<T>(title: title, message: message, label: label, hint: hint, actions: actions),
    );

class _TextDialog<T> extends StatefulWidget {
  const _TextDialog({required this.title, this.message, this.label, this.hint, required this.actions});
  final String title;
  final String? message;
  final String? label;
  final String? hint;
  final List<(String, T)> actions;

  @override
  State<_TextDialog<T>> createState() => _TextDialogState<T>();
}

class _TextDialogState<T> extends State<_TextDialog<T>> {
  final _controller = TextEditingController();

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
