import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/demo_people.dart';
import '../core/roles.dart';
import '../core/session.dart';
import 'catalog.dart';
import 'companion/companion_repository.dart';
import 'donations_repository.dart';
import 'reader_repository.dart';
import 'scholars_repository.dart';
import 'video_repository.dart';

/// B-068: one switchable part of the app. [roles] are role names as text, so
/// roles the app does not know yet (e.g. `scholar`) still work.
class AppModule {
  const AppModule(
    this.key,
    this.area,
    this.name,
    this.description,
    this.roles, {
    this.defaultOn = true,
    this.locked = false,
    this.gate,
  });

  final String key;
  final String area;
  final String name;
  final String description;
  final List<String> roles;
  final bool defaultOn;

  /// Always on (safety, legal, money records): no switch.
  final bool locked;

  /// The older Admin switch (app_settings key) that is this module's switch
  /// for everyone: the Read side, donations and video.
  final String? gate;

  bool appliesTo(String role) => roles.contains(role);

  factory AppModule.fromJson(Map<String, dynamic> j) => AppModule(
        j['key'] as String,
        j['area'] as String? ?? '',
        j['name'] as String? ?? j['key'] as String,
        j['description'] as String? ?? '',
        [for (final r in (j['roles'] as List? ?? const [])) '$r'],
        defaultOn: j['default_on'] != false,
        locked: j['locked'] == true,
        gate: j['gate'] as String?,
      );
}

const _everyone = ['parent', 'learner', 'teacher', 'qc', 'coordinator', 'admin', 'reader', 'scholar'];
const _readers = ['reader', 'parent', 'learner', 'teacher', 'qc', 'coordinator', 'admin', 'scholar'];
const _askers = ['reader', 'parent', 'learner', 'scholar'];
const _video = ['parent', 'learner', 'teacher', 'qc', 'reader', 'scholar'];

/// The catalogue, the same as supabase/migrations/20261241000100_modules.sql
/// and 20261251000200_modules_everywhere.sql (a test checks the keys match). Demo mode uses it; a live app reads the
/// `modules` table.
const moduleCatalog = <AppModule>[
  AppModule('sign_in', 'Account', 'Sign in', 'Signing in to Rattil.', _everyone, locked: true),
  AppModule('account_privacy', 'Account', 'Delete account and copy my data', 'Required by data protection law.', _everyone,
      locked: true),
  AppModule('safeguarding', 'Account', 'Safeguarding and consent', 'Consent records and reporting a safeguarding concern.',
      _everyone, locked: true),
  AppModule('billing_records', 'Account', 'Billing and payment records', "The parent's bill, payments and receipts.", ['parent'],
      locked: true),
  AppModule('parent_today', 'Parent', 'Today', "Today's classes and Join class.", ['parent']),
  AppModule('parent_timetable', 'Parent', 'Timetable', 'Every class by day.', ['parent']),
  AppModule('parent_reports', 'Parent', 'Reports', 'Daily, weekly and assessment reports.', ['parent']),
  AppModule('parent_messages', 'Parent', 'Messages', 'Chat with the Teacher and QC.', ['parent']),
  AppModule('parent_change_time', 'Parent', 'Change class time', 'Move a learner to another time (twice a month).', ['parent']),
  AppModule('parent_cancel_class', 'Parent', 'Cancel a class', 'Cancel one class (make-up credit if early enough).', ['parent']),
  AppModule('parent_complaints', 'Parent', 'Complaints', 'Raise and follow complaints.', ['parent']),
  AppModule('parent_add_learner', 'Parent', 'Add a learner', 'Enrol another child or adult.', ['parent']),
  AppModule('parent_learner_logins', 'Parent', 'Learner app logins', 'Set up a username and PIN for a learner.', ['parent']),
  AppModule('parent_learner_view', 'Parent', 'Learner view', "Open one child's own app on the parent's phone.", ['parent']),
  AppModule('learner_home', 'Learner', 'Home', 'Next class, homework and the last remarks.', ['learner']),
  AppModule('learner_homework', 'Learner', 'Homework', 'Homework list and "I\'ve done it".', ['learner']),
  AppModule('learner_progress', 'Learner', 'Progress', 'Quran journey, stars and reports.', ['learner']),
  AppModule('learner_timetable', 'Learner', 'Timetable', 'Every class by day.', ['learner']),
  AppModule('learner_messages', 'Learner', 'Messages', 'Chat with the Teacher and QC.', ['learner']),
  AppModule('teacher_today', 'Teacher', 'Today', "Today's classes.", ['teacher']),
  AppModule('teacher_accept', 'Teacher', 'Accept classes', 'Accept each class before it starts.', ['teacher']),
  AppModule('teacher_remarks', 'Teacher', 'Remarks', 'Write the lesson remarks after class.', ['teacher']),
  AppModule('teacher_timetable', 'Teacher', 'Timetable', 'Every class by day.', ['teacher']),
  AppModule('teacher_students', 'Teacher', 'Students', "The Teacher's learners.", ['teacher']),
  AppModule('teacher_pay', 'Teacher', 'Pay', 'Own pay from the payroll.', ['teacher']),
  AppModule('teacher_messages', 'Teacher', 'Messages', 'Chat with families and learners.', ['teacher']),
  AppModule('qc_today', 'QC', 'Today', "Today's classes and starting them.", ['qc']),
  AppModule('qc_timetable', 'QC', 'Timetable', 'Every class by day.', ['qc']),
  AppModule('qc_meet_links', 'QC', 'Meet links', 'Prepare Google Meet rooms ahead.', ['qc']),
  AppModule('qc_assessments', 'QC', 'Assessments', 'Placement assessments.', ['qc']),
  AppModule('qc_daily_reports', 'QC', 'Daily reports', "Send each class's daily report.", ['qc']),
  AppModule('qc_weekly_reports', 'QC', 'Weekly reports', 'Send the weekly reports.', ['qc']),
  AppModule('qc_complaints', 'QC', 'Complaints', 'Handle complaints first.', ['qc']),
  AppModule('qc_team', 'QC', 'Team attendance', "The team's attendance sheet.", ['qc']),
  AppModule('qc_messages', 'QC', 'Messages', 'Chat with families and learners.', ['qc']),
  AppModule('coord_classes', 'Coordinator', 'Classes monitor', 'Watch every class.', ['coordinator']),
  AppModule('coord_qcs', 'Coordinator', 'QC scorecards', 'How each QC is doing.', ['coordinator']),
  AppModule('coord_allotment', 'Coordinator', 'Allotment', 'Place new learners in a team.', ['coordinator']),
  AppModule('coord_requests', 'Coordinator', 'Requests', 'Time changes and other requests.', ['coordinator']),
  AppModule('coord_complaints', 'Coordinator', 'Complaints', 'Complaints the QC could not settle.', ['coordinator']),
  AppModule('read_quran', 'Quran and Adhkar', 'Read Quran', 'The Quran reader, bookmarks and place.', _readers,
      gate: 'read_quran_enabled'),
  AppModule('quran_audio', 'Quran and Adhkar', 'Listen to the Quran', 'Recitation per ayah.', _readers,
      gate: 'quran_audio_enabled'),
  AppModule('read_adhkar', 'Quran and Adhkar', 'Adhkar', 'Morning and evening adhkar with a counter.', _readers,
      gate: 'read_adhkar_enabled'),
  AppModule('tasbeeh', 'Quran and Adhkar', 'Tasbeeh counter', 'A tap counter for dhikr.', _readers, gate: 'tasbeeh_enabled'),
  AppModule('reader_enroll', 'Quran and Adhkar', 'Learn with a teacher', 'Enrol from a free reading account.', ['reader']),
  // B-078 sections (20261251000200_modules_everywhere.sql); their switch for
  // everyone is the Islamic companion setting.
  AppModule('companion_guest', 'Islamic companion', 'Explore without an account', '"Explore Islam free" on the start screen.', [],
      gate: 'companion_guest_enabled'),
  AppModule('companion_prayer', 'Islamic companion', 'Prayer times', "Prayer times for a city or the phone's place.", _readers,
      gate: 'companion_prayer_enabled'),
  AppModule('companion_qibla', 'Islamic companion', 'Qibla', 'The direction of the Kaaba.', _readers, gate: 'companion_qibla_enabled'),
  AppModule('companion_hijri', 'Islamic companion', 'Hijri calendar', "Today's Hijri date and the month.", _readers,
      gate: 'companion_hijri_enabled'),
  AppModule('companion_zakat', 'Islamic companion', 'Zakat calculator', 'Work out Zakat on savings, gold and silver.', _readers,
      gate: 'companion_zakat_enabled'),
  AppModule('companion_names', 'Islamic companion', '99 Names', 'The names of Allah.', _readers, gate: 'companion_names_enabled'),
  AppModule('companion_hadith', 'Islamic companion', 'Hadith', 'Hadith collections.', _readers, gate: 'companion_hadith_enabled'),
  AppModule('donations', 'Donations', 'Donate', "Give to the academy's causes.",
      ['reader', 'parent', 'teacher', 'qc', 'coordinator', 'admin', 'scholar'], gate: 'donations_enabled'),
  AppModule('video_meet', 'Video', 'Google Meet', 'Classes and scholar calls on Google Meet.', _video, gate: 'video_meet_enabled'),
  AppModule('video_livekit', 'Video', 'In-app video', 'Classes and scholar calls in the Rattil room.', _video,
      gate: 'video_livekit_enabled'),
  // B-008 (20261252000100_recordings_off.sql): off until recordings exist.
  AppModule('class_recordings', 'Video', 'Class recordings',
      'The "Record classes" add-on (coming soon). Off: not offered and not charged. The switch for everyone is in Settings.',
      ['parent'], gate: 'recordings_enabled'),
  AppModule('notifications_push', 'Notifications', 'Push notifications', "Notices on the phone's lock screen.",
      ['parent', 'learner', 'teacher', 'qc', 'coordinator', 'admin', 'scholar']),
  AppModule('class_reminders', 'Notifications', 'Class reminders', 'A reminder before each class.', ['parent', 'learner', 'teacher', 'qc']),
  AppModule('ask_scholar', 'Scholars', 'Ask a scholar', 'Send a question to a scholar.', _askers, gate: 'ask_scholar_enabled'),
  AppModule('book_scholar', 'Scholars', 'Book a call with a scholar', "Book a video call in a scholar's free time.", _askers,
      gate: 'book_scholar_enabled'),
  AppModule('qa_library', 'Scholars', 'Q&A library', 'Answered questions, published without names.', _readers,
      gate: 'qa_library_enabled'),
  AppModule('scholar_questions', 'Scholars', 'Answer questions', "The scholar's question queue.", ['scholar']),
  AppModule('scholar_calls', 'Scholars', 'Calls and availability', "The scholar's free times and booked calls.", ['scholar']),
];

/// How each role is named in the Admin's lists (also roles the app does not
/// know yet).
String roleTitle(String role) => switch (role) {
      'parent' => 'Parents',
      'learner' => 'Learners',
      'teacher' => 'Teachers',
      'qc' => 'QCs',
      'coordinator' => 'Coordinators',
      'admin' => 'Admins',
      'reader' => 'Readers',
      'scholar' => 'Scholars',
      _ => role.isEmpty ? role : '${role[0].toUpperCase()}${role.substring(1)}s',
    };

/// The roles in the order the Admin sees them.
const roleOrder = ['parent', 'learner', 'teacher', 'qc', 'coordinator', 'admin', 'reader', 'scholar'];

/// One choice of the Admin: for everyone, for a role, or for one person.
class ModuleSetting {
  const ModuleSetting({required this.key, required this.scope, this.role, this.personId, required this.enabled});
  final String key;
  final String scope; // global | role | person
  final String? role;
  final String? personId;
  final bool enabled;

  factory ModuleSetting.fromJson(Map<String, dynamic> j) => ModuleSetting(
        key: j['module_key'] as String,
        scope: j['scope'] as String,
        role: j['role'] as String?,
        personId: j['person_id'] as String?,
        enabled: j['enabled'] == true,
      );
}

/// Where a person's value comes from.
enum ModuleSource {
  locked('Always on'),
  person('Set for this person'),
  role('From role'),
  everyone('From everyone'),
  defaultValue('Default');

  const ModuleSource(this.label);
  final String label;
}

class ModuleState {
  const ModuleState(this.enabled, this.source, this.personSetting);
  final bool enabled;
  final ModuleSource source;

  /// The person's own setting (null: inherit).
  final bool? personSetting;
}

/// The catalogue and every setting, resolved the same way as the server
/// (private.module_on): person, then role, then everyone, then the default;
/// locked modules are on; a gated module also needs its gate.
class ModuleBook {
  ModuleBook(this.catalogue, this.settings, {this.gates = const {}});
  final List<AppModule> catalogue;
  final List<ModuleSetting> settings;

  /// Gate key (app_settings) -> on. A gate not listed counts as on.
  final Map<String, bool> gates;

  AppModule? module(String key) {
    for (final m in catalogue) {
      if (m.key == key) return m;
    }
    return null;
  }

  bool? _find(String key, String scope, {String? role, String? personId}) {
    for (final s in settings) {
      if (s.key == key && s.scope == scope && (scope != 'role' || s.role == role) && (scope != 'person' || s.personId == personId)) {
        return s.enabled;
      }
    }
    return null;
  }

  bool? everyoneSetting(String key) => _find(key, 'global');
  bool? roleSetting(String key, String role) => _find(key, 'role', role: role);
  bool? personSetting(String key, String personId) => _find(key, 'person', personId: personId);

  bool gateOn(AppModule m) => m.locked || m.gate == null || (gates[m.gate] ?? true);

  /// The switch for everyone: the gate for a gated module, else the
  /// everyone setting or the default.
  bool everyoneOn(AppModule m) => m.locked || (m.gate != null ? gateOn(m) : (everyoneSetting(m.key) ?? m.defaultOn));

  /// For a role, without person settings.
  bool roleOn(AppModule m, String role) =>
      m.locked || ((roleSetting(m.key, role) ?? everyoneSetting(m.key) ?? m.defaultOn) && gateOn(m));

  ModuleState state(String key, {required String personId, required String role}) {
    final m = module(key);
    if (m == null) return const ModuleState(true, ModuleSource.defaultValue, null);
    if (m.locked) return const ModuleState(true, ModuleSource.locked, null);
    final p = personSetting(key, personId);
    final r = roleSetting(key, role);
    final g = everyoneSetting(key);
    final choice = p ?? r ?? g ?? m.defaultOn;
    final source = p != null
        ? ModuleSource.person
        : r != null
            ? ModuleSource.role
            : (g != null || m.gate != null)
                ? ModuleSource.everyone
                : ModuleSource.defaultValue;
    return ModuleState(choice && gateOn(m), source, p);
  }

  bool on(String key, {required String personId, required String role}) => state(key, personId: personId, role: role).enabled;

  /// Every module's value for one person (what `my_modules()` returns).
  Map<String, bool> forPerson(String personId, String role) =>
      {for (final m in catalogue) m.key: on(m.key, personId: personId, role: role)};
}

/// What the signed-in person may use. Unknown keys count as on, so a module
/// added on the server later never hides something by accident.
class ModuleAccess {
  const ModuleAccess(this.values);
  final Map<String, bool> values;

  static const all = ModuleAccess({});

  bool on(String key) => values[key] ?? true;
  bool any(Iterable<String> keys) => keys.any(on);
}

/// Someone the Admin can set modules for.
class ModulePerson {
  const ModulePerson({required this.id, required this.name, required this.role});
  final String id;
  final String name;
  final String role;
}

/// The message a refused action shows (same words as the server).
const moduleOffMessage = 'This feature is turned off for your account';

/// A StateError, so every screen's error text shows its message.
class ModuleOff extends StateError {
  ModuleOff() : super(moduleOffMessage);
  @override
  String toString() => moduleOffMessage;
}

abstract class ModulesRepository {
  Future<List<AppModule>> catalogue();

  /// The office: every setting. Others: everyone/role settings and their own.
  Future<List<ModuleSetting>> settings();

  /// The signed-in person's modules (gates included on the server).
  Future<Map<String, bool>> myModules();

  /// Everyone the Admin can set modules for.
  Future<List<ModulePerson>> people();

  /// Admin only. [scope] global (for a gated module: its old switch), role or person.
  Future<void> set(String key, String scope, {String? role, String? personId, required bool enabled});

  /// Admin only: back to inherit.
  Future<void> clear(String key, String scope, {String? role, String? personId});
}

class SupabaseModulesRepository implements ModulesRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<List<AppModule>> catalogue() async => [
        for (final r in await _db.from('modules').select().order('sort')) AppModule.fromJson(r),
      ];

  @override
  Future<List<ModuleSetting>> settings() async => [
        for (final r in await _db.from('module_settings').select('module_key, scope, role, person_id, enabled')) ModuleSetting.fromJson(r),
      ];

  @override
  Future<Map<String, bool>> myModules() async =>
      {for (final e in Map<String, dynamic>.from(await _db.rpc('my_modules') as Map).entries) e.key: e.value == true};

  @override
  Future<List<ModulePerson>> people() async => [
        for (final r in await _db.rpc('module_people') as List)
          ModulePerson(id: r['id'] as String, name: r['full_name'] as String? ?? '', role: r['role'] as String),
      ];

  @override
  Future<void> set(String key, String scope, {String? role, String? personId, required bool enabled}) => _db.rpc('admin_set_module',
      params: {'p_key': key, 'p_scope': scope, 'p_role': role, 'p_person_id': personId, 'p_enabled': enabled});

  @override
  Future<void> clear(String key, String scope, {String? role, String? personId}) => _db.rpc('admin_clear_module_override',
      params: {'p_key': key, 'p_scope': scope, 'p_role': role, 'p_person_id': personId});
}

/// Demo mode: the Admin's choices, kept for the whole app run so every demo
/// person sees them.
class DemoModuleStore {
  static final settings = <ModuleSetting>[];

  static void resetForTests() => settings.clear();

  static ModuleBook get book => ModuleBook(moduleCatalog, List.of(settings));

  /// Is the module on for this demo person (the Admin's choices only; the
  /// gates are applied by the providers)? On for people it does not apply to.
  static bool isOn(String userId, String key) {
    final p = demoPersonById(userId);
    if (p == null) return true;
    final m = book.module(key);
    if (m == null || !m.appliesTo(p.role.name)) return true;
    return book.on(key, personId: userId, role: p.role.name);
  }

  /// Throws [ModuleOff] when this demo person has the module off (only for
  /// people the module applies to, as on the server).
  static void require(String userId, String key) {
    if (!isOn(userId, key)) throw ModuleOff();
  }

  /// [require] for the signed-in demo person. The demo repositories call it
  /// where the server's triggers refuse (B-068).
  static void requireCurrent(String key) {
    final id = DemoWorld.userId;
    if (id != null) require(id, key);
  }
}

class DemoModulesRepository implements ModulesRepository {
  DemoModulesRepository(this.userId, this.role);
  final String userId;
  final AppRole role;

  void _adminOnly() {
    if (role != AppRole.admin) throw StateError('Only the Admin changes modules');
  }

  @override
  Future<List<AppModule>> catalogue() async => moduleCatalog;

  @override
  Future<List<ModuleSetting>> settings() async => [
        for (final s in DemoModuleStore.settings)
          if (role == AppRole.admin || role == AppRole.coordinator || s.scope != 'person' || s.personId == userId) s,
      ];

  /// The gates are applied by the Read side, donations and video providers
  /// themselves, so here only the Admin's choices.
  @override
  Future<Map<String, bool>> myModules() async => DemoModuleStore.book.forPerson(userId, role.name);

  @override
  Future<List<ModulePerson>> people() async => [
        for (final p in demoPeople) ModulePerson(id: p.id, name: p.name, role: p.role.name),
      ];

  AppModule _check(String key, String scope, String? role, String? personId) {
    _adminOnly();
    final m = DemoModuleStore.book.module(key);
    if (m == null) throw StateError('No such module');
    if (m.locked) throw StateError('${m.name} is always on and can\'t be changed');
    if (scope == 'role' && (role == null || !m.appliesTo(role))) throw StateError('${m.name} does not apply to ${role ?? 'no role'}');
    if (scope == 'person') {
      final p = personId == null ? null : demoPersonById(personId);
      if (p == null || !m.appliesTo(p.role.name)) throw StateError('${m.name} does not apply to this person');
    }
    return m;
  }

  void _remove(String key, String scope, String? role, String? personId) => DemoModuleStore.settings.removeWhere((s) =>
      s.key == key && s.scope == scope && (scope != 'role' || s.role == role) && (scope != 'person' || s.personId == personId));

  @override
  Future<void> set(String key, String scope, {String? role, String? personId, required bool enabled}) async {
    final m = _check(key, scope, role, personId);
    if (scope == 'global' && m.gate != null) {
      await _setGate(m.gate!, enabled);
      return;
    }
    _remove(key, scope, role, personId);
    DemoModuleStore.settings.add(ModuleSetting(key: key, scope: scope, role: role, personId: personId, enabled: enabled));
  }

  @override
  Future<void> clear(String key, String scope, {String? role, String? personId}) async {
    final m = _check(key, scope, role, personId);
    if (scope == 'global' && m.gate != null) throw StateError('Switch ${m.name} on or off instead');
    _remove(key, scope, role, personId);
  }

  /// A gated module's switch for everyone is its old switch, with its rules.
  Future<void> _setGate(String gate, bool on) async {
    switch (gate) {
      case 'video_meet_enabled' || 'video_livekit_enabled':
        final o = DemoVideoStore.options;
        final meet = gate == 'video_meet_enabled' ? on : o.meetEnabled;
        final inApp = gate == 'video_livekit_enabled' ? on : o.inAppEnabled;
        final def = (o.defaultProvider == inAppVideo ? inApp : meet) ? o.defaultProvider : (meet ? googleMeet : inAppVideo);
        await DemoVideoRepository().saveOptions(meet: meet, inApp: inApp, defaultProvider: def);
      case 'ask_scholar_enabled' || 'book_scholar_enabled' || 'qa_library_enabled':
        final s = DemoScholarStore.settings;
        await DemoScholarsRepository(userId, '', AppRole.admin).saveSettings(s.copyWith(
          ask: gate == 'ask_scholar_enabled' ? on : null,
          book: gate == 'book_scholar_enabled' ? on : null,
          library: gate == 'qa_library_enabled' ? on : null,
        ));
      case final g when g.startsWith('companion_'):
        await DemoCompanionRepository().setSwitch(g, on);
      case 'recordings_enabled':
        DemoRecordingStore.enabled = on;
      case 'donations_enabled':
        final repo = DemoDonationsRepository(userId, '', AppRole.admin);
        final s = await repo.settings();
        await repo.saveSettings(DonationSettings(
            enabled: on, zakatSwitch: s.zakatSwitch, zakatPolicy: s.zakatPolicy, charityNumber: s.charityNumber));
      default:
        await DemoReaderRepository(userId).setSwitch(gate, on);
    }
  }
}

final modulesRepositoryProvider = Provider<ModulesRepository>((ref) {
  final user = ref.watch(sessionProvider);
  if (user?.demo ?? true) return DemoModulesRepository(user?.id ?? 'nobody', user?.role ?? AppRole.parent);
  return SupabaseModulesRepository();
});

/// The signed-in person's modules. Role shells build their tabs from it;
/// the Read side, donations and video gates read it too.
final myModulesProvider = FutureProvider<ModuleAccess>((ref) async {
  final user = ref.watch(sessionProvider);
  if (user == null) return ModuleAccess.all;
  return ModuleAccess(await ref.watch(modulesRepositoryProvider).myModules());
});

/// Synchronous view for widgets: everything on until loaded.
final moduleAccessProvider = Provider<ModuleAccess>((ref) => ref.watch(myModulesProvider).value ?? ModuleAccess.all);

final moduleCatalogProvider = FutureProvider<List<AppModule>>((ref) => ref.watch(modulesRepositoryProvider).catalogue());
final moduleSettingsProvider = FutureProvider<List<ModuleSetting>>((ref) => ref.watch(modulesRepositoryProvider).settings());
final modulePeopleProvider = FutureProvider<List<ModulePerson>>((ref) => ref.watch(modulesRepositoryProvider).people());

/// The older global switches, for the Admin's Modules screen.
final moduleGatesProvider = FutureProvider<Map<String, bool>>((ref) async {
  final side = await ref.watch(readSideSettingsProvider.future);
  final donations = await ref.watch(donationSettingsProvider.future);
  final video = await ref.watch(videoSettingsProvider.future);
  final scholars = await ref.watch(scholarSettingsProvider.future);
  final companion = await ref.watch(companionProvider.future);
  final recordings = await ref.watch(recordingsSwitchProvider.future);
  return {
    recordingsSetting: recordings,
    'ask_scholar_enabled': scholars.askEnabled,
    'book_scholar_enabled': scholars.bookEnabled,
    'qa_library_enabled': scholars.libraryEnabled,
    guestKey: companion.guest,
    for (final c in CompanionSection.values) c.key: companion.on(c),
    'read_quran_enabled': side.quran,
    'quran_audio_enabled': side.audioSwitch && side.reviewed,
    'read_adhkar_enabled': side.adhkar,
    'tasbeeh_enabled': side.tasbeeh,
    'donations_enabled': donations.enabled,
    'video_meet_enabled': video.meetEnabled,
    'video_livekit_enabled': video.inAppEnabled,
  };
});

/// Everything the Admin's screens need, resolved.
final moduleBookProvider = FutureProvider<ModuleBook>((ref) async => ModuleBook(
      await ref.watch(moduleCatalogProvider.future),
      await ref.watch(moduleSettingsProvider.future),
      gates: await ref.watch(moduleGatesProvider.future),
    ));

/// After the Admin changes something: everyone's view reloads.
void refreshModules(WidgetRef ref) {
  ref.invalidate(moduleSettingsProvider);
  ref.invalidate(myModulesProvider);
  ref.invalidate(readSideSettingsProvider);
  ref.invalidate(donationSettingsProvider);
  ref.invalidate(videoSettingsProvider);
  ref.invalidate(scholarSettingsProvider);
  ref.invalidate(companionProvider);
  ref.invalidate(recordingsSwitchProvider);
  ref.invalidate(catalogProvider);
}

/// The people in a demo class (parent, learner, QC, Teacher), from the
/// class id (`today-Aisha` or `Aisha-<start>`).
List<DemoPerson> demoClassPeople(String sessionId) {
  final rest = sessionId.startsWith('today-') ? sessionId.substring(6) : sessionId;
  final dash = rest.indexOf('-');
  final name = dash < 0 ? rest : rest.substring(0, dash);
  DemoPerson? learner;
  for (final p in demoPeople) {
    if (p.role == AppRole.learner && p.name == name) learner = p;
  }
  final team = learner?.team ?? DemoWorld.team;
  final family = learner?.family ?? DemoWorld.family;
  DemoPerson? first(bool Function(DemoPerson) test) {
    for (final p in demoPeople) {
      if (test(p)) return p;
    }
    return null;
  }

  return [
    ?first((p) => p.role == AppRole.parent && p.family == family),
    ?learner,
    ?first((p) => p.role == AppRole.qc && p.team == team),
    ?first((p) => p.role == AppRole.teacher && p.team == team),
  ];
}

/// How a class can run for its family and team (same as the server's
/// private.class_video_on): the global switches, then the first person
/// setting among the parent, learner, QC and Teacher; without one, every
/// participant's role choice must allow it. If that leaves no way, the
/// global switches decide.
VideoOptions classVideoOptions(VideoOptions global, ModuleBook book, List<(String id, String role)> people) {
  bool allowed(String key) {
    for (final p in people) {
      final s = book.personSetting(key, p.$1);
      if (s != null) return s;
    }
    final m = book.module(key);
    if (m == null) return true;
    return people.every((p) => !m.appliesTo(p.$2) || (book.roleSetting(key, p.$2) ?? book.everyoneSetting(key) ?? m.defaultOn));
  }

  return global.narrow(meet: allowed('video_meet'), inApp: allowed('video_livekit'));
}
