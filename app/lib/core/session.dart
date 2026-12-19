import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/local/database_provider.dart';
import 'config.dart';
import 'roles.dart';

/// The signed-in user, as the app needs it.
class AppUser {
  const AppUser({required this.id, required this.name, required this.role, this.demo = false});
  final String id;
  final String name;
  final AppRole role;
  final bool demo;
}

class SessionController extends Notifier<AppUser?> {
  @override
  AppUser? build() => null;

  /// Signs in with Supabase, then reads the role from `profiles`.
  /// Throws [AuthException] or [StateError] on failure.
  Future<void> signIn(String email, String password, LoginEntry entry) async {
    final client = Supabase.instance.client;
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
    state = AppUser(id: res.user!.id, name: profile['full_name'] as String? ?? '', role: role);
  }

  /// Demo mode: no backend configured, sign in as any role with sample data.
  void signInDemo(AppRole role) {
    state = AppUser(id: 'demo-${role.name}', name: 'Demo ${role.label}', role: role, demo: true);
  }

  Future<void> signOut() async {
    if (AppConfig.hasBackend && state?.demo == false) {
      await Supabase.instance.client.auth.signOut();
    }
    await ref.read(appDatabaseProvider).clearAll();
    state = null;
  }

  static bool _entryAllows(LoginEntry entry, AppRole role) => switch (entry) {
        LoginEntry.parent => role == AppRole.parent,
        LoginEntry.staff => role == AppRole.teacher || role == AppRole.qc || role == AppRole.coordinator,
        LoginEntry.admin => role == AppRole.admin,
      };
}

final sessionProvider = NotifierProvider<SessionController, AppUser?>(SessionController.new);
