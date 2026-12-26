import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException, PostgrestException;

import '../core/theme.dart';
import 'async_view.dart' show friendlyError;

/// The one plain sentence for any error shown to a person (B-313). Maps
/// server errors by their code, never by their text, and never shows a
/// database's own words.
String userMessage(Object e) {
  if (e is PostgrestException) {
    switch (e.code) {
      case '42501':
        return "You can't do this with your account. If you think you should, ask the academy.";
      case '23505' || '23P01':
        return 'This clashes with something already saved. Refresh and try again.';
      case '22023' || 'P0001' || 'P0002':
        return _sentence(e.message);
      case '40001':
        return 'Someone else changed this just now. Refresh and try again.';
    }
    return 'Something went wrong on our side. Please try again.';
  }
  if (e is FunctionException) {
    final details = e.details;
    final error = details is Map ? details['error'] : null;
    return error is String && error.trim().isNotEmpty && error.length < 200
        ? error
        : 'Something went wrong on our side. Please try again.';
  }
  return friendlyError(e);
}

/// The server's words for people, as a sentence: a capital first letter and
/// a full stop at the end.
String _sentence(String m) {
  final t = m.trim();
  if (t.isEmpty) return 'Something went wrong on our side. Please try again.';
  final s = t[0].toUpperCase() + t.substring(1);
  return RegExp(r'[.!?]$').hasMatch(s) ? s : '$s.';
}

/// The red filled confirm for actions that cannot be undone.
final ButtonStyle destructiveStyle = FilledButton.styleFrom(backgroundColor: RattilColors.bad, foregroundColor: Colors.white);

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
  bool destructive = false,
  String? mustType,
}) =>
    showDialog<(T, String)>(
      context: context,
      builder: (_) => _TextDialog<T>(
          title: title,
          message: message,
          label: label,
          hint: hint,
          initial: initial,
          actions: actions,
          destructive: destructive,
          mustType: mustType),
    );

class _TextDialog<T> extends StatefulWidget {
  const _TextDialog(
      {required this.title,
      this.message,
      this.label,
      this.hint,
      this.initial = '',
      required this.actions,
      this.destructive = false,
      this.mustType});
  final String title;
  final String? message;
  final String? label;
  final String? hint;

  /// Text already in the field (editing something saved).
  final String initial;
  final List<(String, T)> actions;

  /// The last action cannot be undone: a red filled button.
  final bool destructive;

  /// The last action stays off until the field holds exactly this.
  final String? mustType;

  @override
  State<_TextDialog<T>> createState() => _TextDialogState<T>();
}

class _TextDialogState<T> extends State<_TextDialog<T>> {
  late final _controller = TextEditingController(text: widget.initial)..addListener(_changed);

  void _changed() {
    if (widget.mustType != null) setState(() {});
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final must = widget.mustType;
    final typed = must == null || _controller.text.trim() == must;
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (widget.message != null) ...[Text(widget.message!), const SizedBox(height: 12)],
          TextField(
            controller: _controller,
            minLines: must == null ? 2 : 1,
            maxLines: must == null ? 5 : 1,
            autofocus: true,
            textCapitalization: must == null ? TextCapitalization.sentences : TextCapitalization.none,
            autocorrect: must == null,
            decoration: InputDecoration(labelText: widget.label, hintText: widget.hint),
          ),
          if (must != null) ...[
            const SizedBox(height: 6),
            Text('Type $must in capital letters.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: RattilColors.ink2)),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        for (final (i, (label, value)) in widget.actions.indexed)
          i == widget.actions.length - 1
              ? FilledButton(
                  style: widget.destructive ? destructiveStyle : null,
                  onPressed: typed ? () => Navigator.of(context).pop((value, _controller.text.trim())) : null,
                  child: Text(label))
              : TextButton(onPressed: () => Navigator.of(context).pop((value, _controller.text.trim())), child: Text(label)),
      ],
    );
  }
}

/// Shows [text] at once, replacing any message still on screen.
void showMessage(ScaffoldMessengerState messenger, String text) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Asks before a high-impact change and says what it will do. True to go on.
///
/// Red filled confirm only for actions that cannot be undone
/// ([destructive]); everything else keeps the black filled confirm.
Future<bool> confirmAction(BuildContext context,
        {required String title, required String message, required String confirm, String cancel = 'Cancel', bool destructive = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(cancel)),
          FilledButton(style: destructive ? destructiveStyle : null, onPressed: () => Navigator.pop(c, true), child: Text(confirm)),
        ],
      ),
    ) ??
    false;
