import 'package:flutter/services.dart' show FilteringTextInputFormatter, LengthLimitingTextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/ayah_range.dart';
import '../data/surah_names.dart';

/// What the person has picked in an [AyahRangeField]: the surah, the first
/// and last ayah, and the surah it ends in when that is another one.
/// [range] is the finished range, or null while it is empty or not right
/// ([problem] says why).
class AyahRangeController extends ChangeNotifier {
  AyahRangeController([AyahRange? initial]) {
    fromAyah.addListener(notifyListeners);
    toAyah.addListener(notifyListeners);
    set(initial);
  }

  int? _surah;
  int? _endSurah;
  bool _otherSurah = false;
  final fromAyah = TextEditingController();
  final toAyah = TextEditingController();

  /// The person changed it (the QC sends only ranges they touched).
  bool changed = false;

  int? get surah => _surah;
  int? get endSurah => _endSurah;
  bool get otherSurah => _otherSurah;

  int? get _from => int.tryParse(fromAyah.text.trim());
  int? get _to => int.tryParse(toAyah.text.trim());

  bool get isEmpty => _surah == null && _endSurah == null && fromAyah.text.trim().isEmpty && toAyah.text.trim().isEmpty;

  /// Why the range is not right yet, or null when it is fine or empty. An
  /// empty "To ayah" in one surah means just the first ayah.
  String? problem({String Function(int surah)? nameOf}) {
    if (isEmpty) return null;
    if (_surah == null) return 'Choose a surah.';
    if (_from == null) return 'Write the first ayah.';
    if (_otherSurah && _endSurah == null) return 'Choose the surah it ends in.';
    final to = _to ?? (_otherSurah ? null : _from);
    if (to == null) return 'Write the last ayah.';
    return ayahRangeProblem(_surah, _from, _otherSurah ? _endSurah : _surah, to, nameOf: nameOf);
  }

  AyahRange? get range {
    if (isEmpty || problem() != null) return null;
    final end = _otherSurah ? _endSurah! : _surah!;
    return AyahRange(fromSurah: _surah!, fromAyah: _from!, toSurah: end, toAyah: _to ?? _from!);
  }

  void set(AyahRange? r) {
    _surah = r?.fromSurah;
    _otherSurah = r != null && r.toSurah != r.fromSurah;
    _endSurah = _otherSurah ? r!.toSurah : null;
    fromAyah.text = r == null ? '' : '${r.fromAyah}';
    toAyah.text = r == null ? '' : '${r.toAyah}';
    notifyListeners();
  }

  void pickSurah(int surah) {
    _surah = surah;
    changed = true;
    notifyListeners();
  }

  void pickEndSurah(int surah) {
    _endSurah = surah;
    changed = true;
    notifyListeners();
  }

  void setOtherSurah(bool on) {
    _otherSurah = on;
    if (!on) _endSurah = null;
    changed = true;
    notifyListeners();
  }

  void clear() {
    set(null);
    changed = true;
  }

  /// For the screens' drafts on this phone: "surah|from|endSurah|to|other".
  String get draft => isEmpty ? '' : '${_surah ?? ''}|${fromAyah.text}|${_endSurah ?? ''}|${toAyah.text}|${_otherSurah ? 1 : 0}';

  void restore(String? draft) {
    final p = (draft ?? '').split('|');
    if (p.length != 5) {
      set(null);
      return;
    }
    _surah = int.tryParse(p[0]);
    _endSurah = int.tryParse(p[2]);
    _otherSurah = p[4] == '1';
    fromAyah.text = p[1];
    toAyah.text = p[3];
    notifyListeners();
  }

  @override
  void dispose() {
    fromAyah.dispose();
    toAyah.dispose();
    super.dispose();
  }
}

/// R6-1: a lesson or homework as ayahs: a surah (number and name from the
/// bundled Quran data), from ayah, to ayah, and "Ends in another surah".
/// Checked against each surah's number of ayahs; Clear empties it. [id]
/// prefixes the keys of its parts (`<id>-surah`, `<id>-from`, `<id>-to`,
/// `<id>-other`, `<id>-end-surah`, `<id>-clear`).
class AyahRangeField extends ConsumerWidget {
  const AyahRangeField({super.key, required this.id, required this.label, required this.controller, this.onChanged});
  final String id;
  final String label;
  final AyahRangeController controller;

  /// Called after each change by the person.
  final VoidCallback? onChanged;

  void _changed() {
    controller.changed = true;
    onChanged?.call();
  }

  Future<void> _pick(BuildContext context, List<String>? names, {required bool end}) async {
    final n = await pickSurah(context, names, title: end ? 'The surah it ends in' : 'Choose a surah');
    if (n == null) return;
    end ? controller.pickEndSurah(n) : controller.pickSurah(n);
    onChanged?.call();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names = ref.watch(surahNamesProvider).value;
    String nameOf(int s) => surahLabel(names, s);
    final text = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final range = controller.range;
        final s = controller.surah;
        // A surah chosen, no ayah yet: how many it has, not an error.
        final waiting = s != null && controller.fromAyah.text.trim().isEmpty && !controller.otherSurah;
        final problem = waiting ? null : controller.problem(nameOf: nameOf);
        final note = waiting
            ? '${nameOf(s)} has ${ayahCountOf(s)} ayahs. Write the first ayah.'
            : problem ??
                (range != null ? '${nameOf(range.fromSurah)} ${range.label}' : 'Choose the surah, then the first and last ayah.');
        Widget surahBox(String key, String label, int? value, {required bool end}) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                key: ValueKey(key),
                borderRadius: BorderRadius.circular(8),
                onTap: () => _pick(context, names, end: end),
                child: InputDecorator(
                  decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.arrow_drop_down)),
                  isEmpty: value == null,
                  child: Text(value == null ? '' : '$value · ${nameOf(value)}', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            );
        Widget ayahBox(String key, TextEditingController c, String label) => TextField(
              key: ValueKey(key),
              controller: c,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
              onChanged: (_) => _changed(),
              decoration: InputDecoration(labelText: label),
            );
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(label, style: text.titleSmall)),
              if (!controller.isEmpty)
                TextButton(
                  key: ValueKey('$id-clear'),
                  onPressed: () {
                    controller.clear();
                    onChanged?.call();
                  },
                  child: const Text('Clear'),
                ),
            ]),
            const SizedBox(height: 6),
            surahBox('$id-surah', 'Surah', s, end: false),
            if (controller.otherSurah) surahBox('$id-end-surah', 'Ends in surah', controller.endSurah, end: true),
            Row(children: [
              Expanded(child: ayahBox('$id-from', controller.fromAyah, 'From ayah')),
              const SizedBox(width: 12),
              Expanded(child: ayahBox('$id-to', controller.toAyah, 'To ayah')),
            ]),
            SwitchListTile(
              key: ValueKey('$id-other'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Ends in another surah'),
              value: controller.otherSurah,
              onChanged: (on) {
                controller.setOtherSurah(on);
                onChanged?.call();
              },
            ),
            Text(note,
                key: ValueKey('$id-note'),
                style: text.bodySmall?.copyWith(color: problem == null ? null : Theme.of(context).colorScheme.error)),
          ]),
        );
      },
    );
  }
}

/// A list of the 114 surahs to choose from, with a search by number or
/// name. Returns the surah's number.
Future<int?> pickSurah(BuildContext context, List<String>? names, {String title = 'Choose a surah'}) =>
    showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SizedBox(
        height: MediaQuery.sizeOf(c).height * 0.8,
        child: _SurahList(names: names, title: title),
      ),
    );

class _SurahList extends StatefulWidget {
  const _SurahList({required this.names, required this.title});
  final List<String>? names;
  final String title;

  @override
  State<_SurahList> createState() => _SurahListState();
}

class _SurahListState extends State<_SurahList> {
  String _query = '';

  static String _fold(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  List<int> get _matches {
    final q = _fold(_query);
    return [
      for (var n = 1; n <= 114; n++)
        if (q.isEmpty || (int.tryParse(q) != null ? '$n'.startsWith(q) : _fold(surahLabel(widget.names, n)).contains(q))) n,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final matches = _matches;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              key: const ValueKey('surah-search'),
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Number or name'),
            ),
          ),
          Expanded(
            child: matches.isEmpty
                ? const Center(child: Text('No surah matches.'))
                : ListView.builder(
                    itemCount: matches.length,
                    itemBuilder: (c, i) {
                      final n = matches[i];
                      return ListTile(
                        key: ValueKey('surah-pick-$n'),
                        leading: SizedBox(width: 36, child: Text('$n', textAlign: TextAlign.end)),
                        title: Text(surahLabel(widget.names, n), maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${ayahCountOf(n)} ayahs'),
                        onTap: () => Navigator.pop(context, n),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}
