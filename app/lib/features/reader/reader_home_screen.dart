import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/session.dart';
import '../../data/account_repository.dart';
import '../../data/modules_repository.dart';
import '../../data/reader_repository.dart';
import '../../shared/home_front.dart';
import '../../shared/role_shell.dart';
import '../../shared/text_dialog.dart';
import '../scholars/guest_scholars.dart';
import '../scholars/scholars_screen.dart';
import 'enroll_screen.dart';
import 'quran_screens.dart';

/// The free reading account. Home opens the Quran space (read, listen,
/// saved, search), the Dhikr space (prayer, adhkar, tasbeeh, qibla, more)
/// and "Join classes" (Learn with a teacher, and the Account). A reader sees
/// no family, class or staff data.
class ReaderHomeScreen extends ConsumerWidget {
  const ReaderHomeScreen({super.key, this.space, this.tab});

  /// A deep link's space and tab (see [HomeFront]).
  final String? space;
  final String? tab;

  static const _tabs = [
    ShellTab(modules: ['reader_enroll'], label: 'Learn', icon: Icons.school_outlined, body: LearnWithTeacherTab()),
    ShellTab(label: 'Account', icon: Icons.person_outline, body: ReaderAccountTab()),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(moduleAccessProvider);
    final menu = [
      ProfileMenuEntry(
        label: 'Account',
        icon: Icons.person_outline,
        onTap: (c) => Navigator.of(c).push(MaterialPageRoute<void>(
            builder: (_) => Scaffold(appBar: AppBar(title: const Text('Account')), body: const ReaderAccountTab()))),
      ),
    ];
    return HomeFront(
      name: ref.watch(sessionProvider)?.name ?? '',
      initialSpace: space,
      initialTab: tab,
      menu: menu,
      // Readers are told when a scholar answers or a call is near.
      // ScholarDraftSender: a question or call written as a guest is sent
      // as soon as the reading account is signed in.
      actions: const [ScholarsAction(), ScholarDraftSender()],
      hasClasses: access.on('reader_enroll'),
      classesTitle: 'Join classes',
      classesLine: 'Live 1-on-1 with a teacher',
      classes: (onHome) => RoleShell(
        title: 'Rattil',
        onHome: onHome,
        actions: const [ScholarsAction(), ScholarDraftSender()],
        tabs: _tabs,
      ),
    );
  }
}

class ReaderAccountTab extends ConsumerWidget {
  const ReaderAccountTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider);
    return ListView(padding: const EdgeInsets.all(16), children: [
      ListTile(
        leading: const CircleAvatar(child: Icon(Icons.person)),
        title: Text(user?.name.isNotEmpty == true ? user!.name : 'Reader'),
        subtitle: const Text('Free reading account'),
      ),
      const ScholarsCard(),
      ListTile(
        leading: const Icon(Icons.info_outline),
        title: const Text('About the text'),
        subtitle: const Text('Where the Quran text, recitations and Adhkar come from'),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AboutTextScreen())),
      ),
      ListTile(
        leading: const Icon(Icons.bookmarks_outlined),
        title: const Text('Bookmarks'),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BookmarksScreen())),
      ),
      ListTile(
        leading: const Icon(Icons.logout),
        title: const Text('Sign out'),
        onTap: () => ref.read(sessionProvider.notifier).signOut(),
      ),
      ListTile(
        leading: Icon(Icons.delete_forever_outlined, color: Theme.of(context).colorScheme.error),
        title: Text('Delete my account', style: TextStyle(color: Theme.of(context).colorScheme.error)),
        subtitle: const Text('Erases your bookmarks and reading place. Gifts are kept for the accounts, without your name.'),
        onTap: () => _delete(context, ref),
      ),
    ]);
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showTextDialog<bool>(
      context,
      title: 'Delete my account?',
      message: 'Your login, bookmarks and reading place are erased and any monthly gift is stopped. '
          'Gifts already made stay in the academy\'s accounts without your name. '
          'This cannot be undone. Type DELETE to confirm.',
      label: 'Type DELETE',
      actions: const [('Delete my account', true)],
    );
    if (result == null) return;
    if (result.$2.trim() != 'DELETE') {
      showMessage(messenger, 'Not deleted: type DELETE in capitals to confirm.');
      return;
    }
    final userId = ref.read(sessionProvider)?.id;
    try {
      await ref.read(accountRepositoryProvider).deleteAccount();
      if (userId != null) await forgetReadingOnPhone(userId);
      showMessage(messenger, 'Your account has been deleted.');
      await ref.read(sessionProvider.notifier).forgetDeletedAccount();
    } on FunctionException catch (e) {
      showMessage(messenger, '${(e.details as Map?)?['error'] ?? 'Could not delete. Try again.'}');
    } on StateError catch (e) {
      showMessage(messenger, e.message);
    } catch (_) {
      showMessage(messenger, 'Could not delete. Check your connection and try again.');
    }
  }
}
