import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/local/database_provider.dart';
import 'config.dart';
import 'push.dart';
import 'roles.dart';

/// The signed-in user, as the app needs it.
class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.role,
    this.demo = false,
    this.needsOnboarding = false,
  });
  final String id;
  final String name;
  final AppRole role;
  final bool demo;

  /// A parent who has not added a family and learners yet.
  final bool needsOnboarding;

  AppUser copyWith({bool? needsOnboarding}) => AppUser(
        id: id,
        name: name,
        role: role,
        demo: demo,
        needsOnboarding: needsOnboarding ?? this.needsOnboarding,
      );
}

/// Result of [SessionController.signUp].
enum SignUpResult { signedIn, confirmEmail }

class SessionController extends Notifier<AppUser?> {
  @override
  AppUser? build() => null;

  /// Signs in with Supabase, then reads the role from `profiles`.
  /// Throws [AuthException] or [StateError] on failure.
  Future<void> signIn(String email, String password, LoginEntry entry) async {
    final client = Supabase.instance.client;
    // Learners type a username, not an email.
    if (entry == LoginEntry.learner && !email.contains('@')) {
      email = '${email.toLowerCase()}@${AppConfig.learnerEmailDomain}';
    }
    final res = await client.auth.signInWithPassword(email: email, password: password);
    final profile = await client
        .from('profiles')
        .select('full_name, role')
        .eq('id', res.user!.id)
        .single();
    final role = AppRole.fromName(profile['role'] as String);
    if (!_entryAllows(entry, role)) {
      await client.auth.signOut();
      throw StateError('This account cannot sign in as ${entry.name}.');
    }
    var needsOnboarding = false;
    if (role == AppRole.parent) {
      final family = await client.from('families').select('id').eq('parent_id', res.user!.id).maybeSingle();
      needsOnboarding = family == null;
    }
    state = AppUser(
      id: res.user!.id,
      name: profile['full_name'] as String? ?? '',
      role: role,
      needsOnboarding: needsOnboarding,
    );
    unawaited(ref.read(pushServiceProvider).register());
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

  void signUpDemo(String fullName) {
    state = AppUser(id: 'demo-parent', name: fullName, role: AppRole.parent, demo: true, needsOnboarding: true);
  }

  void completeOnboarding() {
    final user = state;
    if (user != null) state = user.copyWith(needsOnboarding: false);
  }

  /// Demo mode: no backend configured, sign in as any role with sample data.
  void signInDemo(AppRole role) {
    // The demo learner is Aisha from the sample family.
    state = AppUser(id: 'demo-${role.name}', name: role == AppRole.learner ? 'Aisha' : 'Demo ${role.label}', role: role, demo: true);
  }

  /// After the account was deleted on the server: forget it locally.
  Future<void> forgetDeletedAccount() async {
    await ref.read(pushServiceProvider).unregister();
    try {
      await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
    } catch (_) {}
    await ref.read(appDatabaseProvider).clearAll();
    state = null;
  }

  Future<void> signOut() async {
    if (AppConfig.hasBackend && state?.demo == false) {
      await ref.read(pushServiceProvider).unregister();
      await Supabase.instance.client.auth.signOut();
    }
    await ref.read(appDatabaseProvider).clearAll();
    state = null;
  }

  static bool _entryAllows(LoginEntry entry, AppRole role) => switch (entry) {
        LoginEntry.parent => role == AppRole.parent,
        LoginEntry.learner => role == AppRole.learner,
        LoginEntry.staff => role == AppRole.teacher || role == AppRole.qc || role == AppRole.coordinator,
        LoginEntry.admin => role == AppRole.admin,
      };
}

final sessionProvider = NotifierProvider<SessionController, AppUser?>(SessionController.new);
