# Rattil mobile app

Flutter app for every role. One codebase builds the Android APK and the iOS app.

## Layout

```
lib/
  main.dart                 starts Supabase (if configured) and the app
  app.dart                  theme and router
  core/                     config, roles, sign-in session, routes, theme
  data/
    local/                  SQLite on the phone (drift): offline copy only
    classes_repository.dart reads classes from Supabase, caches in SQLite
    sample_data.dart        demo-mode data
  features/
    auth/                   role picker (Parent / Staff / Admin) and login
    parent/ teacher/ qc/ coordinator/ admin/   each role's home
  shared/                   common frame, today's classes list
```

## Commands

```bash
flutter pub get
flutter run                                   # demo mode
flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
flutter test
flutter build apk --release                   # APK for testers
flutter build appbundle                       # AAB for Google Play
dart run build_runner build --delete-conflicting-outputs   # after changing SQLite tables
```

## Release signing (before the Play Store)

Tester APKs are signed with the debug key. For the store, create your own key once and keep it safe: losing it means you cannot update the app.

```bash
keytool -genkey -v -keystore ~/rattil-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Then create `android/key.properties` (it is git-ignored, never commit it):

```
storePassword=...
keyPassword=...
keyAlias=upload
storeFile=/home/you/rattil-upload.jks
```

Release builds use this key automatically when the file exists.

Change the app id `com.rattil.rattil` in `android/app/build.gradle.kts` before the first store upload if the name changes. It cannot be changed after.
