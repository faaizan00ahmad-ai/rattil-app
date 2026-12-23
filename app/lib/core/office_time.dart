import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// B-125: "Show office times in": which time comes first on office screens
/// (both are always shown). 'device' (the default until the owner decides,
/// Q-15) puts the phone's own time first; 'pk' Pakistan; 'family' the
/// family's (UK) time.
const officeTimeChoices = {'device': 'This device', 'pk': 'Pakistan', 'family': 'UK (family)'};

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
