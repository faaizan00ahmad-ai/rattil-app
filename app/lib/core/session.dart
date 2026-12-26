import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/local/database_provider.dart';
import 'config.dart';
import 'demo_people.dart';
import 'error_reporting.dart';
import 'local_drafts.dart';
import 'push.dart';
import 'roles.dart';
import 'second_step.dart';
import 'sign_out_auth.dart';

/// The signed-in user, as the app needs it.
class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.role,
    this.demo = false,
    this.needsOnboarding = false,
    this.needsSecondStep = SecondStep.none,
  });
  final String id;
  final String name;
  final AppRole role;
  final bool demo;

  /// A parent who has not added a family and learners yet.
  final bool needsOnboarding;

  /// R5-7: an Admin or Coordinator who still has to set up, or enter, the
  /// code from an authenticator app. Live mode only; never saved.
  final SecondStep needsSecondStep;

  AppUser copyWith({bool? needsOnboarding, AppRole? role, SecondStep? needsSecondStep}) => AppUser(
        id: id,
        name: name,
        role: role ?? this.role,
        demo: demo,
        needsOnboarding: needsOnboarding ?? this.needsOnboarding,
        needsSecondStep: needsSecondStep ?? this.needsSecondStep,
      );
}

/// Result of [SessionController.signUp].
enum SignUpResult { signedIn, confirmEmail }

/// Who was signed in when the app last ran, read in main() before the app
/// starts. Android can close Rattil while someone is in another app (Google
/// Meet, the browser); this brings them back where they were.
final initialUserProvider = Provider<AppUser?>((ref) => null);

const _savedSessionKey = 'session.v1';

/// Where the reset-password email link opens the app (B-114). Add it to the
/// Supabase project's Auth redirect URLs.
const passwordResetRedirect = 'rattil://app/reset-password';

/// The app's page for that link.
const resetPasswordPath = '/reset-password';

/// The saved user, if their sign-in is still valid on this phone.
Future<AppUser?> restoreSavedUser() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_savedSessionKey);
    if (raw == null) return null;
    final m = jsonDecode(raw) as Map<String, dynamic>;
    final demo = m['demo'] == true;
    final id = m['id'] as String;
    if (demo) {
      if (AppConfig.hasBackend) return null;
    } else {
      if (!AppConfig.hasBackend) return null;
      if (Supabase.instance.client.auth.currentUser?.id != id) return null;
    }
    final role = AppRole.fromName(m['role'] as String);
    return AppUser(
      id: id,
      name: m['name'] as String? ?? '',
      role: role,
      demo: demo,
      needsOnboarding: m['needs_onboarding'] == true,
      // R5-7: read again from the restored session, never from the save.
      needsSecondStep: demo ? SecondStep.none : secondStepFor(role, SupabaseSecondStepAuth()),
    );
  } catch (_) {
    return null;
  }
}

Future<void> _saveUser(AppUser? user) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (user == null) {
      await prefs.remove(_savedSessionKey);
    } else {
      await prefs.setString(
          _savedSessionKey,
          jsonEncode({
            'id': user.id,
            'name': user.name,
            'role': user.role.name,
            'demo': user.demo,
            'needs_onboarding': user.needsOnboarding,
          }));
    }
  } catch (_) {
    // Not saved: the person signs in again next time.
  }
}

class SessionController extends Notifier<AppUser?> {
  @override
  AppUser? build() {
    listenSelf((_, next) {
      DemoWorld.useId(next?.demo == true ? next!.id : null, role: next?.role);
      unawaited(_saveUser(next));
    });
    final initial = ref.read(initialUserProvider);
    DemoWorld.useId(initial?.demo == true ? initial!.id : null, role: initial?.role);
    return initial;
  }

  /// Signs in with Supabase, then reads the role from `profiles`.
  /// Throws [AuthException] or [StateError] on failure.
  Future<void> signIn(String email, String password, LoginEntry entry) async {
    final client = Supabase.instance.client;
    // Learners type a username, not an email.
    if (entry == LoginEntry.learner && !email.contains('@')) {
      email = '${email.toLowerCase()}@${AppConfig.learnerEmailDomain}';
    }
    final res = await client.auth.signInWithPassword(email: email, password: password);
    await _useSignedIn(res.user!.id, entry);
  }

  /// Reads the role from `profiles` for the Supabase user now signed in.
  /// With an [entry], the role must be one that entry allows.
  Future<void> _useSignedIn(String userId, [LoginEntry? entry]) async {
    final client = Supabase.instance.client;
    final profile = await client
        .from('profiles')
        .select('full_name, role')
        .eq('id', userId)
        .single();
    final role = AppRole.fromName(profile['role'] as String);
    if (entry != null && !_entryAllows(entry, role)) {
      await client.auth.signOut();
      throw StateError('This account cannot sign in as ${entry.name}.');
    }
    var needsOnboarding = false;
    if (role == AppRole.parent) {
      final family = await client.from('families').select('id').eq('parent_id', userId).maybeSingle();
      needsOnboarding = family == null;
    }
    state = AppUser(
      id: userId,
      name: profile['full_name'] as String? ?? '',
      role: role,
      needsOnboarding: needsOnboarding,
      needsSecondStep: secondStepFor(role, ref.read(secondStepAuthProvider)),
    );
    unawaited(ref.read(pushServiceProvider).register());
  }

  /// R5-7: reads the session's level again (after the code was entered, or
  /// when Supabase says a challenge was verified).
  void refreshSecondStep() {
    final user = state;
    if (user == null || user.demo) return;
    final next = secondStepFor(user.role, ref.read(secondStepAuthProvider));
    if (next != user.needsSecondStep) state = user.copyWith(needsSecondStep: next);
  }

  /// R5-7: the code was accepted on the second-step screen.
  void secondStepDone() {
    final user = state;
    if (user != null && user.needsSecondStep != SecondStep.none) state = user.copyWith(needsSecondStep: SecondStep.none);
  }

  /// B-114: emails a link to set a new password. Supabase says nothing about
  /// whether the email has an account, and neither does the app. Demo mode
  /// sends nothing. Sending at volume needs the email provider (Q-06).
  Future<void> sendPasswordReset(String email) async {
    if (!AppConfig.hasBackend) return;
    await Supabase.instance.client.auth.resetPasswordForEmail(email.trim(), redirectTo: passwordResetRedirect);
  }

  /// B-114: the reset link opened the app with a recovery session; saves
  /// the new password and signs the person in. Throws [StateError] when the
  /// link has expired, [AuthException] when Supabase refuses the password.
  Future<void> setNewPassword(String password) async {
    if (password.length < 8) throw StateError('Use at least 8 characters');
    if (!AppConfig.hasBackend) throw StateError('Demo mode: passwords are not changed. Sign in with a demo account.');
    final auth = Supabase.instance.client.auth;
    final user = auth.currentUser;
    if (auth.currentSession == null || user == null) {
      throw StateError('This link has expired. Ask for a new one from Forgot password.');
    }
    await auth.updateUser(UserAttributes(password: password));
    await _useSignedIn(user.id);
  }

  /// Creates a parent account. Every new account is a parent; staff roles
  /// are given by an Admin. If the Supabase project requires email
  /// confirmation there is no session yet, and the parent signs in after
  /// confirming.
  Future<SignUpResult> signUp(String fullName, String email, String password) async {
    final res = await Supabase.instance.client.auth.signUp(
      email: email,
      password: password,
      data: {'full_name': fullName},
    );
    if (res.session == null || res.user == null) return SignUpResult.confirmEmail;
    state = AppUser(id: res.user!.id, name: fullName, role: AppRole.parent, needsOnboarding: true);
    unawaited(ref.read(pushServiceProvider).register());
    return SignUpResult.signedIn;
  }

  /// A new demo family (B-241): its own empty world, not the Khan family.
  void signUpDemo(String fullName) {
    state = AppUser(id: demoNewParentId, name: fullName, role: AppRole.parent, demo: true, needsOnboarding: true);
  }

  /// Creates a free reading account (Quran and Adhkar). The server makes it
  /// a `reader` because of `account_type` in the sign-up data.
  Future<SignUpResult> signUpReader(String fullName, String email, String password) async {
    final res = await Supabase.instance.client.auth.signUp(
      email: email,
      password: password,
      data: {'full_name': fullName, 'account_type': 'reader'},
    );
    if (res.session == null || res.user == null) return SignUpResult.confirmEmail;
    state = AppUser(id: res.user!.id, name: fullName, role: AppRole.reader);
    unawaited(ref.read(pushServiceProvider).register());
    return SignUpResult.signedIn;
  }

  void signUpDemoReader(String fullName) {
    state = AppUser(id: 'demo-reader', name: fullName, role: AppRole.reader, demo: true);
  }

  /// "Learn with a teacher" (B-118): opens the parent onboarding while the
  /// account stays a reading account, so the reading tabs, bookmarks and
  /// notes stay if the person stops. The role becomes parent only when the
  /// onboarding is sent ([completeOnboarding]; on the server,
  /// submit_onboarding does both in one transaction).
  void startEnrolment() {
    final user = state;
    if (user == null || user.role != AppRole.reader) throw StateError('Only a reading account can do this.');
    state = user.copyWith(needsOnboarding: true);
  }

  /// "Back to reading": the reader stops enrolling and keeps their tabs.
  void stopEnrolment() {
    final user = state;
    if (user != null && user.role == AppRole.reader) state = user.copyWith(needsOnboarding: false);
  }

  /// Onboarding was sent: a reader who enrolled is now a parent.
  void completeOnboarding() {
    final user = state;
    if (user != null) {
      state = user.copyWith(needsOnboarding: false, role: user.role == AppRole.reader ? AppRole.parent : null);
    }
  }

  /// Demo mode: no backend configured, sign in as any role with sample data.
  void signInDemo(AppRole role) => _useDemo(demoPersonFor(role));

  /// Demo mode with a demo account's email (or learner username) and
  /// password (or PIN). Throws [StateError] if they do not match.
  void signInDemoLogin(String login, String password, LoginEntry entry) {
    final person = findDemoLogin(login, password);
    if (person == null) {
      throw StateError(entry == LoginEntry.learner ? 'Wrong username or PIN.' : 'Wrong email or password.');
    }
    if (!_entryAllows(entry, person.role)) throw StateError('This account cannot sign in as ${entry.name}.');
    _useDemo(person);
  }

  void _useDemo(DemoPerson p) {
    DemoWorld.useId(p.id);
    state = AppUser(id: p.id, name: p.name, role: p.role, demo: true);
  }

  /// R5-12: true while the session is being ended, so the sign-out event
  /// that Supabase sends for it does not start a second clean-up.
  bool _ending = false;

  /// The local database and the drafts go, whatever else failed: a shared
  /// family phone must not keep the last person's classes, messages and
  /// report drafts.
  Future<void> _clearPhone() async {
    try {
      await ref.read(appDatabaseProvider).clearAll();
    } catch (e, s) {
      reportError(e, s, where: 'clearAll');
    }
    await clearLocalDrafts();
  }

  /// After the account was deleted on the server: forget it locally.
  Future<void> forgetDeletedAccount() async {
    final user = state;
    _ending = true;
    try {
      await ref.read(pushServiceProvider).unregister();
      if (user != null && !user.demo) await ref.read(signOutAuthProvider).signOutLocal();
    } catch (e, s) {
      reportError(e, s, where: 'forgetDeletedAccount');
    } finally {
      await _clearPhone();
      state = null;
      _ending = false;
    }
  }

  /// Never throws: with no internet the server call fails, the session is
  /// ended on this phone only, and the phone is cleared all the same.
  Future<void> signOut() async {
    final user = state;
    _ending = true;
    try {
      if (user != null && !user.demo) {
        final auth = ref.read(signOutAuthProvider);
        try {
          await ref.read(pushServiceProvider).unregister();
          await auth.signOut();
        } catch (e, s) {
          reportError(e, s, where: 'signOut');
          try {
            await auth.signOutLocal();
          } catch (e, s) {
            reportError(e, s, where: 'signOutLocal');
          }
        }
      }
    } finally {
      await _clearPhone();
      state = null;
      _ending = false;
    }
  }

  /// R5-12: Supabase ended a live session outside the app (it expired, or
  /// was ended on the server). Clears the phone like [signOut]. Does nothing
  /// for a demo user, with nobody signed in, or while a sign-out is running,
  /// so the event a sign-out causes does not loop. True when it cleared.
  Future<bool> sessionEnded() async {
    final user = state;
    if (user == null || user.demo || _ending) return false;
    _ending = true;
    try {
      await ref.read(pushServiceProvider).unregister();
      await ref.read(signOutAuthProvider).signOutLocal();
    } catch (e, s) {
      reportError(e, s, where: 'sessionEnded');
    } finally {
      await _clearPhone();
      state = null;
      _ending = false;
    }
    return true;
  }

  static bool _entryAllows(LoginEntry entry, AppRole role) => switch (entry) {
        LoginEntry.parent => role == AppRole.parent,
        LoginEntry.learner => role == AppRole.learner,
        LoginEntry.staff => role == AppRole.teacher || role == AppRole.qc || role == AppRole.coordinator || role == AppRole.scholar,
        LoginEntry.admin => role == AppRole.admin,
        LoginEntry.reader => role == AppRole.reader,
      };
}

final sessionProvider = NotifierProvider<SessionController, AppUser?>(SessionController.new);
