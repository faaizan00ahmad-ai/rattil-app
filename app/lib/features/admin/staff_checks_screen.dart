import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../core/formats.dart';
import '../../core/roles.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../data/admin_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/text_dialog.dart';

/// R4-12 (B-028): a Teacher's or QC's safer-hiring checks. The Admin records
/// each one (the server keeps who and when); anyone else who opens it sees
/// the same page read-only.
class StaffChecksScreen extends ConsumerWidget {
  const StaffChecksScreen({super.key, required this.staffId});
  final String staffId;

  static Future<void> open(BuildContext context, String staffId) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => StaffChecksScreen(staffId: staffId)));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final checks = ref.watch(staffChecksProvider(staffId));
    return Scaffold(
      appBar: AppBar(title: const Text('Checks')),
      body: AsyncView(
        value: checks,
        what: 'the checks',
        onRetry: () => ref.invalidate(staffChecksProvider(staffId)),
        builder: (saved) => _ChecksForm(key: ValueKey(staffId), staffId: staffId, saved: saved),
      ),
    );
  }
}

class _ChecksForm extends ConsumerStatefulWidget {
  const _ChecksForm({super.key, required this.staffId, required this.saved});
  final String staffId;
  final StaffChecks saved;

  @override
  ConsumerState<_ChecksForm> createState() => _ChecksFormState();
}

class _ChecksFormState extends ConsumerState<_ChecksForm> {
  late StaffChecks _saved = widget.saved;
  late StaffChecks _draft = widget.saved;
  late final _notes = TextEditingController(text: widget.saved.notes ?? '');
  bool _saving = false;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  bool get _changed {
    if ((_notes.text.trim()) != (_saved.notes ?? '')) return true;
    return StaffCheckKind.values
        .any((k) => _draft.dateOf(k) != _saved.dateOf(k) || _draft.expiryOf(k) != _saved.expiryOf(k));
  }

  @override
  Widget build(BuildContext context) {
    final admin = ref.watch(sessionProvider)?.role == AppRole.admin;
    final name = ref.watch(staffProvider).value?.where((s) => s.id == widget.staffId).firstOrNull?.name;
    final text = Theme.of(context).textTheme;
    final now = clock.now();
    final list = ListView(padding: const EdgeInsets.all(16), children: [
      Text('Probation ends ${shortDate(_draft.probationEnds, year: true)}', key: const Key('checks-probation'), style: text.titleMedium),
      const SizedBox(height: 4),
      Text([?name, 'Started ${shortDate(_draft.startedOn, year: true)}'].join(' · '), style: text.bodySmall),
      const SizedBox(height: 12),
      Card(
        child: Column(children: [
          for (final k in StaffCheckKind.values) _tile(k, now, admin),
        ]),
      ),
      const SizedBox(height: 12),
      TextField(
        key: const Key('checks-notes'),
        controller: _notes,
        readOnly: !admin,
        minLines: 2,
        maxLines: 6,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(labelText: 'Notes', alignLabelWithHint: true),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 8),
      if (!admin) Text('Only the Admin can record checks.', style: text.bodySmall),
    ]);
    if (!admin) return list;
    // The Admin's Save stays in view below the list.
    return Column(children: [
      Expanded(child: list),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _saving || !_changed ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Save checks'),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _tile(StaffCheckKind k, DateTime now, bool admin) {
    final state = _draft.stateOf(k, now);
    final date = _draft.dateOf(k);
    final expires = _draft.expiryOf(k);
    final changed = date != _saved.dateOf(k) || expires != _saved.expiryOf(k);
    final rec = _draft.recorded[k.key];
    final subtitle = date == null
        ? 'Not recorded'
        : [
            'Done ${shortDate(date, year: true)}',
            if (changed) 'not saved yet' else if (rec != null) 'recorded by ${rec.by}, ${shortDate(rec.at, year: true)}',
            if (expires != null) 'expires ${shortDate(expires, year: true)}',
          ].join(' · ');
    return ListTile(
      key: Key('check-${k.key}'),
      title: Text(k.title),
      subtitle: Text(subtitle),
      trailing: switch (state) {
        CheckState.missing => const StatusPill('Missing', tone: PillTone.bad),
        CheckState.expired => const StatusPill('Expired', tone: PillTone.bad),
        CheckState.soon => const StatusPill('Expires soon', tone: PillTone.warn),
        CheckState.done => const Icon(Icons.check),
      },
      onTap: admin && !_saving ? () => _pick(k) : null,
    );
  }

  /// The check's date, then (police certificate, training) its expiry.
  Future<void> _pick(StaffCheckKind k) async {
    final now = clock.now();
    final today = DateTime(now.year, now.month, now.day);
    final current = _draft.dateOf(k);
    final date = await showDatePicker(
      context: context,
      helpText: k.title,
      initialDate: current != null && !current.isAfter(today) ? current : today,
      firstDate: DateTime(today.year - 30),
      lastDate: today,
    );
    if (date == null || !mounted) return;
    DateTime? expires;
    if (k.hasExpiry) {
      final was = _draft.expiryOf(k);
      final limit = DateTime(date.year + 30, date.month, date.day);
      expires = await showDatePicker(
        context: context,
        helpText: 'Expires on',
        initialDate: was != null && !was.isBefore(date) && !was.isAfter(limit) ? was : DateTime(date.year + 3, date.month, date.day),
        firstDate: date,
        lastDate: limit,
      );
      if (expires == null || !mounted) return;
    }
    setState(() => _draft = _draft.withCheck(k, date, expires: expires));
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      final notes = _notes.text.trim();
      final saved = await ref
          .read(adminRepositoryProvider)
          .saveStaffChecks(widget.staffId, _draft.withNotes(notes.isEmpty ? null : notes));
      if (!mounted) return;
      setState(() {
        _saved = saved;
        _draft = saved;
        _saving = false;
      });
      showMessage(messenger, 'Checks saved.');
      ref.invalidate(staffChecksProvider(widget.staffId));
    } catch (e) {
      if (mounted) setState(() => _saving = false);
      showMessage(messenger, 'Could not save: ${friendlyError(e)}');
    }
  }
}
