import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';

/// R5-12: the Supabase Auth calls sign-out needs, behind a small interface
/// so tests can fake an offline phone.
abstract class SignOutAuth {
  /// Ends the session on the server and on this phone.
  Future<void> signOut();

  /// Ends the session on this phone only (works offline).
  Future<void> signOutLocal();

  /// Sign-in changes from Supabase; null in demo mode.
  Stream<AuthState>? get changes;
}

/// Live mode: Supabase Auth.
class SupabaseSignOutAuth implements SignOutAuth {
  const SupabaseSignOutAuth();

  @override
  Future<void> signOut() => Supabase.instance.client.auth.signOut();

  @override
  Future<void> signOutLocal() => Supabase.instance.client.auth.signOut(scope: SignOutScope.local);

  @override
  Stream<AuthState>? get changes => AppConfig.hasBackend ? Supabase.instance.client.auth.onAuthStateChange : null;
}

final signOutAuthProvider = Provider<SignOutAuth>((ref) => const SupabaseSignOutAuth());
