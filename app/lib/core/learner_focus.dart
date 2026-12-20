import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'roles.dart';
import 'session.dart';

/// Which learner the screens are showing, for a parent who opened one child's
/// Learner view. Null shows the whole family.
class LearnerFocus extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(sessionProvider); // reset on sign-in and sign-out
    return null;
  }

  void show(String learnerName) => state = learnerName;
  void clear() => state = null;
}

final learnerFocusProvider = NotifierProvider<LearnerFocus, String?>(LearnerFocus.new);

/// The learner to filter classes and reports by. A learner with their own
/// login is already limited by the server; in demo mode the sample data is
/// filtered here instead.
final focusedLearnerProvider = Provider<String?>((ref) {
  final focus = ref.watch(learnerFocusProvider);
  if (focus != null) return focus;
  final user = ref.watch(sessionProvider);
  return user != null && user.role == AppRole.learner && user.demo ? user.name : null;
});
