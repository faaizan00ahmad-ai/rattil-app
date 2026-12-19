/// Matches the `app_role` enum in supabase/migrations.
enum AppRole {
  parent('Parent'),
  teacher('Quran Teacher'),
  qc('QC'),
  coordinator('Coordinator'),
  admin('Admin');

  const AppRole(this.label);
  final String label;

  static AppRole fromName(String name) =>
      AppRole.values.firstWhere((r) => r.name == name);

  /// The route each role lands on after login.
  String get homePath => '/$name';
}

/// The three doors on the login screen. Staff is one door; the role stored
/// on the account decides whether a staff member sees the Teacher, QC or
/// Coordinator app.
enum LoginEntry { parent, staff, admin }
