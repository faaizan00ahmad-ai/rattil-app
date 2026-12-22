import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/roles.dart';
import '../../core/session.dart';
import '../../data/account_repository.dart';
import '../../data/reader_repository.dart';
import '../../shared/role_shell.dart';
import '../../shared/text_dialog.dart';
import '../scholars/scholars_screen.dart';
import '../companion/companion_home_screen.dart';
import 'adhkar_screens.dart';
import 'enroll_screen.dart';
import 'quran_screens.dart';
import 'tasbeeh_screen.dart';

/// The free reading account: Quran (read and listen), Adhkar, Tasbeeh,
/// Learn with a teacher, Account. A reader sees no family, class or staff data.
class ReaderHomeScreen extends StatelessWidget {
  const ReaderHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const RoleShell(
        title: 'Rattil',
        // Readers are told when a scholar answers or a call is near.
        actions: [CompanionButton(), ScholarsAction()],
        tabs: [
          ShellTab(label: 'Quran', icon: Icons.menu_book_outlined, body: QuranTab()),
          ShellTab(label: 'Adhkar', icon: Icons.wb_twilight_outlined, body: AdhkarTab()),
          ShellTab(label: 'Tasbeeh', icon: Icons.touch_app_outlined, body: TasbeehTab()),
          ShellTab(modules: ['reader_enroll'], label: 'Learn', icon: Icons.school_outlined, body: LearnWithTeacherTab()),
          ShellTab(label: 'Account', icon: Icons.person_outline, body: ReaderAccountTab()),
        ],
      );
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

/// Quran, Adhkar and Tasbeeh for parents, learners and staff, opened from
/// the book button in their app bar. Shows only the parts that are on.
class ReadLibraryScreen extends ConsumerStatefulWidget {
  const ReadLibraryScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ReadLibraryScreen()));

  @override
  ConsumerState<ReadLibraryScreen> createState() => _ReadLibraryScreenState();
}

class _ReadLibraryScreenState extends ConsumerState<ReadLibraryScreen> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final side = ref.watch(readSideProvider).value ?? ReadSide.off;
    final tabs = [
      if (side.quran) const ShellTab(label: 'Quran', icon: Icons.menu_book_outlined, body: QuranTab()),
      if (side.adhkar) const ShellTab(label: 'Adhkar', icon: Icons.wb_twilight_outlined, body: AdhkarTab()),
      if (side.tasbeeh) const ShellTab(label: 'Tasbeeh', icon: Icons.touch_app_outlined, body: TasbeehTab()),
    ];
    final i = tabs.isEmpty ? 0 : _index.clamp(0, tabs.length - 1);
    return Scaffold(
      appBar: AppBar(title: Text(tabs.isEmpty ? 'Read' : tabs[i].label), actions: const [CompanionButton()]),
      body: tabs.isEmpty ? const ReadOffNotice('Reading') : tabs[i].body,
      bottomNavigationBar: tabs.length < 2
          ? null
          : NavigationBar(
              selectedIndex: i,
              onDestinationSelected: (v) => setState(() => _index = v),
              destinations: [for (final t in tabs) NavigationDestination(icon: Icon(t.icon), label: t.label)],
            ),
    );
  }
}

/// App bar button for every other role, shown while any part is on.
class ReadShortcutButton extends ConsumerWidget {
  const ReadShortcutButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider);
    final side = ref.watch(readSideProvider).value;
    if (user == null || user.role == AppRole.reader || side == null || !side.any) return const SizedBox.shrink();
    return IconButton(
      tooltip: 'Quran and Adhkar',
      icon: const Icon(Icons.auto_stories_outlined),
      onPressed: () => ReadLibraryScreen.open(context),
    );
  }
}
