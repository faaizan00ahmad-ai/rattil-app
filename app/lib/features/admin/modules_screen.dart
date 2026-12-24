import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../shared/info_button.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/session.dart';
import '../../core/roles.dart';
import '../../data/modules_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/text_dialog.dart';

String _errorText(Object e) => switch (e) {
      PostgrestException(:final message) => message,
      StateError(:final message) => message,
      _ => 'Could not save. Please try again.',
    };

/// B-068: the Admin switches every module on or off for everyone, per role
/// and per person. The Coordinator can look but not change.
class ModulesScreen extends ConsumerStatefulWidget {
  const ModulesScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ModulesScreen()));

  @override
  ConsumerState<ModulesScreen> createState() => _ModulesScreenState();
}

class _ModulesScreenState extends ConsumerState<ModulesScreen> {
  final _search = TextEditingController();
  String? _role; // null: every role

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool get _canEdit => ref.read(sessionProvider)?.role == AppRole.admin;

  @override
  Widget build(BuildContext context) {
    final book = ref.watch(moduleBookProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Modules & permissions')),
      body: AsyncView(
        value: book,
        onRetry: () => refreshModules(ref),
        builder: (book) {
          final roles = [for (final r in roleOrder) if (book.catalogue.any((m) => m.appliesTo(r))) r];
          final q = _search.text.trim().toLowerCase();
          final shown = [
            for (final m in book.catalogue)
              if ((_role == null || m.appliesTo(_role!)) &&
                  (q.isEmpty || '${m.name} ${m.description} ${m.area} ${m.key}'.toLowerCase().contains(q)))
                m,
          ];
          final areas = [...{for (final m in shown) m.area}];
          return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
            // One line; the rules are behind the "i".
            Row(children: [
              Expanded(
                child: Text(_canEdit ? 'For everyone, a role or one person.' : 'Only the Admin changes these.',
                    style: Theme.of(context).textTheme.bodySmall),
              ),
              const InfoButton(
                title: 'Modules',
                text: 'A person\'s setting beats their role\'s, and a role\'s beats everyone\'s. '
                    '"Same as everyone" follows the next level up. Modules with a lock are always on.',
              ),
            ]),
            const SizedBox(height: 8),
            TextField(
              controller: _search,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search modules', isDense: true),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
              ChoiceChip(
                label: const Text('Everyone'),
                visualDensity: VisualDensity.compact,
                selected: _role == null,
                onSelected: (_) => setState(() => _role = null),
              ),
              for (final r in roles)
                ChoiceChip(
                  label: Text(roleTitle(r)),
                  visualDensity: VisualDensity.compact,
                  selected: _role == r,
                  onSelected: (_) => setState(() => _role = r),
                ),
            ]),
            Card(
              child: ListTile(
                leading: const Icon(Icons.person_search),
                title: const Text('Set for one person'),
                subtitle: const Text('A staff member, parent, learner or reader'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ModulePeopleScreen())),
              ),
            ),
            if (shown.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('No modules match.', textAlign: TextAlign.center)),
            for (final area in areas) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                child: Text(area, style: Theme.of(context).textTheme.titleMedium),
              ),
              for (final m in shown.where((m) => m.area == area)) _ModuleCard(module: m, book: book, role: _role, canEdit: _canEdit),
            ],
          ]);
        },
      ),
    );
  }
}

class _ModuleCard extends ConsumerWidget {
  const _ModuleCard({required this.module, required this.book, required this.role, required this.canEdit});
  final AppModule module;
  final ModuleBook book;
  final String? role;
  final bool canEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = module;
    final everyone = book.everyoneOn(m);
    return Card(
      key: Key('module-${m.key}'),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ListTile(
            title: Text(m.name),
            subtitle: Text([
              m.description,
              if (m.gate != null && !m.locked) 'Also the switch in Settings.',
              if (role == null && !m.locked)
                m.roles.isEmpty ? 'For guests without an account: one switch for everyone.' : 'For ${m.roles.map(roleTitle).join(', ')}.',
            ].join(' ')),
            trailing: m.locked
                ? const Tooltip(message: 'Always on', child: Icon(Icons.lock_outline))
                // B-182: in a role's view, everyone's switch is text, not a second control.
                : role != null
                ? Text('Everyone: ${everyone ? 'on' : 'off'}', key: Key('everyone-text-${m.key}'),
                    style: Theme.of(context).textTheme.bodySmall)
                : Switch(
                    key: Key('everyone-${m.key}'),
                    value: everyone,
                    onChanged: canEdit ? (v) => setModule(context, ref, m.key, 'global', v) : null,
                  ),
            onTap: m.locked || role != null || m.roles.isEmpty ? null : () => _RolesSheet.open(context, m),
          ),
          if (role != null && !m.locked)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 12, 4),
              child: _ChoiceRow(
                label: '${roleTitle(role!)}: ${book.roleOn(m, role!) ? 'on' : 'off'}',
                value: book.roleSetting(m.key, role!),
                keyPrefix: 'role-${m.key}',
                onChanged: canEdit ? (v) => setOrClear(context, ref, m.key, 'role', v, role: role) : null,
              ),
            ),
        ]),
      ),
    );
  }
}

/// Every role of one module, opened from the "Everyone" list.
class _RolesSheet extends ConsumerWidget {
  const _RolesSheet(this.module);
  final AppModule module;

  static Future<void> open(BuildContext context, AppModule m) =>
      showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => _RolesSheet(m));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final book = ref.watch(moduleBookProvider).value;
    final canEdit = ref.watch(sessionProvider)?.role == AppRole.admin;
    final m = module;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(m.name, style: Theme.of(context).textTheme.titleLarge),
            // B-182: what "everyone" is, as text.
            if (book != null)
              Text('Everyone: ${book.everyoneOn(m) ? 'on' : 'off'}', key: const Key('roles-everyone'), style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 8),
            if (book != null)
              for (final r in [for (final r in roleOrder) if (m.appliesTo(r)) r, ...m.roles.where((r) => !roleOrder.contains(r))])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: _ChoiceRow(
                    label: '${roleTitle(r)}: ${book.roleOn(m, r) ? 'on' : 'off'}',
                    value: book.roleSetting(m.key, r),
                    keyPrefix: 'role-${m.key}-$r',
                    onChanged: canEdit ? (v) => setOrClear(context, ref, m.key, 'role', v, role: r) : null,
                  ),
                ),
          ]),
        ),
      ),
    );
  }
}

/// Same as everyone / On / Off (B-182).
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({required this.label, required this.value, required this.keyPrefix, required this.onChanged});
  final String label;
  final bool? value;
  final String keyPrefix;
  final ValueChanged<bool?>? onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Text(label),
          SegmentedButton<int>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
            segments: [
              ButtonSegment(value: 0, label: Text('Same as everyone', key: Key('$keyPrefix-inherit'))),
              ButtonSegment(value: 1, label: Text('On', key: Key('$keyPrefix-on'))),
              ButtonSegment(value: 2, label: Text('Off', key: Key('$keyPrefix-off'))),
            ],
            selected: {value == null ? 0 : (value! ? 1 : 2)},
            onSelectionChanged: onChanged == null ? null : (s) => onChanged!(switch (s.first) { 1 => true, 2 => false, _ => null }),
          ),
        ],
      );
}

/// Saves one switch and reloads everyone's modules.
Future<void> setModule(BuildContext context, WidgetRef ref, String key, String scope, bool on, {String? role, String? personId}) =>
    setOrClear(context, ref, key, scope, on, role: role, personId: personId);

Future<void> setOrClear(BuildContext context, WidgetRef ref, String key, String scope, bool? on,
    {String? role, String? personId}) async {
  final messenger = ScaffoldMessenger.of(context);
  final repo = ref.read(modulesRepositoryProvider);
  // Off for everyone hides it from every account at once: ask first.
  if (scope == 'global' && on == false) {
    final name = moduleCatalog.where((m) => m.key == key).firstOrNull?.name ?? 'this';
    final ok = await confirmAction(
      context,
      title: 'Turn off $name for everyone?',
      message: 'Every account loses it at once, unless a role or person is switched on separately.',
      confirm: 'Turn off',
    );
    if (!ok) return;
  }
  try {
    if (on == null) {
      await repo.clear(key, scope, role: role, personId: personId);
    } else {
      await repo.set(key, scope, role: role, personId: personId, enabled: on);
    }
    refreshModules(ref);
  } catch (e) {
    showMessage(messenger, _errorText(e));
  }
}

/// Pick the person whose modules to set.
class ModulePeopleScreen extends ConsumerStatefulWidget {
  const ModulePeopleScreen({super.key});

  @override
  ConsumerState<ModulePeopleScreen> createState() => _ModulePeopleScreenState();
}

class _ModulePeopleScreenState extends ConsumerState<ModulePeopleScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Set for one person')),
        body: AsyncView(
          value: ref.watch(modulePeopleProvider),
          onRetry: () => ref.invalidate(modulePeopleProvider),
          builder: (people) {
            final q = _search.text.trim().toLowerCase();
            final shown = [for (final p in people) if (q.isEmpty || '${p.name} ${p.role}'.toLowerCase().contains(q)) p];
            return ListView(padding: const EdgeInsets.all(12), children: [
              TextField(
                controller: _search,
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search by name', isDense: true),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              for (final p in shown)
                ListTile(
                  leading: CircleAvatar(child: Text(p.name.isEmpty ? '?' : p.name[0])),
                  title: Text(p.name.isEmpty ? '(no name)' : p.name),
                  subtitle: Text(roleTitle(p.role).replaceFirst(RegExp(r's$'), '')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => PersonModulesScreen.open(context, p),
                ),
            ]);
          },
        ),
      );
}

/// "Modules for this person": each module's value and where it comes from,
/// with Inherit / On / Off.
class PersonModulesScreen extends ConsumerWidget {
  const PersonModulesScreen({super.key, required this.person});
  final ModulePerson person;

  static Future<void> open(BuildContext context, ModulePerson p) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PersonModulesScreen(person: p)));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canEdit = ref.watch(sessionProvider)?.role == AppRole.admin;
    return Scaffold(
      appBar: AppBar(title: Text(person.name.isEmpty ? 'Modules' : person.name)),
      body: AsyncView(
        value: ref.watch(moduleBookProvider),
        onRetry: () => refreshModules(ref),
        builder: (book) {
          final mods = [for (final m in book.catalogue) if (m.appliesTo(person.role)) m];
          final areas = [...{for (final m in mods) m.area}];
          return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
            Text('Modules for this person', style: Theme.of(context).textTheme.titleMedium),
            Text('"Same as everyone" follows their role (${roleTitle(person.role)}).', style: Theme.of(context).textTheme.bodySmall),
            for (final area in areas) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                child: Text(area, style: Theme.of(context).textTheme.titleSmall),
              ),
              for (final m in mods.where((m) => m.area == area))
                Builder(builder: (context) {
                  final st = book.state(m.key, personId: person.id, role: person.role);
                  return Card(
                    key: Key('person-module-${m.key}'),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [
                          Expanded(child: Text(m.name, style: Theme.of(context).textTheme.titleSmall)),
                          if (m.locked) const Icon(Icons.lock_outline, size: 18),
                        ]),
                        Text('${st.enabled ? 'On' : 'Off'} · ${st.source.label}', key: Key('person-state-${m.key}')),
                        if (!m.locked) ...[
                          const SizedBox(height: 4),
                          _ChoiceRow(
                            label: '',
                            value: st.personSetting,
                            keyPrefix: 'person-${m.key}',
                            onChanged:
                                canEdit ? (v) => setOrClear(context, ref, m.key, 'person', v, personId: person.id) : null,
                          ),
                        ],
                      ]),
                    ),
                  );
                }),
            ],
          ]);
        },
      ),
    );
  }
}
