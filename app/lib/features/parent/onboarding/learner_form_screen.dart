import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain.dart';
import '../../../data/catalog.dart';
import 'learner_draft.dart';

/// Add or edit one learner. Returns the [LearnerDraft] with Navigator.pop.
class LearnerFormScreen extends StatefulWidget {
  const LearnerFormScreen({super.key, required this.catalog, required this.country, this.initial, this.prefill});
  final Catalog catalog;
  final Country country;
  String get currency => country.currency;
  final LearnerDraft? initial;

  /// A new learner with some details filled in (the parent themselves).
  final LearnerDraft? prefill;

  @override
  State<LearnerFormScreen> createState() => _LearnerFormScreenState();
}

class _LearnerFormScreenState extends State<LearnerFormScreen> {
  final _form = GlobalKey<FormState>();
  late LearnerDraft _d = widget.initial ?? widget.prefill ?? const LearnerDraft();
  late final _name = TextEditingController(text: _d.fullName);
  late final _age = TextEditingController(text: _d.age?.toString() ?? '');
  bool _triedSave = false;

  /// The parent chose the team themselves (an edited learner already has one).
  late bool _teamChosen = widget.initial != null;

  /// For a recommended female team: the parent picks Teacher and QC one by one.
  late bool _separate = widget.initial != null && widget.initial!.teacherGender != widget.initial!.qcGender;

  @override
  void dispose() {
    _name.dispose();
    _age.dispose();
    super.dispose();
  }

  bool get _recommended =>
      femaleTeamRecommended(gender: _d.gender, category: _d.category, age: int.tryParse(_age.text));

  /// D1: for girls 10+ and women nothing is preselected until the parent
  /// chooses; for everyone else male stays preselected (no extra cost).
  void _syncTeam() {
    if (_recommended && !_teamChosen) {
      _d = _d.withTeam(null, null);
    } else if (!_recommended) {
      _d = _d.withTeam(_d.teacherGender ?? Gender.male, _d.qcGender ?? Gender.male);
      _separate = false;
    }
  }

  void _change(LearnerDraft d) => setState(() {
        _d = d;
        _syncTeam();
      });

  void _pickTeam(Gender? teacher, Gender? qc) => setState(() {
        _teamChosen = true;
        _d = _d.withTeam(teacher, qc);
      });

  void _save() {
    setState(() => _triedSave = true);
    final valid = _form.currentState!.validate();
    if (!valid || _d.preferredSlotId == null || !_d.choicesComplete) return;
    Navigator.of(context).pop(_d.copyWith(
      fullName: _name.text.trim(),
      age: int.parse(_age.text),
      // B-008: no add-on while Class recordings is off.
      recordingAddon: _d.recordingAddon && widget.catalog.recordingsEnabled,
    ));
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      );

  Widget _missing(String text) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(text, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      );

  String _money(int cents) =>
      NumberFormat.simpleCurrency(name: widget.currency, decimalDigits: cents % 100 == 0 ? 0 : 2).format(cents / 100);

  int get _premium => widget.catalog.femalePremium(_d.category, _d.classMinutes, widget.currency);

  Widget _genderPicker(Gender? value, ValueChanged<Gender> onChanged, {int premium = 0}) => SegmentedButton<Gender>(
        segments: [
          for (final g in Gender.values)
            ButtonSegment(
              value: g,
              label: Text(g == Gender.female && premium > 0 ? '${g.label} (+${_money(premium)})' : g.label),
            ),
        ],
        selected: {?value},
        emptySelectionAllowed: true,
        showSelectedIcon: false,
        onSelectionChanged: (s) {
          if (s.isNotEmpty) onChanged(s.first);
        },
      );

  Widget _option(String title, String subtitle, bool selected, VoidCallback onTap) => Card(
        margin: const EdgeInsets.only(bottom: 6),
        child: ListTile(
          leading: Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
              color: selected ? Theme.of(context).colorScheme.primary : null),
          title: Text(title),
          subtitle: subtitle.isEmpty ? null : Text(subtitle),
          onTap: onTap,
        ),
      );

  /// Girls 10+ and women (D1): "Female team (recommended)" first, with its
  /// price, then "Male team"; nothing chosen until the parent picks.
  List<Widget> _recommendedTeam() {
    final t = _d.teacherGender;
    final q = _d.qcGender;
    final premium = _premium;
    return [
      _label('Teacher and QC'),
      const Text('For girls aged 10 and over and for women, we recommend a female Teacher and QC. Please choose.'),
      const SizedBox(height: 8),
      _option('Female team (recommended)${premium > 0 ? ' · +${_money(premium)} a month' : ''}', 'Female Teacher and female QC',
          !_separate && t == Gender.female && q == Gender.female, () {
        _separate = false;
        _pickTeam(Gender.female, Gender.female);
      }),
      _option('Male team', 'Male Teacher and male QC · no extra cost', !_separate && t == Gender.male && q == Gender.male, () {
        _separate = false;
        _pickTeam(Gender.male, Gender.male);
      }),
      _option('Choose the Teacher and QC separately', '', _separate, () {
        _separate = true;
        _pickTeam(null, null);
      }),
      if (_separate) ...[
        _label('Quran Teacher'),
        _genderPicker(t, (g) => _pickTeam(g, _d.qcGender), premium: premium),
        _label('QC (speaks English with you and your child)'),
        _genderPicker(q, (g) => _pickTeam(_d.teacherGender, g)),
      ],
      if (_triedSave && (t == null || q == null)) _missing('Choose a Teacher and QC'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final recordingPrice = widget.catalog.recordingPrices[widget.currency];
    return Scaffold(
      appBar: AppBar(title: Text(widget.initial == null ? 'Add a learner' : 'Edit learner')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            _label('Who is learning?'),
            SegmentedButton<LearnerCategory>(
              segments: const [
                ButtonSegment(value: LearnerCategory.child, label: Text('A child')),
                ButtonSegment(value: LearnerCategory.adult, label: Text('An adult (or me)')),
              ],
              selected: {_d.category},
              onSelectionChanged: (s) => _change(_d.copyWith(category: s.first)),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name'),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _age,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'Age'),
              onChanged: (_) => _change(_d),
              validator: (v) {
                final age = int.tryParse(v ?? '');
                if (age == null || age < 3 || age > 100) return 'Enter an age from 3 to 100';
                return null;
              },
            ),
            _label('Gender'),
            _genderPicker(_d.gender, (g) => _change(_d.copyWith(gender: g))),
            if (_triedSave && _d.gender == null) _missing("Choose the learner's gender"),
            const SizedBox(height: 20),
            DropdownButtonFormField<Course>(
              isExpanded: true,
              initialValue: _d.course,
              decoration: const InputDecoration(labelText: 'Course'),
              items: [for (final c in Course.values) DropdownMenuItem(value: c, child: Text(c.label))],
              onChanged: (c) => setState(() => _d = _d.copyWith(course: c)),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _d.level,
              decoration: const InputDecoration(labelText: 'Current level'),
              items: [for (final l in learnerLevels) DropdownMenuItem(value: l, child: Text(l))],
              onChanged: (l) => setState(() => _d = _d.copyWith(level: l)),
            ),
            _label('Class length (5 days a week)'),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 30, label: Text('30 minutes')),
                ButtonSegment(value: 45, label: Text('45 minutes')),
              ],
              selected: {_d.classMinutes},
              onSelectionChanged: (s) => setState(() => _d = _d.copyWith(classMinutes: s.first)),
            ),
            if (_recommended)
              ..._recommendedTeam()
            else ...[
              _label('Quran Teacher'),
              _genderPicker(_d.teacherGender, (g) => _pickTeam(g, _d.qcGender), premium: _premium),
              if (_d.teacherGender == Gender.female && _premium > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('A female teacher costs ${_money(_premium)} more each month.'),
                ),
              _label('QC (speaks English with you and your child)'),
              _genderPicker(_d.qcGender, (g) => _pickTeam(_d.teacherGender, g)),
            ],
            _label('Preferred class time (your local time)'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final slot in widget.catalog.slots.where((s) => s.suits(widget.country)))
                  ChoiceChip(
                    label: Text(slot.localLabel()),
                    selected: _d.preferredSlotId == slot.id,
                    onSelected: (_) => setState(() => _d = _d.copyWith(preferredSlotId: slot.id)),
                  ),
              ],
            ),
            if (_triedSave && _d.preferredSlotId == null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Pick a class time', style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            const SizedBox(height: 4),
            const Text('Classes run Monday to Friday at the same time. A coordinator confirms the time after you pay.'),
            const SizedBox(height: 12),
            // B-008: offered only while the Admin has Class recordings on.
            if (widget.catalog.recordingsEnabled)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Record classes'),
                subtitle: Text(
                  'Watch each class again for 1 month'
                  '${recordingPrice == null ? '' : ' · +${(recordingPrice / 100).toStringAsFixed(0)} ${widget.currency} a month'}',
                ),
                value: _d.recordingAddon,
                onChanged: (v) => setState(() => _d = _d.copyWith(recordingAddon: v)),
              ),
            const SizedBox(height: 20),
            FilledButton(onPressed: _save, child: const Text('Save learner')),
          ],
        ),
      ),
    );
  }
}
