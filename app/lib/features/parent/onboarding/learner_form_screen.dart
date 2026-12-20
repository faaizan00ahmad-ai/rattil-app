import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain.dart';
import '../../../data/catalog.dart';
import 'learner_draft.dart';

/// Add or edit one learner. Returns the [LearnerDraft] with Navigator.pop.
class LearnerFormScreen extends StatefulWidget {
  const LearnerFormScreen({super.key, required this.catalog, required this.country, this.initial});
  final Catalog catalog;
  final Country country;
  String get currency => country.currency;
  final LearnerDraft? initial;

  @override
  State<LearnerFormScreen> createState() => _LearnerFormScreenState();
}

class _LearnerFormScreenState extends State<LearnerFormScreen> {
  final _form = GlobalKey<FormState>();
  late LearnerDraft _d = widget.initial ?? const LearnerDraft();
  late final _name = TextEditingController(text: _d.fullName);
  late final _age = TextEditingController(text: _d.age?.toString() ?? '');
  bool _triedSave = false;

  @override
  void dispose() {
    _name.dispose();
    _age.dispose();
    super.dispose();
  }

  void _save() {
    setState(() => _triedSave = true);
    if (!_form.currentState!.validate() || _d.preferredSlotId == null) return;
    Navigator.of(context).pop(_d.copyWith(fullName: _name.text.trim(), age: int.parse(_age.text)));
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      );

  Widget _genderPicker(Gender value, ValueChanged<Gender> onChanged) => SegmentedButton<Gender>(
        segments: [for (final g in Gender.values) ButtonSegment(value: g, label: Text(g.label))],
        selected: {value},
        onSelectionChanged: (s) => onChanged(s.first),
      );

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
              onSelectionChanged: (s) => setState(() => _d = _d.copyWith(category: s.first)),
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
              validator: (v) {
                final age = int.tryParse(v ?? '');
                if (age == null || age < 3 || age > 100) return 'Enter an age from 3 to 100';
                return null;
              },
            ),
            _label('Gender'),
            _genderPicker(_d.gender, (g) => setState(() => _d = _d.copyWith(gender: g))),
            const SizedBox(height: 20),
            DropdownButtonFormField<Course>(
              initialValue: _d.course,
              decoration: const InputDecoration(labelText: 'Course'),
              items: [for (final c in Course.values) DropdownMenuItem(value: c, child: Text(c.label))],
              onChanged: (c) => setState(() => _d = _d.copyWith(course: c)),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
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
            _label('Quran Teacher'),
            _genderPicker(_d.teacherGender, (g) => setState(() => _d = _d.copyWith(teacherGender: g))),
            if (_d.teacherGender == Gender.female)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('A female teacher costs a little more each month.'),
              ),
            _label('QC (speaks English with you and your child)'),
            _genderPicker(_d.qcGender, (g) => setState(() => _d = _d.copyWith(qcGender: g))),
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
