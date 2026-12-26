import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/admin/admin_home_screen.dart';
import '../features/auth/login_screen.dart';
import '../features/auth/password_reset_screens.dart';
import '../features/auth/role_picker_screen.dart';
import '../features/auth/second_step_screen.dart';
import '../features/auth/signup_screen.dart';
import '../features/parent/onboarding/enrol_who.dart';
import '../features/parent/onboarding/onboarding_screen.dart';
import '../features/companion/companion_home_screen.dart';
import '../features/coordinator/coordinator_home_screen.dart';
import '../features/donations/donate_screen.dart';
import '../features/learner/learner_home_screen.dart';
import '../features/parent/parent_home_screen.dart';
import '../features/qc/qc_home_screen.dart';
import '../features/reader/enroll_screen.dart';
import '../features/reader/reader_home_screen.dart';
import '../features/reader/reader_signup_screen.dart';
import '../features/scholars/scholar_home_screen.dart';
import '../features/teacher/teacher_home_screen.dart';
import 'roles.dart';
import 'session.dart';

const onboardingPath = '/parent/onboarding';

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(sessionProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (context, state) {
      final user = ref.read(sessionProvider);
      final loc = state.matchedLocation;
      // R5-7: an office account without its sign-in code sees only the
      // second step (with Sign out), and nobody else sees that page.
      if (user != null && user.needsSecondStep != SecondStep.none) return loc == secondStepPath ? null : secondStepPath;
      if (loc == secondStepPath) return user == null ? '/' : user.role.homePath;
      // B-114: the reset link's page works signed in or not.
      if (loc == resetPasswordPath) return null;
      // Donations v2: the Donate page works signed in or not (guests give
      // without an account).
      if (loc == donatePath) return null;
      final atAuth = loc == '/' || loc.startsWith('/login') || loc.startsWith('/signup') || loc == '/explore' || loc == '/enrol';
      if (user == null) return atAuth ? null : '/';
      if (user.needsOnboarding) return loc == onboardingPath ? null : onboardingPath;
      // Signed in: keep each role inside its own area.
      final home = user.role.homePath;
      if (atAuth || loc == onboardingPath || !loc.startsWith(home)) return home;
      return null;
    },
    routes: [
      GoRoute(path: '/', builder: (_, _) => const RolePickerScreen()),
      GoRoute(
        path: '/login/:entry',
        builder: (_, state) => LoginScreen(
          entry: LoginEntry.values.byName(state.pathParameters['entry']!),
        ),
      ),
      // The Islamic companion without an account (B-078).
      GoRoute(path: '/explore', builder: (_, state) => ExploreScreen(open: state.uri.queryParameters['open'])),
      // "Enrol your child or yourself": who is learning, then the sign-up.
      GoRoute(path: '/enrol', builder: (_, _) => const EnrolWhoScreen()),
      GoRoute(path: '/signup', builder: (_, _) => const SignUpScreen()),
      GoRoute(path: donatePath, builder: (_, _) => const DonateScreen()),
      GoRoute(path: resetPasswordPath, builder: (_, _) => const SetNewPasswordScreen()),
      GoRoute(path: secondStepPath, builder: (_, _) => const SecondStepScreen()),
      GoRoute(path: '/signup/reader', builder: (_, _) => const ReaderSignUpScreen()),
      // A reader who is enrolling keeps "Back to reading" on top (B-118).
      GoRoute(
        path: onboardingPath,
        builder: (_, _) => ref.read(sessionProvider)?.role == AppRole.reader
            ? const EnrolFrame(child: OnboardingScreen())
            : const OnboardingScreen(),
      ),
      // ?space=classes|quran|dhikr&tab=<label> opens a space of Home (a
      // notice or push link).
      GoRoute(
          path: AppRole.parent.homePath,
          builder: (_, state) => ParentHomeScreen(space: _q(state, 'space'), tab: _q(state, 'tab'))),
      // A parent's view of one child's learner app (the child is chosen first).
      GoRoute(path: '${AppRole.parent.homePath}/learner', builder: (_, _) => const LearnerHomeScreen(fromParent: true)),
      GoRoute(
          path: AppRole.learner.homePath,
          builder: (_, state) => LearnerHomeScreen(space: _q(state, 'space'), tab: _q(state, 'tab'))),
      GoRoute(path: AppRole.teacher.homePath, builder: (_, _) => const TeacherHomeScreen()),
      GoRoute(path: AppRole.qc.homePath, builder: (_, _) => const QcHomeScreen()),
      GoRoute(path: AppRole.coordinator.homePath, builder: (_, _) => const CoordinatorHomeScreen()),
      GoRoute(path: AppRole.admin.homePath, builder: (_, _) => const AdminHomeScreen()),
      GoRoute(
          path: AppRole.reader.homePath,
          builder: (_, state) => ReaderHomeScreen(space: _q(state, 'space'), tab: _q(state, 'tab'))),
      GoRoute(path: AppRole.scholar.homePath, builder: (_, _) => const ScholarHomeScreen()),
    ],
  );
});

String? _q(GoRouterState state, String key) => state.uri.queryParameters[key];
