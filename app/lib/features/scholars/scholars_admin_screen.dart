import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../data/scholars_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/text_dialog.dart';
import 'scholars_screen.dart';

/// Admin, Settings, Scholars: the switches, scholars, the question queue,
/// library approvals, calls and concerns.
class ScholarsAdminScreen extends StatelessWidget {
  const ScholarsAdminScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ScholarsAdminScreen()));

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 5,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Scholars'),
            bottom: const TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
              Tab(text: 'Settings'),
              Tab(text: 'Questions'),
              Tab(text: 'Library'),
              Tab(text: 'Calls'),
              Tab(text: 'Concerns'),
            ]),
          ),
          body: const TabBarView(children: [
            _SettingsTab(),
            _QueueTab(),
            _ApprovalsTab(),
            _CallsTab(),
            _ConcernsTab(),
          ]),
        ),
      );
}

Future<void> _run(BuildContext context, WidgetRef ref, Future<void> Function() action, String done) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
    refreshScholars(ref);
    showMessage(messenger, done);
  } catch (e) {
    showMessage(messenger, scholarError(e));
  }
}

class _SettingsTab extends ConsumerWidget {
  const _SettingsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(scholarSettingsProvider),
        onRetry: () => ref.invalidate(scholarSettingsProvider),
        builder: (s) {
          Future<void> save(ScholarSettings next) async {
            final problem = next.problem;
            if (problem != null) {
              showMessage(ScaffoldMessenger.of(context), problem);
              return;
            }
            await _run(context, ref, () => ref.read(scholarsRepositoryProvider).saveSettings(next), 'Saved.');
          }

          Future<int?> number(String title, int now) async {
            final r = await showTextDialog<bool>(context, title: title, label: 'Now $now', hint: 'New value', actions: const [('Save', true)]);
            return r == null ? null : int.tryParse(r.$2);
          }

          final paid = s.prices.entries.where((e) => e.value > 0).map((e) => '${e.key} ${(e.value / 100).toStringAsFixed(2)}').toList();
          return ListView(padding: const EdgeInsets.all(12), children: [
            Text(
              'These are the switches for everyone. Modules & permissions can turn each one off for a role or one person.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            SwitchListTile(
              title: const Text('Ask a scholar'),
              subtitle: const Text('Parents and adult readers send questions'),
              value: s.askEnabled,
              onChanged: (v) => save(s.copyWith(ask: v)),
            ),
            SwitchListTile(
              title: const Text('Book a call with a scholar'),
              subtitle: const Text('Video calls run on Google Meet or in the app, as How classes run says'),
              value: s.bookEnabled,
              onChanged: (v) => save(s.copyWith(book: v)),
            ),
            SwitchListTile(
              title: const Text('Q&A library'),
              subtitle: const Text('Approved answers, without names, for everyone'),
              value: s.libraryEnabled,
              onChanged: (v) => save(s.copyWith(library: v)),
            ),
            ListTile(
              title: const Text('Answer within (hours)'),
              trailing: Text('${s.answerDueHours}'),
              onTap: () async {
                final v = await number('Answer within (hours)', s.answerDueHours);
                if (v != null) await save(s.copyWith(dueHours: v));
              },
            ),
            ListTile(
              title: const Text('Move or cancel a call up to (hours before)'),
              trailing: Text('${s.cancelHours}'),
              onTap: () async {
                final v = await number('Move or cancel up to (hours before)', s.cancelHours);
                if (v != null) await save(s.copyWith(cancelHours: v));
              },
            ),
            ListTile(
              title: const Text('Price per call'),
              subtitle: Text(paid.isEmpty
                  ? 'Free. Paid calls are not open yet: while a price is set, booking in that currency is refused.'
                  : '${paid.join(' · ')}. Paid calls are not open yet, so these calls cannot be booked.'),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () async {
                final r = await showTextDialog<bool>(context,
                    title: 'Price per call',
                    message: 'Enter e.g. "GBP 10, USD 12". Use 0 for free.',
                    label: 'Prices',
                    actions: const [('Save', true)]);
                if (r == null) return;
                final prices = <String, int>{...s.prices};
                for (final m in RegExp(r'([A-Za-z]{3})\s*([0-9]+(?:\.[0-9]{1,2})?)').allMatches(r.$2)) {
                  prices[m.group(1)!.toUpperCase()] = (double.parse(m.group(2)!) * 100).round();
                }
                await save(s.copyWith(prices: prices));
              },
            ),
            const Divider(),
            Text('  Scholars', style: Theme.of(context).textTheme.titleMedium),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text('Invite a scholar from Staff (role Scholar). A lead scholar can hand questions to others.'),
            ),
            ...ref.watch(scholarsListProvider).maybeWhen(
                  data: (list) => [
                    for (final sc in list)
                      ListTile(
                        title: Text(sc.name),
                        subtitle: Text('${sc.gender == 'female' ? 'Female' : 'Male'}${sc.isLead ? ' · Lead' : ''}${sc.active ? '' : ' · Off'}'),
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) => _run(
                            context,
                            ref,
                            () => ref.read(scholarsRepositoryProvider).saveScholar(sc.id,
                                active: v == 'active' ? !sc.active : null, isLead: v == 'lead' ? !sc.isLead : null),
                            'Saved.',
                          ),
                          itemBuilder: (_) => [
                            PopupMenuItem(value: 'active', child: Text(sc.active ? 'Turn off' : 'Turn on')),
                            PopupMenuItem(value: 'lead', child: Text(sc.isLead ? 'Not a lead scholar' : 'Make lead scholar')),
                          ],
                        ),
                      ),
                  ],
                  orElse: () => const [LinearProgressIndicator()],
                ),
          ]);
        },
      );
}

class _QueueTab extends ConsumerWidget {
  const _QueueTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(scholarQuestionsProvider),
        onRetry: () => ref.invalidate(scholarQuestionsProvider),
        builder: (all) {
          final now = clock.now().toUtc();
          final waiting = all.where((q) => !q.answered).toList()..sort((a, b) => a.dueAt.compareTo(b.dueAt));
          final scholars = ref.watch(scholarsListProvider).value ?? const <Scholar>[];
          if (waiting.isEmpty) return const Center(child: Text('No questions waiting.'));
          return ListView(padding: const EdgeInsets.all(12), children: [
            for (final q in waiting)
              Card(
                child: ListTile(
                  title: Text(q.body, maxLines: 3, overflow: TextOverflow.ellipsis),
                  subtitle: Text([
                    q.topicLabel,
                    q.askerName ?? 'Name kept private',
                    q.scholarName ?? 'Not assigned',
                    if (q.preferFemale) 'Female scholar asked',
                    q.overdue(now) ? 'OVERDUE' : 'Due ${callWhen(q.dueAt)}',
                  ].join(' · ')),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Assign',
                    icon: const Icon(Icons.assignment_ind_outlined),
                    onSelected: (id) => _run(context, ref, () => ref.read(scholarsRepositoryProvider).assign(q.id, id), 'Assigned.'),
                    itemBuilder: (_) => [
                      for (final s in scholars.where((s) => s.active && (!q.preferFemale || s.gender == 'female')))
                        PopupMenuItem(value: s.id, child: Text(s.name)),
                    ],
                  ),
                ),
              ),
          ]);
        },
      );
}

class _ApprovalsTab extends ConsumerWidget {
  const _ApprovalsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(scholarQuestionsProvider),
        onRetry: () => ref.invalidate(scholarQuestionsProvider),
        builder: (all) {
          final asks = all.where((q) => q.answered && q.allowPublish && q.publishStatus == 'none').toList();
          return ListView(padding: const EdgeInsets.all(12), children: [
            const Text('The asker allowed these in the library. Take out anything that could identify them, then approve.'),
            if (asks.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Nothing to approve.')),
            for (final q in asks)
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(q.topicLabel, style: Theme.of(context).textTheme.labelLarge),
                    Text(q.body),
                    const Divider(),
                    Text(q.answer ?? ''),
                    Wrap(spacing: 4, children: [
                      TextButton(onPressed: () => _approve(context, ref, q), child: const Text('Edit and approve')),
                      TextButton(
                        onPressed: () => _run(context, ref, () => ref.read(scholarsRepositoryProvider).rejectPublish(q.id), 'Kept out.'),
                        child: const Text('Keep out'),
                      ),
                    ]),
                  ]),
                ),
              ),
          ]);
        },
      );

  Future<void> _approve(BuildContext context, WidgetRef ref, ScholarQuestion q) async {
    final r = await showTextDialog<bool>(context,
        title: 'Question as published',
        message: 'Leave empty to publish the question as asked.',
        label: 'Question',
        hint: q.body,
        actions: const [('Approve', true)]);
    if (r == null || !context.mounted) return;
    await _run(context, ref,
        () => ref.read(scholarsRepositoryProvider).approvePublish(q.id, r.$2.isEmpty ? q.body : r.$2, q.answer ?? ''), 'Published.');
  }
}

class _CallsTab extends ConsumerWidget {
  const _CallsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(scholarCallsProvider),
        onRetry: () => ref.invalidate(scholarCallsProvider),
        builder: (all) => all.isEmpty
            ? const Center(child: Text('No calls booked.'))
            : ListView(padding: const EdgeInsets.all(12), children: [for (final c in all) CallCard(call: c)]),
      );
}

class _ConcernsTab extends ConsumerWidget {
  const _ConcernsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(scholarConcernsProvider),
        onRetry: () => ref.invalidate(scholarConcernsProvider),
        builder: (all) => all.isEmpty
            ? const Center(child: Text('No concerns reported.'))
            : ListView(padding: const EdgeInsets.all(12), children: [
                for (final c in all)
                  Card(
                    child: ListTile(
                      title: Text(c.details),
                      subtitle: Text([
                        if (c.reporterName != null) 'From ${c.reporterName}',
                        if (c.scholarName != null) 'Scholar ${c.scholarName}',
                        if (c.callAt != null) 'Call ${callWhen(c.callAt!)}',
                        c.handledAt == null ? 'Open' : 'Closed: ${c.outcome ?? ''}',
                      ].join(' · ')),
                      trailing: c.handledAt != null
                          ? null
                          : TextButton(onPressed: () => _close(context, ref, c), child: const Text('Close')),
                    ),
                  ),
              ]),
      );

  Future<void> _close(BuildContext context, WidgetRef ref, CallConcern c) async {
    final r = await showTextDialog<bool>(context,
        title: 'Close this concern', label: 'What was done', actions: const [('Close concern', true)]);
    if (r == null || !context.mounted) return;
    await _run(context, ref, () => ref.read(scholarsRepositoryProvider).closeConcern(c.id, r.$2), 'Closed.');
  }
}
