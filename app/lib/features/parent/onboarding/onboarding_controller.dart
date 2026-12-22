import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config.dart';
import '../../../core/domain.dart';
import '../../../core/session.dart';
import '../../../data/consents_repository.dart';
import 'learner_draft.dart';

class OnboardingState {
  const OnboardingState({
    this.step = 0,
    this.country = Country.gb,
    this.phone = '',
    this.timezone = '',
    this.learners = const [],
    this.acceptedTerms = false,
    this.acceptedRecording = false,
  });

  final int step; // 0 family, 1 learners, 2 review
  final Country country;
  final String phone;
  final String timezone;
  final List<LearnerDraft> learners;
  final bool acceptedTerms;
  final bool acceptedRecording;

  bool get anyRecording => learners.any((l) => l.recordingAddon);
  bool get canSubmit => learners.isNotEmpty && acceptedTerms && (!anyRecording || acceptedRecording);

  /// The consents the parent gave (B-010): the terms box is data processing.
  List<String> get consents => [
        if (acceptedTerms) ConsentKind.dataProcessing,
        if (anyRecording && acceptedRecording) ConsentKind.recording,
      ];

  OnboardingState copyWith({
    int? step,
    Country? country,
    String? phone,
    String? timezone,
    List<LearnerDraft>? learners,
    bool? acceptedTerms,
    bool? acceptedRecording,
  }) =>
      OnboardingState(
        step: step ?? this.step,
        country: country ?? this.country,
        phone: phone ?? this.phone,
        timezone: timezone ?? this.timezone,
        learners: learners ?? this.learners,
        acceptedTerms: acceptedTerms ?? this.acceptedTerms,
        acceptedRecording: acceptedRecording ?? this.acceptedRecording,
      );
}

class OnboardingController extends Notifier<OnboardingState> {
  @override
  OnboardingState build() => const OnboardingState();

  void setStep(int step) => state = state.copyWith(step: step);
  void setCountry(Country c) => state = state.copyWith(country: c);
  void setPhone(String p) => state = state.copyWith(phone: p);
  void setTimezone(String tz) => state = state.copyWith(timezone: tz);
  void setAcceptedTerms(bool v) => state = state.copyWith(acceptedTerms: v);
  void setAcceptedRecording(bool v) => state = state.copyWith(acceptedRecording: v);

  void addLearner(LearnerDraft l) => state = state.copyWith(learners: [...state.learners, l]);

  void updateLearner(int index, LearnerDraft l) {
    final list = [...state.learners]..[index] = l;
    state = state.copyWith(learners: list);
  }

  void removeLearner(int index) {
    final list = [...state.learners]..removeAt(index);
    state = state.copyWith(learners: list);
  }

  /// Saves everything in one server call. Throws on failure.
  Future<void> submit() async {
    final user = ref.read(sessionProvider);
    if (user == null) throw StateError('Not signed in');
    if (!user.demo) {
      await Supabase.instance.client.rpc('submit_onboarding', params: {
        'p_country': state.country.code,
        'p_timezone': state.timezone,
        'p_phone': state.phone,
        'p_learners': [for (final l in state.learners) l.toJson()],
        'p_consents': state.consents,
        'p_app_version': AppConfig.appVersion,
      });
    } else {
      // Same rules as the server, and the demo Account shows the consents.
      if (!state.consents.contains(ConsentKind.dataProcessing)) {
        throw StateError('Tick the consent box to agree to the terms and privacy policy');
      }
      DemoConsentStore.giveAtSignUp(user.id, [for (final l in state.learners) l.fullName.trim()],
          recordingFor: {for (final l in state.learners) if (l.recordingAddon) l.fullName.trim()});
    }
    ref.read(sessionProvider.notifier).completeOnboarding();
    ref.invalidateSelf();
  }
}

final onboardingProvider = NotifierProvider<OnboardingController, OnboardingState>(OnboardingController.new);
