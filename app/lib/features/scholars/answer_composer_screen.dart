import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../data/scholars_repository.dart';
import '../../shared/text_dialog.dart';
import 'scholars_screen.dart';

/// A scholar's unsent answer, kept on this phone (B-233).
class AnswerDraft {
  const AnswerDraft({this.body = '', this.references = ''});
  final String body;
  final String references;
  bool get isEmpty => body.trim().isEmpty && references.trim().isEmpty;
}

/// Drafts by question id, in the phone's shared preferences.
class AnswerDrafts {
  static String _key(String questionId) => 'scholar.answer_draft.$questionId';

  static Future<AnswerDraft> load(String questionId) async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key(questionId));
      if (raw == null) return const AnswerDraft();
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return AnswerDraft(body: m['body'] as String? ?? '', references: m['references'] as String? ?? '');
    } catch (_) {
      return const AnswerDraft();
    }
  }

  static Future<void> save(String questionId, AnswerDraft d) async {
    final prefs = await SharedPreferences.getInstance();
    if (d.isEmpty) {
      await prefs.remove(_key(questionId));
    } else {
      await prefs.setString(_key(questionId), jsonEncode({'body': d.body, 'references': d.references}));
    }
  }

  static Future<void> clear(String questionId) async => (await SharedPreferences.getInstance()).remove(_key(questionId));
}

/// B-233: the full-screen answer editor. The question on top, a large
/// answer field, optional references, a preview of what the asker sees, and
/// Send answer. The draft saves itself as the scholar types; leaving and
/// coming back keeps it.
class AnswerComposerScreen extends ConsumerStatefulWidget {
  const AnswerComposerScreen({super.key, required this.question});
  final ScholarQuestion question;

  static Future<bool?> open(BuildContext context, ScholarQuestion question) => Navigator.of(context)
      .push(MaterialPageRoute<bool>(builder: (_) => AnswerComposerScreen(question: question)));

  @override
  ConsumerState<AnswerComposerScreen> createState() => _AnswerComposerScreenState();
}

class _AnswerComposerScreenState extends ConsumerState<AnswerComposerScreen> {
  final _body = TextEditingController();
  final _refs = TextEditingController();
  Timer? _debounce;
  bool _loaded = false;
  bool _preview = false;
  bool _busy = false;
  bool _sent = false;
  String? _savedNote;

  @override
  void initState() {
    super.initState();
    AnswerDrafts.load(widget.question.id).then((d) {
      if (!mounted) return;
      _body.text = d.body;
      _refs.text = d.references;
      setState(() {
        _loaded = true;
        if (!d.isEmpty) _savedNote = 'Draft from before';
      });
    });
    _body.addListener(_changed);
    _refs.addListener(_changed);
  }

  void _changed() {
    if (!_loaded) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), _saveDraft);
  }

  Future<void> _saveDraft() async {
    if (_sent) return;
    await AnswerDrafts.save(widget.question.id, AnswerDraft(body: _body.text, references: _refs.text));
    if (mounted) setState(() => _savedNote = 'Draft saved');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    // Leaving keeps what was typed.
    if (_loaded && !_sent) unawaited(AnswerDrafts.save(widget.question.id, AnswerDraft(body: _body.text, references: _refs.text)));
    _body.dispose();
    _refs.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    if (_body.text.trim().isEmpty) {
      showMessage(messenger, 'Write the answer first.');
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(scholarsRepositoryProvider).answer(widget.question.id, _body.text, references: _refs.text);
      _sent = true;
      _debounce?.cancel();
      await AnswerDrafts.clear(widget.question.id);
      refreshScholars(ref);
      navigator.pop(true);
      showMessage(messenger, 'Answer sent. The asker has been told.');
    } catch (e) {
      showMessage(messenger, scholarError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.question;
    final text = Theme.of(context).textTheme;
    final overdue = q.overdue(clock.now().toUtc());
    return Scaffold(
      appBar: AppBar(
        title: const Text('Your answer'),
        actions: [
          TextButton(
            onPressed: () => setState(() => _preview = !_preview),
            child: Text(_preview ? 'Edit' : 'Preview'),
          ),
        ],
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${q.isFollowUp ? 'Follow-up · ' : ''}${q.topicLabel} · ${q.askerName ?? 'Name kept private'}',
                        style: text.labelLarge),
                    const SizedBox(height: 6),
                    Text(q.body, style: text.bodyLarge),
                    const SizedBox(height: 6),
                    Text(overdue ? 'Overdue: answer was due ${callWhen(q.dueAt)}' : 'Answer by ${callWhen(q.dueAt)}',
                        style: text.bodySmall?.copyWith(color: overdue ? RattilColors.bad : RattilColors.ink2)),
                  ]),
                ),
              ),
              const SizedBox(height: 16),
              if (_preview) ...[
                Text('What the asker sees', style: text.titleMedium),
                const SizedBox(height: 8),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: AnswerView(
                      scholarName: 'You',
                      answer: _body.text.trim().isEmpty ? 'Nothing written yet.' : _body.text.trim(),
                      references: _refs.text.trim(),
                    ),
                  ),
                ),
              ] else ...[
                TextField(
                  key: const ValueKey('answer-body'),
                  controller: _body,
                  minLines: 10,
                  maxLines: null,
                  maxLength: 4000,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Answer', alignLabelWithHint: true),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('answer-references'),
                  controller: _refs,
                  minLines: 2,
                  maxLines: 5,
                  maxLength: 1000,
                  decoration: const InputDecoration(
                    labelText: 'References (optional)',
                    hintText: 'For example: Quran 2:286; Sahih al-Bukhari 1117',
                    alignLabelWithHint: true,
                  ),
                ),
              ],
              if (_savedNote != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(_savedNote!, style: text.bodySmall?.copyWith(color: RattilColors.ink2)),
                ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _busy ? null : _send,
                icon: const Icon(Icons.send_outlined),
                label: const Text('Send answer'),
              ),
            ]),
    );
  }
}

/// An answer as the asker sees it: who answered, the answer, the
/// references and the disclaimer.
class AnswerView extends StatelessWidget {
  const AnswerView({super.key, required this.scholarName, required this.answer, this.references = ''});
  final String scholarName;
  final String answer;
  final String references;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('$scholarName answered', style: text.labelLarge),
      const SizedBox(height: 4),
      Text(answer),
      if (references.trim().isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('References', style: text.labelLarge),
        Text(references.trim(), style: text.bodyMedium?.copyWith(color: RattilColors.ink2)),
      ],
      const SizedBox(height: 6),
      Text(answerDisclaimer, style: text.bodySmall),
    ]);
  }
}
