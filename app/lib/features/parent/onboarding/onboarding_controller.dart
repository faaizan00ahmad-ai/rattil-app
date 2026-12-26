import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config.dart';
import '../../../core/domain.dart';
import '../../../core/session.dart';
import '../../../data/consents_repository.dart';
import 'learner_draft.dart';

/// A home time zone a parent can pick: the place, the region and its zone id.
typedef HomeZone = ({String place, String region, String id});

/// The home time zones of each country (R5-11), the first is the default.
const Map<Country, List<HomeZone>> countryZones = {
  Country.gb: [(place: 'London', region: '', id: 'Europe/London')],
  Country.ie: [(place: 'Dublin', region: '', id: 'Europe/Dublin')],
  Country.us: [
    (place: 'New York', region: 'Eastern', id: 'America/New_York'),
    (place: 'Chicago', region: 'Central', id: 'America/Chicago'),
    (place: 'Denver', region: 'Mountain', id: 'America/Denver'),
    (place: 'Phoenix', region: 'Arizona', id: 'America/Phoenix'),
    (place: 'Los Angeles', region: 'Pacific', id: 'America/Los_Angeles'),
    (place: 'Anchorage', region: 'Alaska', id: 'America/Anchorage'),
    (place: 'Honolulu', region: 'Hawaii', id: 'Pacific/Honolulu'),
  ],
  Country.ca: [
    (place: "St. John's", region: 'Newfoundland', id: 'America/St_Johns'),
    (place: 'Halifax', region: 'Atlantic', id: 'America/Halifax'),
    (place: 'Toronto', region: 'Eastern', id: 'America/Toronto'),
    (place: 'Winnipeg', region: 'Central', id: 'America/Winnipeg'),
    (place: 'Regina', region: 'Saskatchewan', id: 'America/Regina'),
    (place: 'Edmonton', region: 'Mountain', id: 'America/Edmonton'),
    (place: 'Vancouver', region: 'Pacific', id: 'America/Vancouver'),
  ],
};

/// Old zone names some phones still send, and their real names (the same
/// table as the server's private.canonical_tz).
const _oldZoneNames = {
  'US/Eastern': 'America/New_York',
  'US/Central': 'America/Chicago',
  'US/Mountain': 'America/Denver',
  'US/Arizona': 'America/Phoenix',
  'US/Pacific': 'America/Los_Angeles',
  'US/Alaska': 'America/Anchorage',
  'US/Hawaii': 'Pacific/Honolulu',
  'Canada/Newfoundland': 'America/St_Johns',
  'Canada/Atlantic': 'America/Halifax',
  'Canada/Eastern': 'America/Toronto',
  'Canada/Central': 'America/Winnipeg',
  'Canada/Saskatchewan': 'America/Regina',
  'Canada/Mountain': 'America/Edmonton',
  'Canada/Pacific': 'America/Vancouver',
  'GB': 'Europe/London',
  'GB-Eire': 'Europe/London',
  'Eire': 'Europe/Dublin',
  'Europe/Kiev': 'Europe/Kyiv',
};

/// The real name of a zone the phone reports: old names are mapped, others
/// pass through trimmed.
String canonicalZone(String zone) {
  final z = zone.trim();
  return _oldZoneNames[z] ?? z;
}

/// The place name of a zone id: "Los Angeles" for America/Los_Angeles.
String zonePlace(String id) {
  for (final list in countryZones.values) {
    for (final z in list) {
      if (z.id == id) return z.place;
    }
  }
  return id.split('/').last.replaceAll('_', ' ');
}

/// The zone used for [country]: the phone's zone when it is one of the
/// country's, else the country's first.
String zoneFor(Country country, String? phoneZone) {
  final list = countryZones[country]!;
  return list.any((z) => z.id == phoneZone) ? phoneZone! : list.first.id;
}

class OnboardingState {
  const OnboardingState({
    this.step = 0,
    this.country = Country.gb,
    this.phone = '',
    this.timezone = 'Europe/London',
    this.phoneZone,
    this.zonePicked = false,
    this.learners = const [],
    this.acceptedTerms = false,
    this.acceptedRecording = false,
  });

  final int step; // 0 family, 1 learners, 2 review
  final Country country;
  final String phone;
  /// The family's home time zone, sent at submit.
  final String timezone;

  /// The phone's own zone, mapped to its real name; null until known.
  final String? phoneZone;

  /// True once the parent chose the zone with Change.
  final bool zonePicked;
  final List<LearnerDraft> learners;
  final bool acceptedTerms;
  final bool acceptedRecording;

  /// The zone was not the phone's own and the parent has not chosen it.
  bool get zoneNeedsCheck => !zonePicked && timezone != phoneZone;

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
    String? phoneZone,
    bool? zonePicked,
    List<LearnerDraft>? learners,
    bool? acceptedTerms,
    bool? acceptedRecording,
  }) =>
      OnboardingState(
        step: step ?? this.step,
        country: country ?? this.country,
        phone: phone ?? this.phone,
        timezone: timezone ?? this.timezone,
        phoneZone: phoneZone ?? this.phoneZone,
        zonePicked: zonePicked ?? this.zonePicked,
        learners: learners ?? this.learners,
        acceptedTerms: acceptedTerms ?? this.acceptedTerms,
        acceptedRecording: acceptedRecording ?? this.acceptedRecording,
      );
}

class OnboardingController extends Notifier<OnboardingState> {
  @override
  OnboardingState build() => const OnboardingState();

  void setStep(int step) => state = state.copyWith(step: step);
  /// A new country: its zone follows the phone's zone, or is its first.
  void setCountry(Country c) =>
      state = state.copyWith(country: c, timezone: zoneFor(c, state.phoneZone), zonePicked: false);
  void setPhone(String p) => state = state.copyWith(phone: p);

  /// The phone's own zone (old names mapped), which preselects the home zone.
  void setPhoneZone(String raw) {
    final z = canonicalZone(raw);
    state = state.copyWith(phoneZone: z, timezone: zoneFor(state.country, z), zonePicked: false);
  }

  /// The parent chose their home zone with Change.
  void setTimezone(String tz) => state = state.copyWith(timezone: tz, zonePicked: true);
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
