import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config.dart';
import '../../core/session.dart';

/// Always the same answer, so nobody can find out whether an email has an
/// account (B-114).
const resetLinkSentMessage = 'If this email has an account, we have sent a link to reset your password.';

/// B-114 "Forgot password?" for parents and readers: asks for the email and
/// sends Supabase's reset link. Demo mode sends nothing but says the same.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key, this.email = ''});
  final String email;

  static Future<void> open(BuildContext context, {String email = ''}) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => ForgotPasswordScreen(email: email)));

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.email.contains('@') ? widget.email.trim() : '');
  bool _busy = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(sessionProvider.notifier).sendPasswordReset(_email.text);
      if (mounted) setState(() => _sent = true);
    } on AuthException catch (e) {
      // Too many tries is the only refusal worth naming; it says nothing
      // about the account.
      setState(() => _error = e.statusCode == '429'
          ? 'Too many tries. Please wait a minute, then try again.'
          : 'Could not send the link. Check your connection and try again.');
    } catch (_) {
      setState(() => _error = 'Could not send the link. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Forgot password')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(24), children: [
          if (_sent) ...[
            const Icon(Icons.mark_email_read_outlined, size: 48),
            const SizedBox(height: 16),
            Text(resetLinkSentMessage, style: text.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            Text(
              AppConfig.hasBackend
                  ? 'Open the link on this phone to set a new password. It works for one hour. '
                      'Check your spam folder if it has not arrived in a few minutes.'
                  : 'Demo: nothing is sent and passwords are not changed. Sign in with a demo account.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Back to sign in')),
          ] else ...[
            const Text('Type the email you signed up with. We will send you a link to set a new password.'),
            const SizedBox(height: 16),
            TextFormField(
              key: const ValueKey('forgot-email'),
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Email'),
              validator: (v) => (v == null || !RegExp(r'^\S+@\S+\.\S+$').hasMatch(v.trim())) ? 'Enter a valid email' : null,
              onFieldSubmitted: (_) => _send(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _send,
              child: _busy
                  ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Send reset link'),
            ),
          ],
        ]),
      ),
    );
  }
}

/// B-114: the page the reset link opens. Two password fields (8 or more
/// characters); saving signs the person in.
class SetNewPasswordScreen extends ConsumerStatefulWidget {
  const SetNewPasswordScreen({super.key});

  @override
  ConsumerState<SetNewPasswordScreen> createState() => _SetNewPasswordScreenState();
}

class _SetNewPasswordScreenState extends ConsumerState<SetNewPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _again = TextEditingController();
  bool _busy = false;
  bool _show = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(sessionProvider.notifier).setNewPassword(_password.text);
      // Signed in: the router takes the person to their home.
    } on AuthException catch (e) {
      setState(() => _error = e.message);
    } on StateError catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'Could not save the password. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final eye = IconButton(
      tooltip: _show ? 'Hide password' : 'Show password',
      icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
      onPressed: () => setState(() => _show = !_show),
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Set a new password'),
        leading: IconButton(tooltip: 'Back', icon: const Icon(Icons.arrow_back), onPressed: () => context.go('/')),
      ),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(24), children: [
          const Text('Choose a new password for your Rattil account.'),
          const SizedBox(height: 16),
          TextFormField(
            key: const ValueKey('new-password'),
            controller: _password,
            obscureText: !_show,
            autofillHints: const [AutofillHints.newPassword],
            decoration: InputDecoration(labelText: 'New password', helperText: 'At least 8 characters', suffixIcon: eye),
            validator: (v) => (v == null || v.length < 8) ? 'Use at least 8 characters' : null,
          ),
          const SizedBox(height: 16),
          TextFormField(
            key: const ValueKey('new-password-again'),
            controller: _again,
            obscureText: !_show,
            autofillHints: const [AutofillHints.newPassword],
            decoration: const InputDecoration(labelText: 'Type it again'),
            validator: (v) => v != _password.text ? 'The two passwords are not the same' : null,
            onFieldSubmitted: (_) => _save(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: _busy
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Save and sign in'),
          ),
        ]),
      ),
    );
  }
}
