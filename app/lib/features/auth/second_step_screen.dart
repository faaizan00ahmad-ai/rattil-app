import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;
import 'package:url_launcher/url_launcher.dart';

import '../../core/second_step.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../shared/text_dialog.dart' show showMessage, userMessage;

export '../../core/second_step.dart';

/// R5-7: the page an office account sees until its sign-in code is done.
const secondStepPath = '/second-step';

const wrongCodeMessage = 'That code did not work. Check the time on your phone and try the newest code.';

/// "ABCD EFGH IJKL ...": the setup key in groups of four, easier to type.
String groupKey(String key) {
  final clean = key.replaceAll(RegExp(r'\s'), '');
  return [for (var i = 0; i < clean.length; i += 4) clean.substring(i, i + 4 > clean.length ? clean.length : i + 4)].join(' ');
}

/// R5-7: the Admin and the Coordinators add a code from an authenticator
/// app (first time: set it up; after that: type the code). Live mode only.
class SecondStepScreen extends ConsumerStatefulWidget {
  const SecondStepScreen({super.key});

  @override
  ConsumerState<SecondStepScreen> createState() => _SecondStepScreenState();
}

class _SecondStepScreenState extends ConsumerState<SecondStepScreen> {
  final _code = TextEditingController();
  TotpSetup? _setup;
  Object? _setupError;
  bool _busy = false;
  String? _error;

  bool get _enrol => ref.read(sessionProvider)?.needsSecondStep == SecondStep.enrol;

  @override
  void initState() {
    super.initState();
    _code.addListener(() => setState(() {}));
    if (_enrol) _startSetup();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _startSetup() async {
    setState(() {
      _setup = null;
      _setupError = null;
    });
    try {
      final setup = await ref.read(secondStepAuthProvider).startEnrol();
      if (mounted) setState(() => _setup = setup);
    } catch (e) {
      if (mounted) setState(() => _setupError = e);
    }
  }

  Future<void> _openApp() async {
    final messenger = ScaffoldMessenger.of(context);
    final uri = _setup?.uri;
    if (uri == null) return;
    var opened = false;
    try {
      opened = await launchUrl(Uri.parse(uri), mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened) showMessage(messenger, 'No authenticator app opened. Install one, or type the setup key into it.');
  }

  Future<void> _copyKey() async {
    final messenger = ScaffoldMessenger.of(context);
    final secret = _setup?.secret;
    if (secret == null) return;
    await Clipboard.setData(ClipboardData(text: secret));
    showMessage(messenger, 'Key copied.');
  }

  Future<void> _submit() async {
    final code = _code.text.trim();
    if (code.length != 6) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = ref.read(secondStepAuthProvider);
    try {
      if (_enrol) {
        final setup = _setup;
        if (setup == null) return;
        await auth.confirmEnrol(setup.factorId, code);
      } else {
        await auth.verify(code);
      }
      if (!mounted) return;
      // The router then opens the role's home.
      ref.read(sessionProvider.notifier).secondStepDone();
    } on AuthException catch (e) {
      if (mounted) {
        setState(() => _error = e.statusCode == '429' ? 'Too many tries. Please wait a minute, then try again.' : wrongCodeMessage);
      }
    } catch (e) {
      if (mounted) setState(() => _error = userMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(sessionProvider.notifier).signOut();
    } catch (e) {
      showMessage(messenger, userMessage(e));
    }
  }

  Widget _codeField() => TextField(
        key: const ValueKey('second-step-code'),
        controller: _code,
        keyboardType: TextInputType.number,
        autofillHints: const [AutofillHints.oneTimeCode],
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
        decoration: const InputDecoration(labelText: '6-digit code', counterText: ''),
        style: const TextStyle(fontSize: 20, letterSpacing: 4),
        onSubmitted: (_) => _submit(),
      );

  Widget _submitButton(String label) => FilledButton(
        key: const ValueKey('second-step-submit'),
        onPressed: _busy || _code.text.trim().length != 6 || (_enrol && _setup == null) ? null : _submit,
        child: _busy
            ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : Text(label),
      );

  List<Widget> _errorText() => [
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, key: const ValueKey('second-step-error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ];

  Widget _step(String number, String title, List<Widget> children) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('$number. $title', style: text.titleMedium),
          const SizedBox(height: 12),
          ...children,
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final step = ref.watch(sessionProvider.select((u) => u?.needsSecondStep ?? SecondStep.none));
    final enrol = step == SecondStep.enrol;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(enrol ? 'Set up sign-in codes' : 'Enter your sign-in code'),
      ),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        if (enrol) ...[
          const Text('Rattil office accounts need a second step. Use an authenticator app, '
              'such as Google Authenticator or Microsoft Authenticator.'),
          const SizedBox(height: 16),
          _step('1', 'Add Rattil to your authenticator app', [
            if (_setup == null && _setupError == null)
              const Center(child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator()))
            else if (_setup == null) ...[
              Text('Could not start the set-up. ${userMessage(_setupError!)}'),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: _startSetup, child: const Text('Try again')),
            ] else ...[
              FilledButton.icon(
                key: const ValueKey('second-step-open-app'),
                onPressed: _openApp,
                icon: const Icon(Icons.open_in_new),
                label: const Text('Open authenticator app'),
              ),
              const SizedBox(height: 12),
              const Text('Or type this setup key into the app:', style: TextStyle(color: RattilColors.ink2, fontSize: 13)),
              const SizedBox(height: 4),
              SelectableText(
                groupKey(_setup!.secret),
                key: const ValueKey('second-step-key'),
                style: const TextStyle(fontFamily: 'monospace', fontSize: 16, letterSpacing: 1, color: RattilColors.ink),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(onPressed: _copyKey, icon: const Icon(Icons.copy), label: const Text('Copy key')),
              ),
            ],
          ]),
          const SizedBox(height: 12),
          _step('2', 'Enter the 6-digit code it shows', [_codeField()]),
          ..._errorText(),
          const SizedBox(height: 16),
          _submitButton('Turn on'),
        ] else ...[
          const Text('Open your authenticator app and type the 6-digit code for Rattil.'),
          const SizedBox(height: 16),
          _codeField(),
          ..._errorText(),
          const SizedBox(height: 16),
          _submitButton('Continue'),
        ],
        const SizedBox(height: 8),
        TextButton(key: const ValueKey('second-step-sign-out'), onPressed: _signOut, child: const Text('Sign out')),
        if (!enrol) ...[
          const SizedBox(height: 16),
          const Text('Lost your phone? Ask the academy owner to reset your sign-in codes.',
              style: TextStyle(color: RattilColors.ink2, fontSize: 13)),
        ],
      ]),
    );
  }
}
