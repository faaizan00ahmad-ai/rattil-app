import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'roles.dart';

/// R5-7: what an office account still has to do after the password.
enum SecondStep {
  /// Nothing: not an office account, or the code was entered.
  none,

  /// No authenticator app set up yet.
  enrol,

  /// Set up; the code is asked at each sign-in.
  verify,
}

/// A new authenticator set-up. [secret] and [uri] are shown on screen only:
/// never logged or stored.
class TotpSetup {
  const TotpSetup({required this.factorId, required this.secret, required this.uri});
  final String factorId;
  final String secret;
  final String uri;
}

/// The Supabase Auth MFA calls the second step needs, behind a small
/// interface so tests use a fake.
abstract class SecondStepAuth {
  /// The session has passed the code (`aal2`).
  bool get sessionHasCode;

  /// The account has a verified authenticator app.
  bool get hasVerifiedFactor;

  /// Starts a set-up (any unfinished one is removed first).
  Future<TotpSetup> startEnrol();

  /// Checks the first code; the set-up then counts and the session is aal2.
  Future<void> confirmEnrol(String factorId, String code);

  /// Checks the code at sign-in.
  Future<void> verify(String code);
}

/// Live mode: Supabase Auth's TOTP (no cost).
class SupabaseSecondStepAuth implements SecondStepAuth {
  GoTrueClient get _auth => Supabase.instance.client.auth;

  @override
  bool get sessionHasCode =>
      _auth.mfa.getAuthenticatorAssuranceLevel().currentLevel == AuthenticatorAssuranceLevels.aal2;

  @override
  bool get hasVerifiedFactor => _verified(_auth.currentUser?.factors) != null;

  static Factor? _verified(List<Factor>? factors) => (factors ?? const <Factor>[])
      .where((f) => f.factorType == FactorType.totp && f.status == FactorStatus.verified)
      .firstOrNull;

  @override
  Future<TotpSetup> startEnrol() async {
    final factors = await _auth.mfa.listFactors();
    for (final f in factors.all) {
      if (f.status != FactorStatus.verified) await _auth.mfa.unenroll(f.id);
    }
    final r = await _auth.mfa.enroll(factorType: FactorType.totp, issuer: 'Rattil', friendlyName: 'Rattil');
    final totp = r.totp;
    if (totp == null) throw StateError('Could not start the set-up. Try again.');
    return TotpSetup(factorId: r.id, secret: totp.secret, uri: totp.uri);
  }

  @override
  Future<void> confirmEnrol(String factorId, String code) async {
    await _auth.mfa.challengeAndVerify(factorId: factorId, code: code);
  }

  @override
  Future<void> verify(String code) async {
    final factor = _verified(_auth.currentUser?.factors) ?? _verified((await _auth.mfa.listFactors()).all);
    if (factor == null) throw StateError('No authenticator app is set up. Sign out and sign in again.');
    await _auth.mfa.challengeAndVerify(factorId: factor.id, code: code);
  }
}

final secondStepAuthProvider = Provider<SecondStepAuth>((ref) => SupabaseSecondStepAuth());

/// Office accounts only: [SecondStep.none] once the session has the code,
/// [SecondStep.verify] with an app set up, else [SecondStep.enrol]. Other
/// roles never see it. If the level cannot be read, the app does not ask;
/// the database still refuses office actions without the code once the
/// Admin has turned the rule on.
SecondStep secondStepFor(AppRole role, SecondStepAuth auth) {
  if (role != AppRole.admin && role != AppRole.coordinator) return SecondStep.none;
  try {
    if (auth.sessionHasCode) return SecondStep.none;
    return auth.hasVerifiedFactor ? SecondStep.verify : SecondStep.enrol;
  } catch (_) {
    return SecondStep.none;
  }
}
