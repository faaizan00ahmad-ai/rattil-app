import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config.dart';
import '../../core/roles.dart';
import '../../core/session.dart';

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
        LoginEntry.staff => [AppRole.teacher, AppRole.qc, AppRole.coordinator],
        LoginEntry.admin => [AppRole.admin],
      };

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(sessionProvider.notifier).signIn(_email.text.trim(), _password.text, widget.entry);
    } on AuthException catch (e) {
      setState(() => _error = e.message);
    } on StateError catch (e) {
      setState(() => _error = e.message);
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
    };
    final learner = widget.entry == LoginEntry.learner;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (AppConfig.hasBackend) ...[
            if (learner)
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
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _signIn,
              child: _busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Sign in'),
            ),
          ] else ...[
            const Text('No server is configured in this build, so the app runs with sample data. Pick a role to look around.'),
            const SizedBox(height: 24),
            for (final role in _demoRoles) ...[
              FilledButton(
                onPressed: () => ref.read(sessionProvider.notifier).signInDemo(role),
                child: Text('Continue as ${role.label}'),
              ),
              const SizedBox(height: 12),
            ],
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
