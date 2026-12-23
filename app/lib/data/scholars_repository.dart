import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/clock.dart';
import '../core/roles.dart';
import '../core/session.dart';
import 'class_link_repository.dart';
import 'modules_repository.dart';
import 'notifications_repository.dart';
import 'video_repository.dart';

/// Scholars (B-071): "Ask a scholar" (answers, one follow-up, an anonymised
/// Q&A library the Admin approves) and "Book a call with a scholar" (slots
/// from the scholar's weekly times, shown in the caller's own time zone).
/// Calls run on Google Meet or in the app, following the Admin's video
/// switches, like classes.

const scholarTopics = {
  'quran_tajweed': 'Quran and Tajweed',
  'salah': 'Salah',
  'fasting': 'Fasting',
  'zakat': 'Zakat',
  'family': 'Family',
  'other': 'Other',
};

const maxQuestionLength = 2000;

/// Shown under every answer.
const answerDisclaimer = 'General guidance from the scholar, not a formal fatwa. '
    'For a complex personal matter, book a call or speak to a scholar you trust.';

class ScholarSettings {
  const ScholarSettings({
    this.askEnabled = false,
    this.bookEnabled = false,
    this.libraryEnabled = false,
    this.answerDueHours = 72,
    this.cancelHours = 12,
    this.prices = const {},
  });

  final bool askEnabled;
  final bool bookEnabled;
  final bool libraryEnabled;
  final int answerDueHours;

  /// Callers may move or cancel a call up to this many hours before.
  final int cancelHours;

  /// Price per call in cents, per currency. 0 (or missing) is free. Paid
  /// calls are not open yet: while a price is set, booking is refused.
  final Map<String, int> prices;

  bool get any => askEnabled || bookEnabled || libraryEnabled;

  /// For one person: these are the switches for everyone (the modules'
  /// gates), narrowed by the person's ask_scholar, book_scholar and
  /// qa_library modules (B-068).
  ScholarSettings narrow(ModuleAccess m) => copyWith(
        ask: askEnabled && m.on('ask_scholar'),
        book: bookEnabled && m.on('book_scholar'),
        library: libraryEnabled && m.on('qa_library'),
      );
  bool isPaid(String currency) => (prices[currency] ?? 0) > 0;

  ScholarSettings copyWith({bool? ask, bool? book, bool? library, int? dueHours, int? cancelHours, Map<String, int>? prices}) =>
      ScholarSettings(
        askEnabled: ask ?? askEnabled,
        bookEnabled: book ?? bookEnabled,
        libraryEnabled: library ?? libraryEnabled,
        answerDueHours: dueHours ?? answerDueHours,
        cancelHours: cancelHours ?? this.cancelHours,
        prices: prices ?? this.prices,
      );

  /// Same rules as the server's admin_set_scholar_settings; null if fine.
  String? get problem {
    if (answerDueHours < 1 || answerDueHours > 336) return 'Answer within 1 to 336 hours';
    if (cancelHours < 0 || cancelHours > 168) return 'Cancel up to 0 to 168 hours before';
    for (final e in prices.entries) {
      if (!const ['GBP', 'EUR', 'USD', 'CAD'].contains(e.key) || e.value < 0 || e.value > 100000) {
        return 'A call price is from 0 to 1000 in GBP, EUR, USD or CAD';
      }
    }
    return null;
  }

  factory ScholarSettings.fromJson(Map<String, dynamic> j) => ScholarSettings(
        askEnabled: j['ask_enabled'] == true,
        bookEnabled: j['book_enabled'] == true,
        libraryEnabled: j['library_enabled'] == true,
        answerDueHours: (j['answer_due_hours'] as num?)?.toInt() ?? 72,
        cancelHours: (j['cancel_hours'] as num?)?.toInt() ?? 12,
        prices: {
          for (final e in ((j['call_prices'] as Map?) ?? const {}).entries) e.key as String: (e.value as num).toInt(),
        },
      );
}

class Scholar {
  const Scholar({
    required this.id,
    required this.name,
    required this.gender,
    this.languages = const [],
    this.specialities = const [],
    this.bio = '',
    this.timezone = 'Europe/London',
    this.slotMinutes = 30,
    this.isLead = false,
    this.active = true,
  });
  final String id;
  final String name;
  final String gender;
  final List<String> languages;
  final List<String> specialities;
  final String bio;
  final String timezone;
  final int slotMinutes;
  final bool isLead;
  final bool active;

  Scholar copyWith({bool? active, bool? isLead, String? bio, List<String>? languages, List<String>? specialities,
          int? slotMinutes, String? timezone}) =>
      Scholar(
        id: id,
        name: name,
        gender: gender,
        languages: languages ?? this.languages,
        specialities: specialities ?? this.specialities,
        bio: bio ?? this.bio,
        timezone: timezone ?? this.timezone,
        slotMinutes: slotMinutes ?? this.slotMinutes,
        isLead: isLead ?? this.isLead,
        active: active ?? this.active,
      );

  factory Scholar.fromJson(Map<String, dynamic> j) => Scholar(
        id: j['id'] as String,
        name: j['full_name'] as String? ?? '',
        gender: j['gender'] as String? ?? 'male',
        languages: [for (final l in (j['languages'] as List?) ?? const []) l as String],
        specialities: [for (final l in (j['specialities'] as List?) ?? const []) l as String],
        bio: j['bio'] as String? ?? '',
        timezone: j['timezone'] as String? ?? 'Europe/London',
        slotMinutes: (j['slot_minutes'] as num?)?.toInt() ?? 30,
        isLead: j['is_lead'] == true,
        active: j['active'] != false,
      );
}

class ScholarQuestion {
  const ScholarQuestion({
    required this.id,
    required this.category,
    required this.body,
    required this.status,
    required this.createdAt,
    required this.dueAt,
    this.parentId,
    this.askedByMe = false,
    this.askerName,
    this.scholarId,
    this.scholarName,
    this.keepPrivate = false,
    this.preferFemale = false,
    this.allowPublish = false,
    this.publishStatus = 'none',
    this.answer,
    this.answeredAt,
    this.hasFollowUp = false,
    this.askerId,
    this.references = '',
  });
  final String id;
  final String? parentId;
  final String category;
  final String body;
  final String status; // open | assigned | answered
  final bool askedByMe;

  /// Null when the asker kept it private (from scholars).
  final String? askerName;
  final String? scholarId;
  final String? scholarName;
  final bool keepPrivate;
  final bool preferFemale;
  final bool allowPublish;
  final String publishStatus; // none | approved | rejected
  final String? answer;
  final DateTime? answeredAt;
  final DateTime createdAt;
  final DateTime dueAt;
  final bool hasFollowUp;

  /// Demo only: who asked.
  final String? askerId;

  /// The answer's references (Quran, hadith, books), shown under it (B-233).
  final String references;

  bool get answered => status == 'answered';
  bool get isFollowUp => parentId != null;
  bool overdue(DateTime now) => !answered && now.isAfter(dueAt);
  bool get canFollowUp => askedByMe && answered && !isFollowUp && !hasFollowUp;

  String get topicLabel => scholarTopics[category] ?? category;

  ScholarQuestion copyWith({
    String? status,
    String? scholarId,
    String? scholarName,
    String? answer,
    DateTime? answeredAt,
    bool? allowPublish,
    String? publishStatus,
    bool? hasFollowUp,
    bool clearScholar = false,
    String? references,
  }) =>
      ScholarQuestion(
        id: id,
        parentId: parentId,
        category: category,
        body: body,
        status: status ?? this.status,
        askedByMe: askedByMe,
        askerName: askerName,
        scholarId: clearScholar ? null : scholarId ?? this.scholarId,
        scholarName: clearScholar ? null : scholarName ?? this.scholarName,
        keepPrivate: keepPrivate,
        preferFemale: preferFemale,
        allowPublish: allowPublish ?? this.allowPublish,
        publishStatus: publishStatus ?? this.publishStatus,
        answer: answer ?? this.answer,
        answeredAt: answeredAt ?? this.answeredAt,
        createdAt: createdAt,
        dueAt: dueAt,
        hasFollowUp: hasFollowUp ?? this.hasFollowUp,
        askerId: askerId,
        references: references ?? this.references,
      );

  factory ScholarQuestion.fromJson(Map<String, dynamic> j) => ScholarQuestion(
        id: j['id'] as String,
        parentId: j['parent_id'] as String?,
        category: j['category'] as String,
        body: j['body'] as String,
        status: j['status'] as String,
        askedByMe: j['asked_by_me'] == true,
        askerName: j['asker_name'] as String?,
        scholarId: j['scholar_id'] as String?,
        scholarName: j['scholar_name'] as String?,
        keepPrivate: j['keep_private'] == true,
        preferFemale: j['prefer_female'] == true,
        allowPublish: j['allow_publish'] == true,
        publishStatus: j['publish_status'] as String? ?? 'none',
        answer: j['answer'] as String?,
        answeredAt: _ts(j['answered_at']),
        createdAt: _ts(j['created_at'])!,
        dueAt: _ts(j['due_at'])!,
        hasFollowUp: j['has_follow_up'] == true,
        references: j['answer_references'] as String? ?? '',
      );
}

class LibraryEntry {
  const LibraryEntry({required this.id, required this.category, required this.question, required this.answer, required this.approvedAt});
  final String id;
  final String category;
  final String question;
  final String answer;
  final DateTime approvedAt;

  String get topicLabel => scholarTopics[category] ?? category;
}

class CallSlot {
  const CallSlot(this.startsAt, this.endsAt);
  final DateTime startsAt;
  final DateTime endsAt;
}

class ScholarCall {
  const ScholarCall({
    required this.id,
    required this.scholarId,
    required this.scholarName,
    required this.bookerName,
    required this.startsAt,
    required this.endsAt,
    this.studentName,
    this.status = 'booked',
    this.topic = '',
    this.parentPresent = false,
    this.provider = googleMeet,
    this.started = false,
    this.mine = false,
    this.iAmScholar = false,
    this.canChange = false,
    this.cancelReason,
    this.meetOn,
    this.inAppOn,
  });
  final String id;
  final String scholarId;
  final String scholarName;
  final String bookerName;
  final String? studentName;
  final DateTime startsAt;
  final DateTime endsAt;
  final String status; // booked | cancelled
  final String topic;
  final bool parentPresent;
  final String provider;
  final bool started;
  final bool mine;
  final bool iAmScholar;

  /// The caller may still move or cancel it (before the cut-off).
  final bool canChange;
  final String? cancelReason;

  /// The ways this call may run, after the caller's and the scholar's own
  /// video settings (QA-R2-07). Null: not told (use the switches).
  final bool? meetOn;
  final bool? inAppOn;

  bool get cancelled => status == 'cancelled';
  bool get inApp => provider == inAppVideo;
  bool over(DateTime now) => now.isAfter(endsAt);

  /// Who the scholar talks to.
  String get callerLabel => studentName == null ? bookerName : '$bookerName with $studentName';

  factory ScholarCall.fromJson(Map<String, dynamic> j) => ScholarCall(
        id: j['id'] as String,
        scholarId: j['scholar_id'] as String,
        scholarName: j['scholar_name'] as String? ?? '',
        bookerName: j['booker_name'] as String? ?? '',
        studentName: j['student_name'] as String?,
        startsAt: _ts(j['starts_at'])!,
        endsAt: _ts(j['ends_at'])!,
        status: j['status'] as String? ?? 'booked',
        topic: j['topic'] as String? ?? '',
        parentPresent: j['parent_present'] == true,
        provider: j['provider'] as String? ?? googleMeet,
        started: j['started'] == true,
        mine: j['mine'] == true,
        iAmScholar: j['i_am_scholar'] == true,
        canChange: j['can_change'] == true,
        meetOn: j['meet_on'] as bool?,
        inAppOn: j['in_app_on'] as bool?,
        cancelReason: j['cancel_reason'] as String?,
      );
}

/// How to join a call now (like ClassLink for classes).
class CallJoin {
  const CallJoin({required this.provider, required this.role, this.meetUrl, this.canJoin = false, this.started = false});
  final String provider;
  final String role; // scholar | caller | observer
  final String? meetUrl;
  final bool canJoin;
  final bool started;
  bool get isMeet => provider != inAppVideo;
}

/// One weekly window in the scholar's own time zone (1 = Monday).
class AvailabilityWindow {
  const AvailabilityWindow(this.weekday, this.startMinute, this.endMinute);
  final int weekday;
  final int startMinute;
  final int endMinute;

  static String hm(int minutes) => '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';
  static int parse(String s) {
    final p = s.split(':');
    return int.parse(p[0]) * 60 + int.parse(p[1]);
  }

  Map<String, Object> toJson() => {'weekday': weekday, 'start': hm(startMinute), 'end': hm(endMinute)};
}

class CallConcern {
  const CallConcern({required this.id, required this.details, required this.createdAt, this.reporterName, this.scholarName, this.callAt,
      this.handledAt, this.outcome});
  final String id;
  final String? reporterName;
  final String? scholarName;
  final DateTime? callAt;
  final String details;
  final DateTime createdAt;
  final DateTime? handledAt;
  final String? outcome;
}

DateTime? _ts(Object? v) => v == null ? null : DateTime.parse(v as String).toUtc();

/// A booking request from the Book a call screen.
class CallRequest {
  const CallRequest({required this.scholarId, required this.startsAt, this.topic = '', this.studentId, this.parentPresent = false,
      this.adult = false});
  final String scholarId;
  final DateTime startsAt;
  final String topic;

  /// A learner of the parent's family (a call for a child).
  final String? studentId;
  final bool parentPresent;

  /// A reader confirmed they are 18 or over.
  final bool adult;
}

abstract class ScholarsRepository {
  Future<ScholarSettings> settings();
  Future<ScholarSettings> saveSettings(ScholarSettings s);
  Future<List<Scholar>> scholars();

  Future<List<ScholarQuestion>> questions();
  Future<String> ask({required String category, required String body, bool keepPrivate = false, bool preferFemale = false,
      bool allowPublish = false, bool adult = false});
  Future<String> followUp(String questionId, String body);
  Future<void> assign(String questionId, String scholarId);
  Future<void> claim(String questionId);
  /// [references]: optional Quran, hadith or book references (B-233).
  Future<void> answer(String questionId, String body, {String references = ''});
  Future<void> setPublish(String questionId, bool allow);
  Future<void> approvePublish(String questionId, String question, String answer);
  Future<void> rejectPublish(String questionId);
  Future<List<LibraryEntry>> library({String? category, String? search});

  Future<List<CallSlot>> openSlots(String scholarId, DateTime from, DateTime to);
  Future<String> book(CallRequest r);
  Future<List<ScholarCall>> calls(DateTime from, DateTime to);
  Future<void> cancel(String bookingId, String reason);
  Future<void> reschedule(String bookingId, DateTime startsAt);
  Future<String> setCallLink(String bookingId, String url);
  Future<void> startInApp(String bookingId);
  Future<CallJoin> joinInfo(String bookingId);

  /// The scholar's own weekly times and profile.
  Future<List<AvailabilityWindow>> myAvailability();
  Future<void> setAvailability(List<AvailabilityWindow> windows);
  Future<void> saveMyProfile({required String bio, required List<String> languages, required List<String> specialities,
      required int slotMinutes, required String timezone});

  /// Admin: turn a scholar on or off, or make them a lead scholar.
  Future<void> saveScholar(String scholarId, {bool? active, bool? isLead});

  Future<void> reportConcern(String bookingId, String details);
  Future<List<CallConcern>> concerns();
  Future<void> closeConcern(String concernId, String outcome);
}

class SupabaseScholarsRepository implements ScholarsRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<ScholarSettings> settings() async =>
      ScholarSettings.fromJson(Map<String, dynamic>.from(await _db.rpc('scholar_settings') as Map));

  @override
  Future<ScholarSettings> saveSettings(ScholarSettings s) async => ScholarSettings.fromJson(Map<String, dynamic>.from(
        await _db.rpc('admin_set_scholar_settings', params: {
          'p_ask': s.askEnabled,
          'p_book': s.bookEnabled,
          'p_library': s.libraryEnabled,
          'p_due_hours': s.answerDueHours,
          'p_cancel_hours': s.cancelHours,
          'p_prices': s.prices,
        }) as Map,
      ));

  @override
  Future<List<Scholar>> scholars() async => [
        // A guest (no login) browses the active scholars who take calls.
        for (final r in (await _db.rpc(_db.auth.currentUser == null ? 'guest_scholars' : 'list_scholars') as List)
            .cast<Map<String, dynamic>>())
          Scholar.fromJson(r)
      ];

  @override
  Future<List<ScholarQuestion>> questions() async =>
      [for (final r in (await _db.rpc('scholar_questions_list') as List).cast<Map<String, dynamic>>()) ScholarQuestion.fromJson(r)];

  @override
  Future<String> ask({required String category, required String body, bool keepPrivate = false, bool preferFemale = false,
          bool allowPublish = false, bool adult = false}) async =>
      await _db.rpc('ask_scholar', params: {
        'p_category': category,
        'p_body': body,
        'p_keep_private': keepPrivate,
        'p_prefer_female': preferFemale,
        'p_allow_publish': allowPublish,
        'p_adult': adult,
      }) as String;

  @override
  Future<String> followUp(String questionId, String body) async =>
      await _db.rpc('ask_scholar_follow_up', params: {'p_question_id': questionId, 'p_body': body}) as String;

  @override
  Future<void> assign(String questionId, String scholarId) =>
      _db.rpc('assign_scholar_question', params: {'p_question_id': questionId, 'p_scholar_id': scholarId});

  @override
  Future<void> claim(String questionId) => _db.rpc('claim_scholar_question', params: {'p_question_id': questionId});

  @override
  Future<void> answer(String questionId, String body, {String references = ''}) => _db.rpc('answer_scholar_question',
      params: {'p_question_id': questionId, 'p_body': body, 'p_references': references});

  @override
  Future<void> setPublish(String questionId, bool allow) =>
      _db.rpc('set_question_publish', params: {'p_question_id': questionId, 'p_allow': allow});

  @override
  Future<void> approvePublish(String questionId, String question, String answer) => _db.rpc('approve_scholar_publish',
      params: {'p_question_id': questionId, 'p_question': question, 'p_answer': answer});

  @override
  Future<void> rejectPublish(String questionId) => _db.rpc('reject_scholar_publish', params: {'p_question_id': questionId});

  @override
  Future<List<LibraryEntry>> library({String? category, String? search}) async => [
        for (final r in (await _db.rpc('qa_library', params: {'p_category': category, 'p_search': search}) as List)
            .cast<Map<String, dynamic>>())
          LibraryEntry(
            id: r['id'] as String,
            category: r['category'] as String,
            question: r['question'] as String,
            answer: r['answer'] as String,
            approvedAt: _ts(r['approved_at'])!,
          ),
      ];

  @override
  Future<List<CallSlot>> openSlots(String scholarId, DateTime from, DateTime to) async => [
        for (final r in (await _db.rpc(_db.auth.currentUser == null ? 'guest_scholar_slots' : 'scholar_open_slots', params: {
          'p_scholar_id': scholarId,
          'p_from': from.toUtc().toIso8601String(),
          'p_to': to.toUtc().toIso8601String(),
        }) as List)
            .cast<Map<String, dynamic>>())
          CallSlot(_ts(r['starts_at'])!, _ts(r['ends_at'])!),
      ];

  @override
  Future<String> book(CallRequest r) async => await _db.rpc('book_scholar_call', params: {
        'p_scholar_id': r.scholarId,
        'p_starts_at': r.startsAt.toUtc().toIso8601String(),
        'p_topic': r.topic,
        'p_student_id': r.studentId,
        'p_parent_present': r.parentPresent,
        'p_adult': r.adult,
      }) as String;

  @override
  Future<List<ScholarCall>> calls(DateTime from, DateTime to) async => [
        for (final r in (await _db.rpc('scholar_calls_list', params: {
          'p_from': from.toUtc().toIso8601String(),
          'p_to': to.toUtc().toIso8601String(),
        }) as List)
            .cast<Map<String, dynamic>>())
          ScholarCall.fromJson(r),
      ];

  @override
  Future<void> cancel(String bookingId, String reason) =>
      _db.rpc('cancel_scholar_call', params: {'p_booking_id': bookingId, 'p_reason': reason});

  @override
  Future<void> reschedule(String bookingId, DateTime startsAt) =>
      _db.rpc('reschedule_scholar_call', params: {'p_booking_id': bookingId, 'p_starts_at': startsAt.toUtc().toIso8601String()});

  @override
  Future<String> setCallLink(String bookingId, String url) async =>
      await _db.rpc('set_scholar_call_link', params: {'p_booking_id': bookingId, 'p_url': url}) as String;

  @override
  Future<void> startInApp(String bookingId) => _db.rpc('start_scholar_call_in_app', params: {'p_booking_id': bookingId});

  @override
  Future<CallJoin> joinInfo(String bookingId) async {
    final r = ((await _db.rpc('scholar_call_join_info', params: {'p_booking_id': bookingId}) as List).first as Map).cast<String, dynamic>();
    return CallJoin(
      provider: r['provider'] as String? ?? googleMeet,
      role: r['role'] as String,
      meetUrl: r['meet_url'] as String?,
      canJoin: r['can_join'] == true,
      started: r['started'] == true,
    );
  }

  @override
  Future<List<AvailabilityWindow>> myAvailability() async => [
        for (final r in await _db.from('scholar_availability').select('weekday, start_time, end_time').order('weekday').order('start_time'))
          AvailabilityWindow((r['weekday'] as num).toInt(), AvailabilityWindow.parse(r['start_time'] as String),
              AvailabilityWindow.parse(r['end_time'] as String)),
      ];

  @override
  Future<void> setAvailability(List<AvailabilityWindow> windows) =>
      _db.rpc('set_my_scholar_availability', params: {'p_rows': [for (final w in windows) w.toJson()]});

  @override
  Future<void> saveMyProfile({required String bio, required List<String> languages, required List<String> specialities,
          required int slotMinutes, required String timezone}) =>
      _db.rpc('save_my_scholar_profile', params: {
        'p_bio': bio,
        'p_languages': languages,
        'p_specialities': specialities,
        'p_slot_minutes': slotMinutes,
        'p_timezone': timezone,
      });

  @override
  Future<void> saveScholar(String scholarId, {bool? active, bool? isLead}) => _db.rpc('admin_save_scholar',
      params: {'p_user_id': scholarId, 'p_active': active, 'p_is_lead': isLead, 'p_gender': null});

  @override
  Future<void> reportConcern(String bookingId, String details) =>
      _db.rpc('report_scholar_call_concern', params: {'p_booking_id': bookingId, 'p_details': details});

  @override
  Future<List<CallConcern>> concerns() async => [
        for (final r in (await _db.rpc('scholar_call_concerns_list') as List).cast<Map<String, dynamic>>())
          CallConcern(
            id: r['id'] as String,
            reporterName: r['reporter_name'] as String?,
            scholarName: r['scholar_name'] as String?,
            callAt: _ts(r['call_at']),
            details: r['details'] as String,
            createdAt: _ts(r['created_at'])!,
            handledAt: _ts(r['handled_at']),
            outcome: r['outcome'] as String?,
          ),
      ];

  @override
  Future<void> closeConcern(String concernId, String outcome) =>
      _db.rpc('close_scholar_call_concern', params: {'p_concern_id': concernId, 'p_outcome': outcome});
}

// =================================================================== demo

/// Demo mode: the same rules as the server, kept for the whole app run so
/// the reader, the scholar and the Admin see each other's work. Shaykh Hamza
/// is open every day 09:00 to 21:00 (on the phone's clock), 30-minute calls.
class DemoScholarStore {
  static const scholarId = 'demo-scholar';

  static ScholarSettings settings = _seedSettings;
  static const _seedSettings = ScholarSettings(askEnabled: true, bookEnabled: true, libraryEnabled: true);

  static final scholars = <Scholar>[];
  static final availability = <String, List<AvailabilityWindow>>{};
  static final questions = <ScholarQuestion>[];
  static final library = <LibraryEntry>[];

  /// Bookings with who booked them (user id).
  static final calls = <(ScholarCall, String bookerId)>[];
  static final callLinks = <String, String>{};
  static final callProviders = <String, String>{};
  static final concerns = <CallConcern>[];
  static int _next = 1;

  /// Calls already told "No Meet link yet" 24 hours and 1 hour before (B-235).
  static final noLink24h = <String>{};
  static final noLink1h = <String>{};

  /// The demo's stand-in for the server's queue_scholar_missing_link_notices
  /// job: a booked Meet call with no link is flagged to its scholar 24 hours
  /// and 1 hour before. Run whenever calls are listed.
  static void queueMissingLinkNotices() {
    final now = clock.now().toUtc();
    for (final (c, bookerId) in calls) {
      if (c.cancelled || !c.startsAt.isAfter(now) || callLinks.containsKey(c.id)) continue;
      if (DemoScholarsRepository._callVideo(bookerId, c.scholarId).effective(callProviders[c.id]) != googleMeet) continue;
      final hour = !c.startsAt.isAfter(now.add(const Duration(hours: 1)));
      final day = !c.startsAt.isAfter(now.add(const Duration(hours: 24)));
      if (!(hour && !noLink1h.contains(c.id)) && !(day && !noLink24h.contains(c.id))) continue;
      DemoNotificationsRepository.addFor(c.scholarId, kind: 'scholar_call', title: 'No Meet link yet',
          body: 'Your call with ${c.bookerName} on ${_when(c.startsAt)} has no Google Meet link. Open Calls and tap Add link.');
      noLink24h.add(c.id);
      if (hour) noLink1h.add(c.id);
    }
  }

  static String _when(DateTime t) {
    final l = t.toLocal();
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return '${days[l.weekday - 1]} ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  static String nextId(String kind) => 'demo-$kind-${_next++}';

  /// A call marked cancelled.
  static ScholarCall cancelled(ScholarCall x, String? reason) => ScholarCall(
        id: x.id,
        scholarId: x.scholarId,
        scholarName: x.scholarName,
        bookerName: x.bookerName,
        studentName: x.studentName,
        startsAt: x.startsAt,
        endsAt: x.endsAt,
        status: 'cancelled',
        topic: x.topic,
        parentPresent: x.parentPresent,
        cancelReason: reason,
      );

  /// A scholar was switched off (QA-R2-06): unanswered questions go back to
  /// the queue; booked calls are cancelled and the callers and the Admin told.
  static void handBack(String scholarId) {
    var questionsBack = 0, callsOff = 0;
    for (var i = 0; i < questions.length; i++) {
      final q = questions[i];
      if (q.scholarId == scholarId && q.status == 'assigned') {
        questions[i] = q.copyWith(status: 'open', clearScholar: true);
        questionsBack++;
      }
    }
    final now = clock.now().toUtc();
    for (var i = 0; i < calls.length; i++) {
      final (c, bookerId) = calls[i];
      if (c.scholarId != scholarId || c.cancelled || now.isAfter(c.endsAt)) continue;
      calls[i] = (cancelled(c, 'The scholar is no longer available. Please book another time.'), bookerId);
      DemoNotificationsRepository.addFor(bookerId,
          kind: 'scholar_call', title: 'Call cancelled', body: 'Your call was cancelled: the scholar is no longer available. Please book another time.');
      callsOff++;
    }
    if (questionsBack + callsOff > 0) {
      DemoNotificationsRepository.addFor('demo-admin', kind: 'scholar_question', title: 'A scholar was switched off',
          body: '$questionsBack question(s) back in the queue, $callsOff booked call(s) cancelled and the callers told.');
    }
  }

  /// A caller deleted their account (QA-R2-13): their bookings go (the slot
  /// is free again) and the scholar is told about each call still to come.
  static void forgetCaller(String userId) {
    final now = clock.now().toUtc();
    for (final (c, bookerId) in [...calls]) {
      if (bookerId != userId) continue;
      if (!c.cancelled && !now.isAfter(c.endsAt)) {
        DemoNotificationsRepository.addFor(c.scholarId, kind: 'scholar_call', title: 'Call cancelled',
            body: 'The caller deleted their account, so a booked call is cancelled. The time is free again.');
      }
    }
    calls.removeWhere((c) => c.$2 == userId);
    questions.removeWhere((q) => q.askerId == userId);
  }

  static void resetForTests() {
    settings = _seedSettings;
    scholars
      ..clear()
      ..add(const Scholar(
        id: scholarId,
        name: 'Shaykh Hamza',
        gender: 'male',
        languages: ['English', 'Arabic', 'Urdu'],
        specialities: ['Tajweed', 'Salah', 'Family'],
        bio: 'Teaches Tajweed and answers everyday questions on prayer and family life.',
        isLead: true,
      ));
    availability
      ..clear()
      ..[scholarId] = [for (var d = 1; d <= 7; d++) AvailabilityWindow(d, 9 * 60, 21 * 60)];
    final now = clock.now().toUtc();
    questions
      ..clear()
      ..addAll([
        ScholarQuestion(
          id: 'demo-seed-q1',
          askerId: 'demo-parent',
          askerName: 'Ahmed Khan',
          category: 'quran_tajweed',
          body: 'My daughter is learning Noorani Qaida. How long should she practise each day?',
          status: 'answered',
          scholarId: scholarId,
          scholarName: 'Shaykh Hamza',
          allowPublish: true,
          publishStatus: 'approved',
          answer: 'A short, steady practice is best: ten to fifteen minutes every day, ideally soon after her class, '
              'is better than one long session a week.',
          createdAt: now.subtract(const Duration(days: 6)),
          dueAt: now.subtract(const Duration(days: 3)),
          answeredAt: now.subtract(const Duration(days: 5)),
        ),
        ScholarQuestion(
          id: 'demo-seed-q2',
          askerId: 'demo-parent',
          askerName: 'Ahmed Khan',
          category: 'salah',
          body: 'Can I pray in the car when travelling on a long journey?',
          status: 'answered',
          keepPrivate: true,
          scholarId: scholarId,
          scholarName: 'Shaykh Hamza',
          allowPublish: true,
          publishStatus: 'approved',
          answer: 'For obligatory prayers, stop and pray on the ground facing the qiblah when you safely can. '
              'Your local scholar can advise on your exact situation.',
          createdAt: now.subtract(const Duration(days: 4)),
          dueAt: now.subtract(const Duration(days: 1)),
          answeredAt: now.subtract(const Duration(days: 3)),
        ),
      ]);
    library
      ..clear()
      ..addAll([
        for (final q in questions)
          LibraryEntry(id: 'lib-${q.id}', category: q.category, question: q.body, answer: q.answer!, approvedAt: now.subtract(const Duration(days: 2))),
      ]);
    calls.clear();
    callLinks.clear();
    callProviders.clear();
    concerns.clear();
    noLink24h.clear();
    noLink1h.clear();
    _next = 1;
  }
}

class DemoScholarsRepository implements ScholarsRepository {
  DemoScholarsRepository(this.userId, this.userName, this.role) {
    if (DemoScholarStore.scholars.isEmpty) DemoScholarStore.resetForTests();
  }
  final String userId;
  final String userName;
  final AppRole role;

  bool get _isScholar => role == AppRole.scholar;
  bool get _isOffice => role == AppRole.admin || role == AppRole.coordinator;
  bool get _isAdmin => role == AppRole.admin;
  Scholar? get _me => DemoScholarStore.scholars.where((s) => s.id == userId).firstOrNull;

  void _checkUser(bool adult, String what) {
    if (role == AppRole.learner) throw StateError('Learners under 18 can\'t $what directly. Ask your parent to do it.');
    if (role != AppRole.parent && role != AppRole.reader) throw StateError('Only families and readers can $what here');
    if (role == AppRole.reader && !adult) throw StateError('Please confirm you are 18 or over. Under-18s: a parent can $what for you.');
  }

  /// A switched-off scholar sees nothing (QA-R2-06); the open queue needs
  /// "Answer questions" on.
  bool _canSee(ScholarQuestion q) {
    if (q.askerId == userId || _isOffice) return true;
    final me = _me;
    if (me == null || !me.active) return false;
    if (q.scholarId == userId || me.isLead) return true;
    return q.status == 'open' && DemoModuleStore.isOn(userId, 'scholar_questions') && (!q.preferFemale || me.gender == 'female');
  }

  bool get _activeScholar => _me?.active ?? false;

  ScholarQuestion _forMe(ScholarQuestion q) => ScholarQuestion(
        id: q.id,
        parentId: q.parentId,
        category: q.category,
        body: q.body,
        status: q.status,
        askedByMe: q.askerId == userId,
        askerName: q.askerId == userId || _isOffice || !q.keepPrivate ? q.askerName : null,
        scholarId: q.scholarId,
        scholarName: q.scholarName,
        keepPrivate: q.keepPrivate,
        preferFemale: q.preferFemale,
        allowPublish: q.allowPublish,
        publishStatus: q.publishStatus,
        answer: q.answer,
        answeredAt: q.answeredAt,
        createdAt: q.createdAt,
        dueAt: q.dueAt,
        hasFollowUp: DemoScholarStore.questions.any((f) => f.parentId == q.id),
        askerId: q.askerId,
        references: q.references,
      );

  int _index(String questionId) {
    final i = DemoScholarStore.questions.indexWhere((q) => q.id == questionId);
    if (i < 0) throw StateError('No such question');
    return i;
  }

  @override
  Future<ScholarSettings> settings() async => DemoScholarStore.settings;

  @override
  Future<ScholarSettings> saveSettings(ScholarSettings s) async {
    if (!_isAdmin) throw StateError('Only the Admin changes the scholar settings');
    final problem = s.problem;
    if (problem != null) throw StateError(problem);
    return DemoScholarStore.settings = s;
  }

  @override
  Future<List<Scholar>> scholars() async =>
      [for (final s in DemoScholarStore.scholars) if (s.active || _isOffice || s.id == userId) s];

  @override
  Future<List<ScholarQuestion>> questions() async => [
        for (final q in DemoScholarStore.questions.reversed) if (_canSee(q)) _forMe(q),
      ];

  @override
  Future<String> ask({required String category, required String body, bool keepPrivate = false, bool preferFemale = false,
      bool allowPublish = false, bool adult = false}) async {
    if (!DemoScholarStore.settings.askEnabled) throw StateError('Ask a scholar is turned off');
    DemoModuleStore.require(userId, 'ask_scholar');
    _checkUser(adult, 'ask a scholar');
    if (body.trim().isEmpty) throw StateError('Write your question');
    if (body.length > maxQuestionLength) throw StateError('Keep the question under 2000 characters');
    if (!scholarTopics.containsKey(category)) throw StateError('Pick a topic');
    final now = clock.now().toUtc();
    final id = DemoScholarStore.nextId('q');
    DemoScholarStore.questions.add(ScholarQuestion(
      id: id,
      askerId: userId,
      askerName: userName,
      category: category,
      body: body.trim(),
      status: 'open',
      keepPrivate: keepPrivate,
      preferFemale: preferFemale,
      allowPublish: allowPublish,
      createdAt: now,
      dueAt: now.add(Duration(hours: DemoScholarStore.settings.answerDueHours)),
    ));
    DemoNotificationsRepository.addFor(DemoScholarStore.scholarId,
        kind: 'scholar_question', title: 'New question for the scholars', body: 'A new question is waiting in the queue.');
    // B-236: no female scholar to take it: the Admin is told.
    if (preferFemale &&
        !DemoScholarStore.scholars.any((s) => s.active && s.gender == 'female' && DemoModuleStore.isOn(s.id, 'scholar_questions'))) {
      DemoNotificationsRepository.addFor('demo-admin', kind: 'scholar_question', title: 'No female scholar for a question',
          body: 'A question asks for a female scholar, and none is active. Add or turn on a female scholar in Scholars.');
    }
    return id;
  }

  @override
  Future<String> followUp(String questionId, String body) async {
    final q = DemoScholarStore.questions[_index(questionId)];
    if (q.askerId != userId) throw StateError('Not your question');
    if (!DemoScholarStore.settings.askEnabled) throw StateError('Ask a scholar is turned off');
    DemoModuleStore.require(userId, 'ask_scholar');
    if (q.isFollowUp) throw StateError('A follow-up can\'t have its own follow-up. Ask a new question instead.');
    if (!q.answered) throw StateError('Wait for the answer before asking a follow-up');
    if (DemoScholarStore.questions.any((f) => f.parentId == q.id)) throw StateError('You have already asked a follow-up to this question');
    if (body.trim().isEmpty || body.length > maxQuestionLength) throw StateError('Write your follow-up (up to 2000 characters)');
    final now = clock.now().toUtc();
    final id = DemoScholarStore.nextId('q');
    DemoScholarStore.questions.add(ScholarQuestion(
      id: id,
      parentId: q.id,
      askerId: userId,
      askerName: q.askerName,
      category: q.category,
      body: body.trim(),
      status: q.scholarId == null ? 'open' : 'assigned',
      scholarId: q.scholarId,
      scholarName: q.scholarName,
      keepPrivate: q.keepPrivate,
      preferFemale: q.preferFemale,
      createdAt: now,
      dueAt: now.add(Duration(hours: DemoScholarStore.settings.answerDueHours)),
    ));
    if (q.scholarId != null) {
      DemoNotificationsRepository.addFor(q.scholarId!,
          kind: 'scholar_question', title: 'A follow-up question', body: 'Someone you answered asked a follow-up.');
    }
    return id;
  }

  void _checkScholarFor(ScholarQuestion q, String scholarId) {
    final s = DemoScholarStore.scholars.where((x) => x.id == scholarId).firstOrNull;
    if (s == null || !s.active) throw StateError('Pick an active scholar');
    if (!DemoModuleStore.isOn(s.id, 'scholar_questions')) throw StateError('This scholar is not taking questions');
    if (q.preferFemale && s.gender != 'female') throw StateError('The asker asked for a female scholar');
  }

  @override
  Future<void> assign(String questionId, String scholarId) async {
    if (!_isOffice && !(_me?.isLead ?? false)) throw StateError('Only the office or a lead scholar assigns questions');
    final i = _index(questionId);
    final q = DemoScholarStore.questions[i];
    if (q.answered) throw StateError('This question is already answered');
    _checkScholarFor(q, scholarId);
    final s = DemoScholarStore.scholars.firstWhere((x) => x.id == scholarId);
    DemoScholarStore.questions[i] = q.copyWith(status: 'assigned', scholarId: s.id, scholarName: s.name);
  }

  @override
  Future<void> claim(String questionId) async {
    final me = _me;
    if (!_isScholar || me == null || !me.active) throw StateError('Only a scholar takes questions');
    DemoModuleStore.require(userId, 'scholar_questions');
    final i = _index(questionId);
    final q = DemoScholarStore.questions[i];
    if (q.status != 'open') throw StateError('Another scholar has this question');
    _checkScholarFor(q, me.id);
    DemoScholarStore.questions[i] = q.copyWith(status: 'assigned', scholarId: me.id, scholarName: me.name);
  }

  @override
  Future<void> answer(String questionId, String body, {String references = ''}) async {
    final me = _me;
    if (!_isScholar || me == null || !me.active) throw StateError('Only a scholar answers questions');
    DemoModuleStore.require(userId, 'scholar_questions');
    final i = _index(questionId);
    final q = DemoScholarStore.questions[i];
    if (q.answered) throw StateError('This question is already answered');
    if (q.status == 'open') {
      _checkScholarFor(q, me.id);
    } else if (q.scholarId != me.id) {
      throw StateError('This question is given to another scholar');
    }
    if (body.trim().isEmpty || body.length > 4000) throw StateError('Write the answer (up to 4000 characters)');
    if (references.length > 1000) throw StateError('Keep the references under 1000 characters');
    DemoScholarStore.questions[i] = q.copyWith(
        status: 'answered', scholarId: me.id, scholarName: me.name, answer: body.trim(), answeredAt: clock.now().toUtc(),
        references: references.trim());
    if (q.askerId != null) {
      DemoNotificationsRepository.addFor(q.askerId!,
          kind: 'scholar_answer', title: 'Your question has an answer', body: 'A scholar answered your question. Open Scholars to read it.');
    }
  }

  @override
  Future<void> setPublish(String questionId, bool allow) async {
    final i = _index(questionId);
    final q = DemoScholarStore.questions[i];
    if (q.askerId != userId) throw StateError('Not your question');
    DemoScholarStore.questions[i] = q.copyWith(allowPublish: allow, publishStatus: allow ? q.publishStatus : 'none');
    if (!allow) DemoScholarStore.library.removeWhere((l) => l.id == 'lib-$questionId');
  }

  @override
  Future<void> approvePublish(String questionId, String question, String answer) async {
    if (!_isAdmin) throw StateError('Only the Admin publishes to the library');
    final i = _index(questionId);
    final q = DemoScholarStore.questions[i];
    if (!q.answered) throw StateError('Only answered questions can be published');
    if (!q.allowPublish) throw StateError('The asker has not allowed publishing');
    if (question.trim().isEmpty || answer.trim().isEmpty) throw StateError('Write the question and answer as they will appear');
    DemoScholarStore.library
      ..removeWhere((l) => l.id == 'lib-$questionId')
      ..insert(0, LibraryEntry(id: 'lib-$questionId', category: q.category, question: question.trim(), answer: answer.trim(),
          approvedAt: clock.now().toUtc()));
    DemoScholarStore.questions[i] = q.copyWith(publishStatus: 'approved');
  }

  @override
  Future<void> rejectPublish(String questionId) async {
    if (!_isAdmin) throw StateError('Only the Admin publishes to the library');
    final i = _index(questionId);
    DemoScholarStore.questions[i] = DemoScholarStore.questions[i].copyWith(publishStatus: 'rejected');
    DemoScholarStore.library.removeWhere((l) => l.id == 'lib-$questionId');
  }

  @override
  Future<List<LibraryEntry>> library({String? category, String? search}) async {
    if (!_isOffice && (!DemoScholarStore.settings.libraryEnabled || !DemoModuleStore.isOn(userId, 'qa_library'))) return [];
    final s = (search ?? '').trim().toLowerCase();
    return [
      for (final l in DemoScholarStore.library)
        if ((category == null || l.category == category) &&
            (s.isEmpty || l.question.toLowerCase().contains(s) || l.answer.toLowerCase().contains(s)))
          l,
    ];
  }

  // ------------------------------------------------------------ calls

  /// Slots from the weekly times, on the phone's own clock.
  List<CallSlot> _slots(String scholarId, DateTime from, DateTime to) {
    final s = DemoScholarStore.scholars.where((x) => x.id == scholarId && x.active).firstOrNull;
    if (s == null || !DemoModuleStore.isOn(scholarId, 'scholar_calls')) return [];
    final out = <CallSlot>[];
    final first = from.toLocal();
    for (var day = DateTime(first.year, first.month, first.day - 1); day.isBefore(to.toLocal()); day = DateTime(day.year, day.month, day.day + 1)) {
      for (final w in DemoScholarStore.availability[scholarId] ?? const <AvailabilityWindow>[]) {
        if (w.weekday != day.weekday) continue;
        for (var m = w.startMinute; m + s.slotMinutes <= w.endMinute; m += s.slotMinutes) {
          final start = DateTime(day.year, day.month, day.day, m ~/ 60, m % 60).toUtc();
          if (!start.isBefore(from.toUtc()) && start.isBefore(to.toUtc())) {
            out.add(CallSlot(start, start.add(Duration(minutes: s.slotMinutes))));
          }
        }
      }
    }
    return out..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  bool _free(String scholarId, DateTime start, DateTime end, {String? ignore}) => !DemoScholarStore.calls.any((c) =>
      c.$1.scholarId == scholarId && !c.$1.cancelled && c.$1.id != ignore && c.$1.startsAt.isBefore(end) && start.isBefore(c.$1.endsAt));

  @override
  Future<List<CallSlot>> openSlots(String scholarId, DateTime from, DateTime to) async {
    final now = clock.now().toUtc();
    final f = from.toUtc().isBefore(now.add(const Duration(hours: 1))) ? now.add(const Duration(hours: 1)) : from.toUtc();
    final t = to.toUtc().isAfter(now.add(const Duration(days: 29))) ? now.add(const Duration(days: 29)) : to.toUtc();
    return [for (final s in _slots(scholarId, f, t)) if (_free(scholarId, s.startsAt, s.endsAt)) s];
  }

  CallSlot? _slotAt(String scholarId, DateTime start, {String? ignore}) {
    final now = clock.now().toUtc();
    if (start.isBefore(now.add(const Duration(hours: 1))) || !start.isBefore(now.add(const Duration(days: 29)))) return null;
    final slot = _slots(scholarId, start.subtract(const Duration(minutes: 1)), start.add(const Duration(minutes: 1)))
        .where((s) => s.startsAt == start.toUtc())
        .firstOrNull;
    if (slot == null || !_free(scholarId, slot.startsAt, slot.endsAt, ignore: ignore)) return null;
    return slot;
  }

  /// The ways a call may run: the switches, narrowed by the caller's and
  /// the scholar's video modules (as the server's private.call_video_on).
  static VideoOptions _callVideo(String bookerId, String scholarId) => DemoVideoStore.options.narrow(
        meet: DemoModuleStore.isOn(bookerId, 'video_meet') && DemoModuleStore.isOn(scholarId, 'video_meet'),
        inApp: DemoModuleStore.isOn(bookerId, 'video_livekit') && DemoModuleStore.isOn(scholarId, 'video_livekit'),
      );

  ScholarCall _view(ScholarCall c, String bookerId) {
    final now = clock.now().toUtc();
    final video = _callVideo(bookerId, c.scholarId);
    final provider = video.effective(DemoScholarStore.callProviders[c.id]);
    return ScholarCall(
      id: c.id,
      scholarId: c.scholarId,
      scholarName: c.scholarName,
      bookerName: c.bookerName,
      studentName: c.studentName,
      startsAt: c.startsAt,
      endsAt: c.endsAt,
      status: c.status,
      topic: c.topic,
      parentPresent: c.parentPresent,
      provider: provider,
      started: provider == inAppVideo
          ? DemoScholarStore.callProviders[c.id] == inAppVideo
          : DemoScholarStore.callLinks.containsKey(c.id),
      mine: bookerId == userId,
      iAmScholar: c.scholarId == userId,
      canChange: bookerId == userId &&
          !c.cancelled &&
          !now.isAfter(c.startsAt.subtract(Duration(hours: DemoScholarStore.settings.cancelHours))),
      cancelReason: c.cancelReason,
      meetOn: video.meetEnabled,
      inAppOn: video.inAppEnabled,
    );
  }

  (ScholarCall, String) _call(String id) {
    final c = DemoScholarStore.calls.where((x) => x.$1.id == id).firstOrNull;
    if (c == null || !(c.$2 == userId || (c.$1.scholarId == userId && _activeScholar) || _isOffice)) throw StateError('Not your call');
    return c;
  }

  void _replace(String id, ScholarCall Function(ScholarCall) change) {
    final i = DemoScholarStore.calls.indexWhere((x) => x.$1.id == id);
    DemoScholarStore.calls[i] = (change(DemoScholarStore.calls[i].$1), DemoScholarStore.calls[i].$2);
  }

  @override
  Future<String> book(CallRequest r) async {
    if (!DemoScholarStore.settings.bookEnabled) throw StateError('Booking a call with a scholar is turned off');
    DemoModuleStore.require(userId, 'book_scholar');
    _checkUser(r.adult, 'book a call');
    if (r.studentId != null && !r.parentPresent) throw StateError('A parent must be present for the whole call with a child');
    if (DemoScholarStore.settings.isPaid('GBP')) throw StateError('Paid calls are not open yet. Please check again later.');
    final slot = _slotAt(r.scholarId, r.startsAt.toUtc());
    if (slot == null) throw StateError('That time is not free. Pick another time.');
    final s = DemoScholarStore.scholars.firstWhere((x) => x.id == r.scholarId);
    final id = DemoScholarStore.nextId('call');
    DemoScholarStore.calls.add((
      ScholarCall(
        id: id,
        scholarId: s.id,
        scholarName: s.name,
        bookerName: userName,
        studentName: r.studentId == null ? null : _learnerName(r.studentId!),
        startsAt: slot.startsAt,
        endsAt: slot.endsAt,
        topic: r.topic.trim(),
        parentPresent: r.studentId != null && r.parentPresent,
      ),
      userId,
    ));
    DemoNotificationsRepository.addFor(s.id, kind: 'scholar_call', title: 'New call booked', body: '$userName booked a call with you.');
    return id;
  }

  /// Demo learners' ids are `demo-Name`.
  static String _learnerName(String studentId) => studentId.startsWith('demo-') ? studentId.substring(5) : 'your child';

  @override
  Future<List<ScholarCall>> calls(DateTime from, DateTime to) async {
    DemoScholarStore.queueMissingLinkNotices();
    return [
        for (final c in DemoScholarStore.calls)
          if ((c.$2 == userId || (c.$1.scholarId == userId && _activeScholar) || _isOffice) &&
              !c.$1.endsAt.isBefore(from) &&
              c.$1.startsAt.isBefore(to))
            _view(c.$1, c.$2),
      ]..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  @override
  Future<void> cancel(String bookingId, String reason) async {
    final (c, bookerId) = _call(bookingId);
    if (c.cancelled) throw StateError('This call is already cancelled');
    final now = clock.now().toUtc();
    if (now.isAfter(c.endsAt)) throw StateError('This call has ended');
    if (bookerId == userId && c.scholarId != userId && !_isOffice && !_view(c, bookerId).canChange) {
      throw StateError('Calls can be cancelled up to ${DemoScholarStore.settings.cancelHours} hours before. Contact the academy.');
    }
    _replace(bookingId, (x) => DemoScholarStore.cancelled(x, reason.trim().isEmpty ? null : reason.trim()));
    for (final who in {bookerId, c.scholarId}..remove(userId)) {
      DemoNotificationsRepository.addFor(who, kind: 'scholar_call', title: 'Call cancelled', body: 'A call with a scholar was cancelled.');
    }
  }

  @override
  Future<void> reschedule(String bookingId, DateTime startsAt) async {
    final (c, bookerId) = _call(bookingId);
    if (bookerId != userId) throw StateError('Not your call');
    DemoModuleStore.require(userId, 'book_scholar');
    if (!_view(c, bookerId).canChange) {
      throw StateError('Calls can be moved up to ${DemoScholarStore.settings.cancelHours} hours before. Contact the academy.');
    }
    final slot = _slotAt(c.scholarId, startsAt.toUtc(), ignore: c.id);
    if (slot == null) throw StateError('That time is not free. Pick another time.');
    _replace(bookingId, (x) => ScholarCall(
          id: x.id,
          scholarId: x.scholarId,
          scholarName: x.scholarName,
          bookerName: x.bookerName,
          studentName: x.studentName,
          startsAt: slot.startsAt,
          endsAt: slot.endsAt,
          topic: x.topic,
          parentPresent: x.parentPresent,
        ));
    DemoScholarStore.noLink24h.remove(bookingId);
    DemoScholarStore.noLink1h.remove(bookingId);
    DemoNotificationsRepository.addFor(c.scholarId, kind: 'scholar_call', title: 'Call moved', body: '$userName moved their call.');
  }

  void _checkScholarOfCall(ScholarCall c) {
    if (c.scholarId != userId && !_isOffice) throw StateError('Only the call\'s scholar can do this');
    DemoModuleStore.require(userId, 'scholar_calls');
    if (c.cancelled || clock.now().toUtc().isAfter(c.endsAt)) throw StateError('This call is cancelled or over');
  }

  @override
  Future<String> setCallLink(String bookingId, String url) async {
    final (c, bookerId) = _call(bookingId);
    _checkScholarOfCall(c);
    if (!_callVideo(bookerId, c.scholarId).meetEnabled) {
      throw StateError('Google Meet is switched off for this call. Start it in the app instead.');
    }
    final clean = cleanMeetLink(url);
    if (clean == null) throw StateError('Paste a Google Meet link, like https://meet.google.com/abc-defg-hij');
    DemoScholarStore.callLinks[bookingId] = clean;
    DemoScholarStore.callProviders[bookingId] = googleMeet;
    return clean;
  }

  @override
  Future<void> startInApp(String bookingId) async {
    final (c, bookerId) = _call(bookingId);
    _checkScholarOfCall(c);
    if (!_callVideo(bookerId, c.scholarId).inAppEnabled) {
      throw StateError('In-app video is switched off for this call. Use Google Meet instead.');
    }
    if (clock.now().toUtc().isBefore(c.startsAt.subtract(const Duration(minutes: 30)))) {
      throw StateError('The call can be started from 30 minutes before');
    }
    DemoScholarStore.callProviders[bookingId] = inAppVideo;
    DemoNotificationsRepository.addFor(bookerId, kind: 'scholar_call', title: 'Your call has started', body: 'Tap Join call to open it in the app.');
  }

  @override
  Future<CallJoin> joinInfo(String bookingId) async {
    final (c, bookerId) = _call(bookingId);
    final now = clock.now().toUtc();
    final role = c.scholarId == userId ? 'scholar' : (bookerId == userId ? 'caller' : 'observer');
    final v = _view(c, bookerId);
    final open = !c.cancelled && !now.isAfter(c.endsAt);
    final early = !now.isBefore(c.startsAt.subtract(const Duration(minutes: 10)));
    if (v.inApp) return CallJoin(provider: inAppVideo, role: role, canJoin: open && (v.started || early), started: v.started);
    final url = open && (role != 'caller' || early) ? DemoScholarStore.callLinks[bookingId] : null;
    return CallJoin(provider: googleMeet, role: role, meetUrl: url, canJoin: url != null, started: v.started);
  }

  @override
  Future<List<AvailabilityWindow>> myAvailability() async => [...?DemoScholarStore.availability[userId]];

  @override
  Future<void> setAvailability(List<AvailabilityWindow> windows) async {
    if (_me == null) throw StateError('Only a scholar sets call times');
    DemoModuleStore.require(userId, 'scholar_calls');
    for (final w in windows) {
      if (w.weekday < 1 || w.weekday > 7 || w.endMinute <= w.startMinute) throw StateError('Each time needs a day and an end after its start');
    }
    DemoScholarStore.availability[userId] = [...windows];
  }

  @override
  Future<void> saveMyProfile({required String bio, required List<String> languages, required List<String> specialities,
      required int slotMinutes, required String timezone}) async {
    final me = _me;
    if (me == null) throw StateError('Only a scholar has a scholar profile');
    DemoModuleStore.require(userId, 'scholar_calls');
    if (slotMinutes != 15 && slotMinutes != 30) throw StateError('Calls are 15 or 30 minutes');
    if (!timezone.contains('/')) throw StateError('Pick a time zone, like Europe/London or Asia/Karachi');
    final i = DemoScholarStore.scholars.indexOf(me);
    DemoScholarStore.scholars[i] = me.copyWith(
        bio: bio.trim(), languages: languages, specialities: specialities, slotMinutes: slotMinutes, timezone: timezone);
  }

  @override
  Future<void> saveScholar(String scholarId, {bool? active, bool? isLead}) async {
    if (!_isAdmin) throw StateError('Only the Admin manages scholars');
    final i = DemoScholarStore.scholars.indexWhere((s) => s.id == scholarId);
    if (i < 0) throw StateError('No such scholar');
    final was = DemoScholarStore.scholars[i].active;
    DemoScholarStore.scholars[i] = DemoScholarStore.scholars[i].copyWith(active: active, isLead: isLead);
    if (was && active == false) DemoScholarStore.handBack(scholarId);
  }

  @override
  Future<void> reportConcern(String bookingId, String details) async {
    final (c, bookerId) = _call(bookingId);
    if (bookerId != userId && c.scholarId != userId) throw StateError('Not your call');
    if (details.trim().isEmpty || details.length > 2000) throw StateError('Tell us what happened (up to 2000 characters)');
    DemoScholarStore.concerns.insert(0, CallConcern(
      id: DemoScholarStore.nextId('concern'),
      reporterName: userName,
      scholarName: c.scholarName,
      callAt: c.startsAt,
      details: details.trim(),
      createdAt: clock.now().toUtc(),
    ));
    DemoNotificationsRepository.addFor('demo-admin', kind: 'concern', title: 'A concern about a scholar call',
        body: 'Open Scholars, Concerns, to read it.');
  }

  @override
  Future<List<CallConcern>> concerns() async => _isAdmin ? [...DemoScholarStore.concerns] : [];

  @override
  Future<void> closeConcern(String concernId, String outcome) async {
    if (!_isAdmin) throw StateError('Only the Admin handles concerns');
    if (outcome.trim().isEmpty) throw StateError('Write what was done');
    final i = DemoScholarStore.concerns.indexWhere((c) => c.id == concernId);
    final c = DemoScholarStore.concerns[i];
    DemoScholarStore.concerns[i] = CallConcern(
      id: c.id,
      reporterName: c.reporterName,
      scholarName: c.scholarName,
      callAt: c.callAt,
      details: c.details,
      createdAt: c.createdAt,
      handledAt: clock.now().toUtc(),
      outcome: outcome.trim(),
    );
  }
}

final scholarsRepositoryProvider = Provider<ScholarsRepository>((ref) {
  final user = ref.watch(sessionProvider);
  if (user?.demo ?? true) return DemoScholarsRepository(user?.id ?? 'demo', user?.name ?? '', user?.role ?? AppRole.reader);
  return SupabaseScholarsRepository();
});

/// The Admin's switches for everyone (Settings, Scholars; also the modules'
/// switch for everyone).
final scholarSettingsProvider = FutureProvider<ScholarSettings>((ref) => ref.watch(scholarsRepositoryProvider).settings());

/// What the signed-in person may use: the switches for everyone narrowed by
/// their modules. Every asker screen reads this one.
final myScholarSettingsProvider = FutureProvider<ScholarSettings>((ref) async {
  final s = await ref.watch(scholarSettingsProvider.future);
  return s.narrow(await ref.watch(myModulesProvider.future));
});

/// Who may open "Scholars" (ask, book, library): parents and readers, while
/// any part is on for them. Learners don't (the server lets adult learners
/// ask and book; their entry point is not in the app yet).
final scholarsOpenProvider = Provider<bool>((ref) {
  final user = ref.watch(sessionProvider);
  if (user == null || (user.role != AppRole.parent && user.role != AppRole.reader)) return false;
  return ref.watch(myScholarSettingsProvider).value?.any ?? false;
});

/// A guest (no account) may open Scholars from the free side while asking
/// or booking is on for everyone; sign-in comes only at "Send question" or
/// "Book call" (see [ScholarDraft]).
final guestScholarsOpenProvider = Provider<bool>((ref) {
  if (ref.watch(sessionProvider) != null) return false;
  final s = ref.watch(scholarSettingsProvider).value;
  return s != null && (s.askEnabled || s.bookEnabled);
});

/// The Admin's switches as this person may use them: a guest gets the
/// switches for everyone (without the library, which needs an account).
final askerScholarSettingsProvider = Provider<AsyncValue<ScholarSettings>>((ref) {
  if (ref.watch(sessionProvider) != null) return ref.watch(myScholarSettingsProvider);
  return ref.watch(scholarSettingsProvider).whenData((s) => s.copyWith(library: false));
});

/// A guest's question or call, written before signing in. It is kept on
/// the phone (through a failed sign-in and a restart) and sent as soon as
/// the person is signed in, with nothing typed again.
class ScholarDraft {
  const ScholarDraft.question({
    required String this.category,
    required String this.body,
    this.keepPrivate = false,
    this.preferFemale = false,
    this.allowPublish = false,
    this.adult = false,
  })  : scholarId = null,
        scholarName = null,
        startsAt = null,
        slotMinutes = 30,
        topic = '';

  const ScholarDraft.call({
    required String this.scholarId,
    required String this.scholarName,
    required DateTime this.startsAt,
    this.slotMinutes = 30,
    this.topic = '',
    this.adult = false,
  })  : category = null,
        body = null,
        keepPrivate = false,
        preferFemale = false,
        allowPublish = false;

  // A question.
  final String? category;
  final String? body;
  final bool keepPrivate;
  final bool preferFemale;
  final bool allowPublish;

  // A call.
  final String? scholarId;
  final String? scholarName;
  final DateTime? startsAt;
  final int slotMinutes;
  final String topic;

  final bool adult;

  bool get isCall => scholarId != null;

  CallRequest get callRequest => CallRequest(scholarId: scholarId!, startsAt: startsAt!, topic: topic, adult: adult);

  ScholarDraft withTime(DateTime t) => ScholarDraft.call(
      scholarId: scholarId!, scholarName: scholarName!, startsAt: t, slotMinutes: slotMinutes, topic: topic, adult: adult);

  Map<String, Object?> toJson() => isCall
      ? {
          'kind': 'call',
          'scholar_id': scholarId,
          'scholar_name': scholarName,
          'starts_at': startsAt!.toUtc().toIso8601String(),
          'slot_minutes': slotMinutes,
          'topic': topic,
          'adult': adult,
        }
      : {
          'kind': 'question',
          'category': category,
          'body': body,
          'keep_private': keepPrivate,
          'prefer_female': preferFemale,
          'allow_publish': allowPublish,
          'adult': adult,
        };

  static ScholarDraft? fromJson(Map<String, dynamic> m) {
    if (m['kind'] == 'call') {
      return ScholarDraft.call(
        scholarId: m['scholar_id'] as String,
        scholarName: m['scholar_name'] as String? ?? 'the scholar',
        startsAt: DateTime.parse(m['starts_at'] as String).toUtc(),
        slotMinutes: (m['slot_minutes'] as num?)?.toInt() ?? 30,
        topic: m['topic'] as String? ?? '',
        adult: m['adult'] == true,
      );
    }
    if (m['kind'] == 'question') {
      return ScholarDraft.question(
        category: m['category'] as String? ?? 'other',
        body: m['body'] as String? ?? '',
        keepPrivate: m['keep_private'] == true,
        preferFemale: m['prefer_female'] == true,
        allowPublish: m['allow_publish'] == true,
        adult: m['adult'] == true,
      );
    }
    return null;
  }

  static const _key = 'scholars.guest_draft.v1';

  static Future<ScholarDraft?> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      return raw == null ? null : fromJson((jsonDecode(raw) as Map).cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  Future<void> save() async => (await SharedPreferences.getInstance()).setString(_key, jsonEncode(toJson()));

  static Future<void> clear() async => (await SharedPreferences.getInstance()).remove(_key);
}

final scholarsListProvider = FutureProvider<List<Scholar>>((ref) => ref.watch(scholarsRepositoryProvider).scholars());
final scholarQuestionsProvider = FutureProvider<List<ScholarQuestion>>((ref) => ref.watch(scholarsRepositoryProvider).questions());

final scholarLibraryProvider = FutureProvider.family<List<LibraryEntry>, (String?, String)>(
    (ref, q) => ref.watch(scholarsRepositoryProvider).library(category: q.$1, search: q.$2));

/// Calls from a day ago to 4 weeks ahead.
final scholarCallsProvider = FutureProvider<List<ScholarCall>>((ref) {
  final now = clock.now().toUtc();
  return ref.watch(scholarsRepositoryProvider).calls(now.subtract(const Duration(days: 1)), now.add(const Duration(days: 29)));
});

final scholarSlotsProvider = FutureProvider.family<List<CallSlot>, String>((ref, scholarId) {
  final now = clock.now().toUtc();
  return ref.watch(scholarsRepositoryProvider).openSlots(scholarId, now, now.add(const Duration(days: 14)));
});

final myAvailabilityProvider = FutureProvider<List<AvailabilityWindow>>((ref) => ref.watch(scholarsRepositoryProvider).myAvailability());
final scholarConcernsProvider = FutureProvider<List<CallConcern>>((ref) => ref.watch(scholarsRepositoryProvider).concerns());

/// Refreshes everything Scholars shows after a change.
void refreshScholars(WidgetRef ref) {
  ref.invalidate(scholarQuestionsProvider);
  ref.invalidate(scholarCallsProvider);
  ref.invalidate(scholarSlotsProvider);
  ref.invalidate(scholarLibraryProvider);
  ref.invalidate(scholarSettingsProvider);
  ref.invalidate(myModulesProvider);
  ref.invalidate(scholarsListProvider);
  ref.invalidate(scholarConcernsProvider);
  ref.invalidate(myAvailabilityProvider);
  ref.invalidate(notificationsProvider);
}
