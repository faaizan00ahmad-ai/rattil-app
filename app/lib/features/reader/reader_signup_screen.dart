import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config.dart';
import '../../core/session.dart';

/// "Read Quran free": a free account for the Quran, Adhkar and Tasbeeh. No
/// payment and no family; "Learn with a teacher" can turn it into a parent
/// account later.
class ReaderSignUpScreen extends ConsumerStatefulWidget {
  const ReaderSignUpScreen({super.key});

  @override
  ConsumerState<ReaderSignUpScreen> createState() => _ReaderSignUpScreenState();
}

class _ReaderSignUpScreenState extends ConsumerState<ReaderSignUpScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final session = ref.read(sessionProvider.notifier);
    if (!AppConfig.hasBackend) {
      session.signUpDemoReader(_name.text.trim());
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final result = await session.signUpReader(_name.text.trim(), _email.text.trim(), _password.text);
      if (result == SignUpResult.confirmEmail && mounted) {
        setState(() => _message = 'Check your email to confirm your account, then sign in.');
      }
    } on AuthException catch (e) {
      setState(() => _message = e.message);
    } catch (_) {
      setState(() => _message = 'Could not create the account. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Read Quran free')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Text('Read the Quran, the morning and evening adhkar and keep a tasbeeh count. Free, no payment. '
                'You can enrol for classes with a teacher later.'),
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              autofillHints: const [AutofillHints.name],
              decoration: const InputDecoration(labelText: 'Your name'),
              validator: (v) => (v == null || v.trim().length < 2) ? 'Enter your name' : null,
            ),
            if (AppConfig.hasBackend) ...[
              const SizedBox(height: 16),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: 'Email'),
                validator: (v) => (v == null || !v.contains('@')) ? 'Enter a valid email' : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _password,
                obscureText: true,
                autofillHints: const [AutofillHints.newPassword],
                decoration: const InputDecoration(labelText: 'Password', helperText: 'At least 8 characters'),
                validator: (v) => (v == null || v.length < 8) ? 'Use at least 8 characters' : null,
              ),
            ] else ...[
              const SizedBox(height: 12),
              const Text('Demo mode: no email or password needed. Bookmarks stay on this phone.'),
            ],
            if (_message != null) ...[
              const SizedBox(height: 16),
              Text(_message!),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Create free account'),
            ),
          ],
        ),
      ),
    );
  }
}
