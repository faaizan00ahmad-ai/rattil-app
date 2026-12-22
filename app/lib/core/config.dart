/// Build-time configuration, passed with --dart-define. Example:
///
///   flutter run --dart-define=SUPABASE_URL=https://xyz.supabase.co \
///               --dart-define=SUPABASE_ANON_KEY=your-publishable-key
///
/// The anon/publishable key is safe to ship in the app: row level security
/// in the database decides what each user can read and write.
class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  static bool get hasBackend =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  // Push notifications (Firebase Cloud Messaging). From Firebase console →
  // Project settings → Your apps → the Android app. These identify the app;
  // they are not secrets. Leave them out and the app runs without push.
  static const firebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const firebaseAppId = String.fromEnvironment('FIREBASE_APP_ID');
  static const firebaseSenderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  static const firebaseProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID');

  /// Learner logins use `username@<this>` internally (no email is sent).
  /// Must match LEARNER_EMAIL_DOMAIN on the learner-login Edge Function.
  static const learnerEmailDomain =
      String.fromEnvironment('LEARNER_EMAIL_DOMAIN', defaultValue: 'learners.rattil.app');

  /// Stored with each consent (B-010). Keep in step with pubspec.yaml's
  /// version, or pass --dart-define=RATTIL_APP_VERSION=... when building.
  static const appVersion = String.fromEnvironment('RATTIL_APP_VERSION', defaultValue: '1.0.0+1');

  /// The full terms and privacy policy on the academy's website, shown from
  /// sign-up. Left out, the app shows the key points only.
  static const termsUrl = String.fromEnvironment('RATTIL_TERMS_URL');
  static const privacyUrl = String.fromEnvironment('RATTIL_PRIVACY_URL');

  static bool get hasPush =>
      hasBackend && firebaseApiKey.isNotEmpty && firebaseAppId.isNotEmpty &&
      firebaseSenderId.isNotEmpty && firebaseProjectId.isNotEmpty;
}
