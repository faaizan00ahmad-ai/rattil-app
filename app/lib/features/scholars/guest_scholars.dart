import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/clock.dart';
import '../../core/config.dart';
import '../../core/demo_people.dart';
import '../../core/roles.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../data/scholars_repository.dart';
import '../../shared/text_dialog.dart';
import '../auth/password_reset_screens.dart';
import 'scholars_screen.dart';

/// Scholars for a guest: everything is filled in first; signing in is the
/// last step. The draft is kept on the phone ([ScholarDraft]) and
/// [ScholarDraftSender] sends it once the person is signed in.

/// Saves [draft] and asks the guest to sign in (or create a free account).
Future<void> signInToSend(BuildContext context, ScholarDraft draft) async {
  await draft.save();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => ScholarSignInSheet(draft: draft),
  );
}

/// The short sign-in at "Send question" or "Book call": the existing free
/// reading account (email and password, Forgot password, Create account).
class ScholarSignInSheet extends ConsumerStatefulWidget {
  const ScholarSignInSheet({super.key, required this.draft});
  final ScholarDraft draft;

  @override
  ConsumerState<ScholarSignInSheet> createState() => _ScholarSignInSheetState();
}

class _ScholarSignInSheetState extends ConsumerState<ScholarSignInSheet> {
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

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Signed in: the app moves to the reading account's Home, which sends
      // the draft (ScholarDraftSender).
      // QA-R4-05: a Parent's account works here too (their Home sends it).
      Future<void> as(LoginEntry entry) async {
        if (!AppConfig.hasBackend) {
          ref.read(sessionProvider.notifier).signInDemoLogin(_email.text.trim(), _password.text.trim(), entry);
        } else {
          await ref.read(sessionProvider.notifier).signIn(_email.text.trim(), _password.text, entry);
        }
      }
      try {
        await as(LoginEntry.reader);
      } on StateError catch (e) {
        if (!e.message.startsWith('This account cannot sign in as')) rethrow;
        try {
          await as(LoginEntry.parent);
        } on StateError catch (e2) {
          if (!e2.message.startsWith('This account cannot sign in as')) rethrow;
          throw StateError('Sign in with a parent or reading account. Staff and learners ask through their own app.');
        }
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on StateError catch (e) {
      if (mounted) setState(() => _error = userMessage(e));
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not sign in. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final d = widget.draft;
    final what = d.isCall ? 'Your call at ${callWhen(d.startsAt!)} is kept' : 'Your question is kept';
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(d.isCall ? 'Sign in to book' : 'Sign in to send', style: text.titleLarge),
            const SizedBox(height: 4),
            Text('$what on this phone. Sign in and it goes at once, so the scholar can reply to you.',
                style: text.bodySmall),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('draft-email'),
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('draft-password'),
              controller: _password,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: const InputDecoration(labelText: 'Password'),
              onSubmitted: (_) => _signIn(),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => ForgotPasswordScreen.open(context, email: _email.text),
                child: const Text('Forgot password?'),
              ),
            ),
            if (_error != null) ...[
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              const SizedBox(height: 8),
            ],
            FilledButton(
              key: const ValueKey('draft-sign-in'),
              onPressed: _busy ? null : _signIn,
              child: _busy
                  ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(d.isCall ? 'Sign in and book' : 'Sign in and send'),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => context.push('/signup/reader'),
              child: const Text('New here? Create a free account'),
            ),
            if (!AppConfig.hasBackend)
              TextButton(
                onPressed: () => setState(() {
                  final p = demoPeople.firstWhere((p) => p.role == AppRole.reader);
                  _email.text = p.login;
                  _password.text = p.password;
                }),
                child: const Text('Demo: use the demo reading account', style: TextStyle(color: RattilColors.ink2)),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Sends a guest's saved question or call once someone is signed in.
/// Sits, invisible, in the reading account's Home. If the chosen time was
/// taken meanwhile, it offers the next free times.
class ScholarDraftSender extends ConsumerStatefulWidget {
  const ScholarDraftSender({super.key});

  @override
  ConsumerState<ScholarDraftSender> createState() => _ScholarDraftSenderState();
}

class _ScholarDraftSenderState extends ConsumerState<ScholarDraftSender> {
  /// One send at a time, wherever the sender sits.
  static bool _running = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    if (_running || !mounted || ref.read(sessionProvider) == null) return;
    _running = true;
    try {
      final draft = await ScholarDraft.load();
      if (draft == null || !mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      final repo = ref.read(scholarsRepositoryProvider);
      try {
        if (!draft.isCall) {
          await repo.ask(
            category: draft.category!,
            body: draft.body!,
            keepPrivate: draft.keepPrivate,
            preferFemale: draft.preferFemale,
            allowPublish: draft.allowPublish,
            adult: draft.adult,
          );
          await ScholarDraft.clear();
          if (mounted) refreshScholars(ref);
          showMessage(messenger, 'Your question is sent. You will be told when a scholar answers.');
          return;
        }
        await _book(draft, repo, messenger);
      } on PostgrestException catch (e) {
        await ScholarDraft.clear();
        showMessage(messenger, 'Not sent: ${userMessage(e)}');
      } on StateError catch (e) {
        await ScholarDraft.clear();
        showMessage(messenger, 'Not sent: ${userMessage(e)}');
      } catch (_) {
        // Kept on the phone; tried again next time Home opens.
        showMessage(messenger, 'Not sent yet. Check your connection; it is tried again next time.');
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _book(ScholarDraft draft, ScholarsRepository repo, ScaffoldMessengerState messenger) async {
    final now = clock.now();
    final free = await repo.openSlots(draft.scholarId!, now, now.add(const Duration(days: 14)));
    var chosen = draft;
    if (!free.any((s) => s.startsAt.isAtSameMomentAs(draft.startsAt!))) {
      // Taken meanwhile: the next free times.
      if (!mounted) return;
      final slot = await showModalBottomSheet<CallSlot>(
        context: context,
        isScrollControlled: true,
        builder: (_) => NextFreeTimesSheet(draft: draft, slots: free.take(6).toList()),
      );
      if (slot == null) {
        await ScholarDraft.clear();
        showMessage(messenger, 'The call was not booked.');
        return;
      }
      chosen = draft.withTime(slot.startsAt);
      await chosen.save();
    }
    await repo.book(chosen.callRequest);
    await ScholarDraft.clear();
    if (mounted) refreshScholars(ref);
    showMessage(messenger, 'Booked: ${callWhen(chosen.startsAt!)} with ${chosen.scholarName}.');
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// "That time was just taken": the next free times of the same scholar.
class NextFreeTimesSheet extends StatelessWidget {
  const NextFreeTimesSheet({super.key, required this.draft, required this.slots});
  final ScholarDraft draft;
  final List<CallSlot> slots;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('That time was just taken', style: text.titleLarge),
          const SizedBox(height: 4),
          Text(
            slots.isEmpty
                ? '${draft.scholarName} has no other free times in the next two weeks.'
                : 'Pick another time with ${draft.scholarName} (your time).',
            style: text.bodySmall,
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final s in slots)
              ActionChip(
                key: ValueKey('next-slot-${s.startsAt.toIso8601String()}'),
                label: Text(callWhen(s.startsAt)),
                onPressed: () => Navigator.pop(context, s),
              ),
          ]),
          const SizedBox(height: 8),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Not now')),
        ]),
      ),
    );
  }
}
