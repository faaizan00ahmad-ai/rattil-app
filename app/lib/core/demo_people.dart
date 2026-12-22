import 'roles.dart';

/// One sign-in of the demo academy. Staff and parents use an email and a
/// password; learners use a username and a 6-digit PIN, as in the real app.
class DemoPerson {
  const DemoPerson({
    required this.id,
    required this.name,
    required this.role,
    required this.login,
    required this.password,
    this.team,
    this.family,
    this.note = '',
  });
  final String id;
  final String name;
  final AppRole role;

  /// Email, or a learner's username.
  final String login;
  final String password;

  /// 'amina' or 'bilal': whose classes this person sees.
  final String? team;

  /// 'khan' or 'rahman'.
  final String? family;
  final String note;
}

const demoPassword = 'Rattil@123';
const demoPin = '123456';

/// Everyone in the demo academy. The first person of each role is who the
/// quick "Continue as" buttons sign in as.
const demoPeople = <DemoPerson>[
  DemoPerson(id: 'demo-parent', name: 'Ahmed Khan', role: AppRole.parent, login: 'ahmed@rattil.demo', password: demoPassword,
      team: 'amina', family: 'khan', note: 'Parent of Aisha, Yusuf and Maryam'),
  DemoPerson(id: 'demo-parent-rahman', name: 'Fatima Rahman', role: AppRole.parent, login: 'fatima@rattil.demo', password: demoPassword,
      team: 'bilal', family: 'rahman', note: 'Parent of Ibrahim and Zaid'),
  DemoPerson(id: 'demo-learner', name: 'Aisha', role: AppRole.learner, login: 'aisha', password: demoPin,
      team: 'amina', family: 'khan', note: 'Khan family · Noorani Qaida'),
  DemoPerson(id: 'demo-learner-yusuf', name: 'Yusuf', role: AppRole.learner, login: 'yusuf', password: demoPin,
      team: 'amina', family: 'khan', note: 'Khan family · Nazra'),
  DemoPerson(id: 'demo-learner-maryam', name: 'Maryam', role: AppRole.learner, login: 'maryam', password: demoPin,
      team: 'amina', family: 'khan', note: 'Khan family · Tajweed'),
  DemoPerson(id: 'demo-learner-ibrahim', name: 'Ibrahim', role: AppRole.learner, login: 'ibrahim', password: demoPin,
      team: 'bilal', family: 'rahman', note: 'Rahman family · Nazra'),
  DemoPerson(id: 'demo-learner-zaid', name: 'Zaid', role: AppRole.learner, login: 'zaid', password: demoPin,
      team: 'bilal', family: 'rahman', note: 'Rahman family · waiting for a team'),
  DemoPerson(id: 'demo-teacher', name: 'Ustadha Amina', role: AppRole.teacher, login: 'amina@rattil.demo', password: demoPassword,
      team: 'amina', note: 'Quran Teacher, Team Amina'),
  DemoPerson(id: 'demo-teacher-bilal', name: 'Ustadh Bilal', role: AppRole.teacher, login: 'bilal@rattil.demo', password: demoPassword,
      team: 'bilal', note: 'Quran Teacher, Team Bilal'),
  DemoPerson(id: 'demo-qc', name: 'Sana', role: AppRole.qc, login: 'sana@rattil.demo', password: demoPassword,
      team: 'amina', note: 'QC, Team Amina'),
  DemoPerson(id: 'demo-qc-usman', name: 'Usman', role: AppRole.qc, login: 'usman@rattil.demo', password: demoPassword,
      team: 'bilal', note: 'QC, Team Bilal'),
  DemoPerson(id: 'demo-coordinator', name: 'Nadia', role: AppRole.coordinator, login: 'nadia@rattil.demo', password: demoPassword,
      note: 'Coordinator'),
  DemoPerson(id: 'demo-admin', name: 'Admin', role: AppRole.admin, login: 'admin@rattil.demo', password: demoPassword,
      note: 'Admin'),
  DemoPerson(id: 'demo-reader', name: 'Hamza', role: AppRole.reader, login: 'reader@rattil.demo', password: demoPassword,
      note: 'Free reading account: Quran and Adhkar'),
  DemoPerson(id: 'demo-scholar', name: 'Shaykh Hamza', role: AppRole.scholar, login: 'scholar@rattil.demo', password: demoPassword,
      note: 'Scholar: answers questions and takes calls'),
];

/// The demo person with this id, or null.
DemoPerson? demoPersonById(String id) {
  for (final p in demoPeople) {
    if (p.id == id) return p;
  }
  return null;
}

/// The first demo person of a role.
DemoPerson demoPersonFor(AppRole role) => demoPeople.firstWhere((p) => p.role == role);

/// The demo person these details sign in, or null. Emails and usernames
/// ignore case and spaces.
DemoPerson? findDemoLogin(String login, String password) {
  final key = login.trim().toLowerCase();
  for (final p in demoPeople) {
    if (p.login == key && p.password == password) return p;
  }
  return null;
}

/// A parent who signs up in the demo (B-241): a new family with no team and
/// no classes yet, not the Khan family.
const demoNewParentId = 'demo-parent-new';

/// Which part of the demo academy the signed-in person sees. The office
/// (Coordinator, Admin) sees Team Amina in full and Team Bilal through the
/// class monitor and scorecards.
class DemoWorld {
  static String team = 'amina';
  static String family = 'khan';

  /// The signed-in demo person (for the Admin's module switches, B-068).
  static String? userId;

  static bool get isBilal => team == 'bilal';

  /// A family that signed up in this demo run: no team, classes or bills yet.
  static bool get isNewFamily => family == 'new';

  /// Team Bilal is Ustadh Bilal and QC Usman; Team Amina is Ustadha Amina and QC Sana.
  static String get teamName => isBilal ? 'Team Bilal' : 'Team Amina';
  static String get teacherName => isBilal ? 'Ustadh Bilal' : 'Ustadha Amina';
  static String get qcName => isBilal ? 'Usman' : 'Sana';

  /// [role] is the signed-in role, when known: a demo reader who enrolled
  /// (B-118) is a parent of a new family, not of the Khan family.
  static void useId(String? userId, {AppRole? role}) {
    final enrolledReader = role == AppRole.parent && userId != null && demoPersonById(userId)?.role == AppRole.reader;
    if (userId == demoNewParentId || enrolledReader) {
      DemoWorld.userId = userId;
      team = 'none';
      family = 'new';
      return;
    }
    final p = userId == null ? null : demoPersonById(userId);
    DemoWorld.userId = p?.id;
    team = p?.team ?? 'amina';
    family = p?.family ?? (team == 'bilal' ? 'rahman' : 'khan');
  }
}
