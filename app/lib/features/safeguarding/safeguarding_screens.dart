import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/session.dart';
import '../../data/admin_repository.dart';
import '../../data/safeguarding_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/text_dialog.dart';

String _error(Object e) => e is PostgrestException ? e.message : e is StateError ? e.message : '$e';

/// B-026: the form to report a safeguarding concern. Anyone signed in can
/// use it; it goes only to the named lead and deputy, and the reporter
/// cannot open it again after sending.
class ReportConcernScreen extends ConsumerStatefulWidget {
  const ReportConcernScreen({
    super.key,
    this.studentId,
    this.learnerName,
    this.source = 'app',
    this.context = const {},
    this.forLearner = false,
  });
  final String? studentId;
  final String? learnerName;
  final String source;
  final Map<String, dynamic> context;

  /// The learner's own app: simpler words ("Tell someone you trust").
  final bool forLearner;

  /// Opens the form. Returns true once sent.
  static Future<bool> open(
    BuildContext context, {
    String? studentId,
    String? learnerName,
    String source = 'app',
    Map<String, dynamic> extra = const {},
    bool forLearner = false,
  }) async =>
      await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => ReportConcernScreen(
          studentId: studentId,
          learnerName: learnerName,
          source: source,
          context: extra,
          forLearner: forLearner,
        ),
      )) ??
      false;

  @override
  ConsumerState<ReportConcernScreen> createState() => _ReportConcernScreenState();
}

class _ReportConcernScreenState extends ConsumerState<ReportConcernScreen> {
  final _what = TextEditingController();
  final _when = TextEditingController();
  late final _learner = TextEditingController(text: widget.learnerName ?? '');
  bool _sending = false;
  String? _problem;

  @override
  void dispose() {
    _what.dispose();
    _when.dispose();
    _learner.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_what.text.trim().isEmpty) {
      setState(() => _problem = widget.forLearner ? 'Write what happened' : 'Write what you saw or heard');
      return;
    }
    setState(() {
      _sending = true;
      _problem = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(safeguardingRepositoryProvider).report(
            what: _what.text,
            happened: _when.text,
            studentId: widget.studentId,
            learnerName: _learner.text,
            source: widget.source,
            context: widget.context,
          );
      ref.invalidate(concernsProvider);
      showMessage(messenger, concernSentMessage);
      navigator.pop(true);
    } catch (e) {
      setState(() {
        _sending = false;
        _problem = _error(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final learner = widget.forLearner;
    return Scaffold(
      appBar: AppBar(title: Text(learner ? 'Tell someone you trust' : 'Report a concern')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(learner
            ? 'If something is worrying you, or someone has hurt or upset you, tell us here. '
                'Only the person who keeps children safe at the academy reads it.'
            : 'For worries about a child\'s or adult\'s safety. It goes only to the academy\'s safeguarding lead '
                'and deputy. You will not be able to open it again after sending.'),
        const SizedBox(height: 8),
        Text('If someone is in danger now, call 999 (UK), 112 (Ireland) or 911 (US and Canada).',
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
        const SizedBox(height: 16),
        if (!learner)
          TextField(
            controller: _learner,
            decoration: const InputDecoration(labelText: 'Learner (if any)', border: OutlineInputBorder()),
          ),
        if (!learner) const SizedBox(height: 12),
        TextField(
          key: const Key('concern-what'),
          controller: _what,
          minLines: 4,
          maxLines: 8,
          maxLength: 4000,
          decoration: InputDecoration(
            labelText: learner ? 'What happened?' : 'What did you see or hear?',
            border: const OutlineInputBorder(),
            alignLabelWithHint: true,
          ),
        ),
        TextField(
          key: const Key('concern-when'),
          controller: _when,
          maxLength: 200,
          decoration: const InputDecoration(labelText: 'When did it happen?', border: OutlineInputBorder()),
        ),
        if (_problem != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(_problem!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        FilledButton.icon(
          onPressed: _sending ? null : _send,
          icon: const Icon(Icons.send),
          label: Text(learner ? 'Send' : 'Send to the safeguarding lead'),
        ),
      ]),
    );
  }
}

/// A small "Report a concern" button for class cards and menus.
class ReportConcernButton extends StatelessWidget {
  const ReportConcernButton({super.key, this.studentId, this.learnerName, required this.source});
  final String? studentId;
  final String? learnerName;
  final String source;

  @override
  Widget build(BuildContext context) => IconButton(
        visualDensity: VisualDensity.compact,
        tooltip: 'Report a concern',
        icon: const Icon(Icons.shield_outlined),
        onPressed: () => ReportConcernScreen.open(context, studentId: studentId, learnerName: learnerName, source: source),
      );
}

/// The lead's and deputy's list of concerns.
class ConcernsScreen extends ConsumerWidget {
  const ConcernsScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ConcernsScreen()));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final when = DateFormat('d MMM yyyy, HH:mm');
    return Scaffold(
      appBar: AppBar(title: const Text('Safeguarding concerns')),
      body: AsyncView(
        value: ref.watch(concernsProvider),
        onRetry: () => ref.invalidate(concernsProvider),
        builder: (items) => items.isEmpty
            ? const Center(child: Text('No concerns reported.'))
            : RefreshIndicator(
                onRefresh: () => ref.refresh(concernsProvider.future),
                child: ListView(padding: const EdgeInsets.all(12), children: [
                  for (final c in items)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(c.learnerName == null ? 'No learner named' : 'Learner: ${c.learnerName}',
                              style: Theme.of(context).textTheme.titleMedium),
                          Text('Reported ${when.format(c.createdAt.toLocal())} by '
                              '${c.reporterName.isEmpty ? 'someone no longer on Rattil' : c.reporterName}'
                              '${c.reporterRole.isEmpty ? '' : ' (${c.reporterRole})'} · ${c.sourceLabel}'),
                          if (c.happened.isNotEmpty) Text('When: ${c.happened}'),
                          if (c.context['scholar_name'] != null) Text('Scholar: ${c.context['scholar_name']}'),
                          const SizedBox(height: 6),
                          Text(c.what),
                          if (c.context['earlier_outcome'] != null)
                            Text('Earlier outcome: ${c.context['earlier_outcome']}',
                                style: Theme.of(context).textTheme.bodySmall),
                        ]),
                      ),
                    ),
                ]),
              ),
      ),
    );
  }
}

/// Shown at the top of every app for the named lead and deputy.
class SafeguardingLeadBar extends ConsumerWidget {
  const SafeguardingLeadBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(safeguardingStatusProvider).value;
    if (status == null || !status.isLead) return const SizedBox.shrink();
    final count = ref.watch(concernsProvider).value?.length;
    return Material(
      color: Theme.of(context).colorScheme.tertiaryContainer,
      child: InkWell(
        onTap: () => ConcernsScreen.open(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(children: [
            const Icon(Icons.shield_outlined, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Safeguarding lead${count == null ? '' : ' · $count ${count == 1 ? 'concern' : 'concerns'}'}',
                  maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const Text('Open'),
          ]),
        ),
      ),
    );
  }
}

/// Admin, Settings: name the safeguarding lead and deputy.
class SafeguardingSettingsCard extends ConsumerWidget {
  const SafeguardingSettingsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(safeguardingStatusProvider).value;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.shield_outlined),
        title: const Text('Safeguarding lead'),
        subtitle: Text(status == null
            ? 'Loading…'
            : !status.leadNamed
                ? 'Not named yet. Concerns are kept but nobody can read them.'
                : 'Lead: ${status.leadName ?? '—'}${status.deputyName == null ? ' · no deputy' : ' · Deputy: ${status.deputyName}'}'),
        trailing: const Icon(Icons.chevron_right),
        onTap: status == null ? null : () => _edit(context, ref, status),
      ),
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, SafeguardingStatus status) async {
    final messenger = ScaffoldMessenger.of(context);
    final demo = ref.read(sessionProvider)?.demo ?? true;
    final people = demo
        ? [for (final p in demoStaffForLead) (p.id, p.name)]
        : [
            for (final s in await ref.read(staffProvider.future))
              if (const {'admin', 'coordinator', 'qc', 'teacher'}.contains(s.role)) (s.id, s.name),
            if (ref.read(sessionProvider) case final me? when me.role.name == 'admin') (me.id, '${me.name} (you)'),
          ];
    if (!context.mounted) return;
    final result = await showDialog<(String?, String?)>(
      context: context,
      builder: (_) => _LeadsDialog(people: people, lead: status.leadId, deputy: status.deputyId),
    );
    if (result == null) return;
    try {
      await ref.read(safeguardingRepositoryProvider).setLeads(result.$1, result.$2);
      ref.invalidate(safeguardingStatusProvider);
      ref.invalidate(concernsProvider);
      showMessage(messenger, 'Safeguarding lead saved.');
    } catch (e) {
      showMessage(messenger, 'Could not save: ${_error(e)}');
    }
  }
}

class _LeadsDialog extends StatefulWidget {
  const _LeadsDialog({required this.people, this.lead, this.deputy});
  final List<(String, String)> people;
  final String? lead;
  final String? deputy;

  @override
  State<_LeadsDialog> createState() => _LeadsDialogState();
}

class _LeadsDialogState extends State<_LeadsDialog> {
  late String? _lead = widget.lead;
  late String? _deputy = widget.deputy;

  List<DropdownMenuItem<String?>> get _items => [
        const DropdownMenuItem(value: null, child: Text('Nobody')),
        for (final p in {for (final p in widget.people) p.$1: p}.values)
          DropdownMenuItem(value: p.$1, child: Text(p.$2, overflow: TextOverflow.ellipsis)),
      ];

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Safeguarding lead'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Only these two people read safeguarding concerns. Each is told at once when one is reported.'),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              isExpanded: true,
              initialValue: widget.people.any((p) => p.$1 == _lead) ? _lead : null,
              decoration: const InputDecoration(labelText: 'Lead (DSL)'),
              items: _items,
              onChanged: (v) => setState(() => _lead = v),
            ),
            DropdownButtonFormField<String?>(
              isExpanded: true,
              initialValue: widget.people.any((p) => p.$1 == _deputy) ? _deputy : null,
              decoration: const InputDecoration(labelText: 'Deputy'),
              items: _items,
              onChanged: (v) => setState(() => _deputy = v),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(context).pop((_lead, _deputy)), child: const Text('Save')),
        ],
      );
}
