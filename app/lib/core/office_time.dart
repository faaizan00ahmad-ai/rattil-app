import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// B-125: "Show first": which time comes first on office screens (both are
/// always shown, each naming its place: "8:05 PM UK · 1:05 AM PKT").
/// 'device' (the default until the owner decides, Q-15) puts the phone's own
/// time first; 'pk' Pakistan; 'family' the family's time. R5-2: the labels
/// say what the cards show; the stored keys stay, so saved choices still work.
const officeTimeChoices = {'device': 'Automatic', 'pk': 'Pakistan time first', 'family': "Family's time first"};

/// The time menu's heading and tooltip (R5-2).
const officeTimeMenuHeading = 'Show first';
const officeTimeMenuTooltip = 'Which time shows first';

class OfficeTimeFirst extends Notifier<String> {
  static const _key = 'office_time_first';

  @override
  String build() {
    _load();
    return 'device';
  }

  Future<void> _load() async {
    final saved = (await SharedPreferences.getInstance()).getString(_key);
    if (saved != null && officeTimeChoices.containsKey(saved) && saved != state) state = saved;
  }

  Future<void> set(String value) async {
    state = value;
    await (await SharedPreferences.getInstance()).setString(_key, value);
  }
}

final officeTimeFirstProvider = NotifierProvider<OfficeTimeFirst, String>(OfficeTimeFirst.new);
