import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config.dart';
import '../../core/demo_people.dart';
import '../../core/roles.dart';
import '../../core/session.dart';
import 'password_reset_screens.dart';
import '../../core/theme.dart';
import '../../shared/text_dialog.dart' show userMessage;

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, required this.entry});
  final LoginEntry entry;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  List<AppRole> get _demoRoles => switch (widget.entry) {
        LoginEntry.parent => [AppRole.parent],
        LoginEntry.learner => [AppRole.learner],
        LoginEntry.staff => [AppRole.teacher, AppRole.qc, AppRole.coordinator, AppRole.scholar],
        LoginEntry.admin => [AppRole.admin],
        LoginEntry.reader => [AppRole.reader],
      };

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!AppConfig.hasBackend) {
        ref.read(sessionProvider.notifier).signInDemoLogin(_email.text, _password.text.trim(), widget.entry);
        return;
      }
      await ref.read(sessionProvider.notifier).signIn(_email.text.trim(), _password.text, widget.entry);
    } on AuthException catch (e) {
      setState(() => _error = signInErrorText(e.message));
    } on StateError catch (e) {
      setState(() => _error = userMessage(e));
    } catch (_) {
      setState(() => _error = 'Could not sign in. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (widget.entry) {
      LoginEntry.parent => 'Parent sign in',
      LoginEntry.learner => 'Learner sign in',
      LoginEntry.staff => 'Staff sign in',
      LoginEntry.admin => 'Admin sign in',
      LoginEntry.reader => 'Free reading account',
    };
    final learner = widget.entry == LoginEntry.learner;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          ...[
            if (!AppConfig.hasBackend)
              const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: Text('Demo mode: sample data, nothing is saved. Tap an account below to fill it in.',
                    style: TextStyle(color: RattilColors.ink2, fontSize: 13)),
              ),
            if (learner && AppConfig.hasBackend)
              const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: Text('Ask your parent for your username and PIN. They set it up in their Account screen.'),
              ),
            TextField(
              controller: _email,
              keyboardType: learner ? TextInputType.text : TextInputType.emailAddress,
              autofillHints: [learner ? AutofillHints.username : AutofillHints.email],
              autocorrect: false,
              decoration: InputDecoration(labelText: learner ? 'Username' : 'Email'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _password,
              obscureText: true,
              keyboardType: learner ? TextInputType.number : TextInputType.visiblePassword,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(labelText: learner ? 'PIN' : 'Password'),
              onSubmitted: (_) => _signIn(),
            ),
            // B-114: parents and readers reset their own password (staff: Q-28).
            if (widget.entry == LoginEntry.parent || widget.entry == LoginEntry.reader)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => ForgotPasswordScreen.open(context, email: _email.text),
                  child: const Text('Forgot password?'),
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _signIn,
              child: _busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Sign in'),
            ),
            if (widget.entry == LoginEntry.reader) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => context.push('/signup/reader'),
                child: const Text('New here? Create a free reading account'),
              ),
            ],
          ],
          if (!AppConfig.hasBackend) ...[
            const SizedBox(height: 16),
            for (final role in _demoRoles) ...[
              OutlinedButton(
                onPressed: () => ref.read(sessionProvider.notifier).signInDemo(role),
                child: Text('Continue as ${role.label}'),
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 16),
            Text('Demo accounts', style: Theme.of(context).textTheme.titleMedium),
            for (final p in demoPeople.where((p) => _demoRoles.contains(p.role)))
              Card(
                child: ListTile(
                  key: ValueKey('demo-account-${p.id}'),
                  title: Text('${p.name} · ${p.role.label}'),
                  subtitle: Text('${p.note}\n${learner ? 'Username' : 'Email'}: ${p.login}\n${learner ? 'PIN' : 'Password'}: ${p.password}'),
                  isThreeLine: true,
                  trailing: const Icon(Icons.login),
                  onTap: () => setState(() {
                    _email.text = p.login;
                    _password.text = p.password;
                    _error = null;
                  }),
                ),
              ),
          ],
          if (widget.entry == LoginEntry.parent) ...[
            const SizedBox(height: 16),
            TextButton(
              onPressed: () => context.push('/signup'),
              child: const Text('New here? Create a parent account'),
            ),
          ],
        ],
      ),
    );
  }
}

/// B-030: an ended employment bans the login; say so in plain words.
String signInErrorText(String message) =>
    message.toLowerCase().contains('banned') ? 'This account is turned off. Contact the academy.' : message;
