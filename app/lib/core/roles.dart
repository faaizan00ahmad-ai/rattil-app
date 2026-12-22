/// Matches the `app_role` enum in supabase/migrations.
enum AppRole {
  parent('Parent'),
  learner('Learner'),
  teacher('Quran Teacher'),
  qc('QC'),
  coordinator('Coordinator'),
  admin('Admin'),

  /// A free reading account: Quran and Adhkar only, no family or classes.
  reader('Reader'),

  /// Answers questions and takes calls (B-071). Signs in through Staff.
  scholar('Scholar');

  const AppRole(this.label);
  final String label;

  static AppRole fromName(String name) =>
      AppRole.values.firstWhere((r) => r.name == name);

  /// The route each role lands on after login.
  String get homePath => '/$name';
}

/// The doors on the start screen. Staff is one door; the role stored on the
/// account decides whether a staff member sees the Teacher, QC, Coordinator
/// or Scholar app. Learners sign in with the username and PIN their parent
/// set up. Readers have a free account for the Quran and Adhkar.
enum LoginEntry { parent, learner, staff, admin, reader }
