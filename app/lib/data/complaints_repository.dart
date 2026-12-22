import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/roles.dart';
import '../data/sample_data.dart';
import '../core/session.dart';
import 'modules_repository.dart';

/// Who works a complaint at each level.
const complaintLevels = {1: 'QC', 2: 'Coordinator', 3: 'Admin'};

const complaintCategories = {
  'teacher': 'The Teacher',
  'qc': 'The QC',
  'timing': 'Class time or lateness',
  'technical': 'Connection or app',
  'billing': 'Billing',
  'other': 'Something else',
};

const complaintPriorities = {'low': 'Low', 'normal': 'Normal', 'high': 'High', 'urgent': 'Urgent'};

const complaintStatuses = {
  'open': 'New',
  'in_progress': 'In progress',
  'escalated': 'Escalated',
  'resolved': 'Resolved',
  'rejected': 'Closed',
};

class Complaint {
  const Complaint({
    required this.id,
    required this.status,
    required this.createdAt,
    this.studentId,
    this.studentName,
    this.details,
    this.category = 'other',
    this.priority = 'normal',
    this.level = 1,
    this.dueAt,
    this.acknowledgedAt,
    this.resolution,
    this.resolvedAt,
    this.reopenedCount = 0,
  });
  final String id;
  final String status;
  final DateTime createdAt;
  final String? studentId;
  final String? studentName;
  final String? details;
  final String category;
  final String priority;
  final int level;
  final DateTime? dueAt;
  final DateTime? acknowledgedAt;
  final String? resolution;
  final DateTime? resolvedAt;
  final int reopenedCount;

  bool get isClosed => status == 'resolved' || status == 'rejected';
  bool get isOverdue => !isClosed && dueAt != null && dueAt!.isBefore(clock.now());

  /// Whether someone in [role] can act on it (the level it is at, or above).
  bool canAct(AppRole role) {
    final rank = switch (role) { AppRole.qc => 1, AppRole.coordinator => 2, AppRole.admin => 3, _ => 0 };
    return !isClosed && rank >= level && canWrite(role);
  }

  /// Whether someone in [role] may reply or add a note. A QC works only
  /// level-1 complaints that are not about the QC; the office works all.
  bool canWrite(AppRole role) => switch (role) {
        AppRole.coordinator || AppRole.admin => !isClosed,
        AppRole.qc => !isClosed && level == 1 && category != 'qc',
        _ => false,
      };

  /// Whether someone in [role] sees the staff-only notes (as on the server).
  bool showsStaffNotes(AppRole role) => switch (role) {
        AppRole.coordinator || AppRole.admin => true,
        AppRole.qc => level == 1 && category != 'qc',
        _ => false,
      };

  factory Complaint.fromJson(Map<String, dynamic> j) {
    DateTime? t(String k) => j[k] == null ? null : DateTime.parse(j[k] as String);
    return Complaint(
      id: j['id'] as String,
      status: j['status'] as String,
      createdAt: DateTime.parse(j['created_at'] as String),
      studentId: j['student_id'] as String?,
      studentName: j['student_name'] as String?,
      details: j['details'] as String?,
      category: j['category'] as String? ?? 'other',
      priority: j['priority'] as String? ?? 'normal',
      level: (j['level'] as num?)?.toInt() ?? 1,
      dueAt: t('due_at'),
      acknowledgedAt: t('acknowledged_at'),
      resolution: j['resolution'] as String?,
      resolvedAt: t('resolved_at'),
      reopenedCount: (j['reopened_count'] as num?)?.toInt() ?? 0,
    );
  }

  Complaint copyWith({String? status, String? priority, int? level, DateTime? dueAt, DateTime? acknowledgedAt,
          String? resolution, DateTime? resolvedAt, bool clearResolved = false, int? reopenedCount}) =>
      Complaint(
        id: id,
        status: status ?? this.status,
        createdAt: createdAt,
        studentId: studentId,
        studentName: studentName,
        details: details,
        category: category,
        priority: priority ?? this.priority,
        level: level ?? this.level,
        dueAt: dueAt ?? this.dueAt,
        acknowledgedAt: acknowledgedAt ?? this.acknowledgedAt,
        resolution: resolution ?? this.resolution,
        resolvedAt: clearResolved ? null : resolvedAt ?? this.resolvedAt,
        reopenedCount: reopenedCount ?? this.reopenedCount,
      );
}

/// One step on a complaint's timeline. Staff notes are not shown to families.
class ComplaintEvent {
  const ComplaintEvent({required this.action, required this.at, this.note, this.isPublic = true, this.by});
  final String action;
  final DateTime at;
  final String? note;
  final bool isPublic;
  final String? by;
}

const complaintActionLabels = {
  'raised': 'Complaint raised',
  'acknowledged': 'Acknowledged',
  'replied': 'Reply to the family',
  'note': 'Staff note',
  'priority': 'Priority changed',
  'escalated': 'Escalated',
  'auto_escalated': 'Escalated (deadline passed)',
  'resolved': 'Resolved',
  'rejected': 'Closed',
  'reopened': 'Reopened by the family',
};

abstract class ComplaintsRepository {
  Future<List<Complaint>> complaints();
  Future<List<ComplaintEvent>> events(String id);
  Future<void> raise(String studentId, String details, String category);

  /// acknowledge, reply, note, priority, escalate, resolve or reject.
  Future<void> act(String id, String action, {String? note, String? priority});
  Future<void> reopen(String id, String reason);
}

class SupabaseComplaintsRepository implements ComplaintsRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<List<Complaint>> complaints() async {
    final rows = await _db.from('request_inbox').select().eq('type', 'complaint').order('created_at', ascending: false).limit(200);
    return rows.map(Complaint.fromJson).toList();
  }

  @override
  Future<List<ComplaintEvent>> events(String id) async {
    final rows = await _db
        .from('request_events')
        .select('action, note, public, created_at, actor:profiles(full_name)')
        .eq('request_id', id)
        .order('created_at');
    return [
      for (final r in rows)
        ComplaintEvent(
          action: r['action'] as String,
          at: DateTime.parse(r['created_at'] as String),
          note: r['note'] as String?,
          isPublic: r['public'] as bool? ?? true,
          by: (r['actor'] as Map?)?['full_name'] as String?,
        ),
    ];
  }

  @override
  Future<void> raise(String studentId, String details, String category) => _db.rpc('raise_complaint',
      params: {'p_student_id': studentId, 'p_details': details, 'p_category': category});

  @override
  Future<void> act(String id, String action, {String? note, String? priority}) =>
      _db.rpc('request_action', params: {'p_request_id': id, 'p_action': action, 'p_note': note, 'p_priority': priority});

  @override
  Future<void> reopen(String id, String reason) => _db.rpc('reopen_request', params: {'p_request_id': id, 'p_reason': reason});
}

/// Demo complaints, kept for the whole app run so the parent and QC see the
/// same ones.
class DemoComplaintsRepository implements ComplaintsRepository {
  DemoComplaintsRepository(this._role, this._name) {
    if (_items.isEmpty) _seed();
  }
  final AppRole _role;
  final String _name;

  static final _items = <Complaint>[];
  static final _events = <String, List<ComplaintEvent>>{};
  static void resetForTests() {
    _items.clear();
    _events.clear();
  }

  /// Complaints still open (open, in progress or escalated), as the Admin
  /// dashboard counts them.
  static int get openCount {
    if (_items.isEmpty) _seed();
    return _items.where((c) => !c.isClosed).length;
  }

  static const resolveHours = 48;
  static DateTime _due(String priority) => clock.now().add(Duration(
      minutes: (resolveHours * 60 * switch (priority) { 'urgent' => 0.25, 'high' => 0.5, 'low' => 2.0, _ => 1.0 }).round()));

  static void _seed() {
    final now = clock.now();
    _items.addAll([
      Complaint(
        id: 'demo-c1',
        status: 'open',
        createdAt: now.subtract(const Duration(hours: 3)),
        studentId: 'demo-Aisha',
        studentName: 'Aisha',
        details: 'The class started 10 minutes late twice this week.',
        category: 'timing',
        dueAt: now.add(const Duration(hours: 45)),
      ),
      // Ahmed's complaint about the QC goes straight to the Coordinator;
      // Sana (the QC) does not see it.
      Complaint(
        id: 'demo-c3',
        status: 'escalated',
        createdAt: now.subtract(const Duration(hours: 5)),
        studentId: 'demo-Aisha',
        studentName: 'Aisha',
        details: 'The QC started Aisha\'s class late three times this week.',
        category: 'qc',
        level: 2,
        dueAt: now.add(const Duration(hours: 43)),
      ),
      Complaint(
        id: 'demo-c2',
        status: 'escalated',
        createdAt: now.subtract(const Duration(days: 2)),
        studentId: 'demo-Yusuf',
        studentName: 'Yusuf',
        details: 'The sound kept cutting out and the teacher could not hear Yusuf.',
        category: 'technical',
        priority: 'high',
        level: 2,
        dueAt: now.add(const Duration(hours: 20)),
        acknowledgedAt: now.subtract(const Duration(days: 2)),
      ),
    ]);
    _events['demo-c1'] = [
      ComplaintEvent(action: 'raised', at: now.subtract(const Duration(hours: 3)), note: _items[0].details, by: 'Parent'),
    ];
    _events['demo-c3'] = [
      ComplaintEvent(action: 'raised', at: now.subtract(const Duration(hours: 5)), note: _items[1].details, by: 'Parent'),
      ComplaintEvent(action: 'note', at: now.subtract(const Duration(hours: 4)), note: 'Second complaint about the QC this month.', isPublic: false, by: 'Nadia'),
    ];
    _events['demo-c2'] = [
      ComplaintEvent(action: 'raised', at: now.subtract(const Duration(days: 2)), note: _items[2].details, by: 'Parent'),
      ComplaintEvent(action: 'acknowledged', at: now.subtract(const Duration(days: 2)), note: 'We have received your complaint and are looking into it.', by: 'Sana'),
      ComplaintEvent(action: 'note', at: now.subtract(const Duration(hours: 30)), note: 'Teacher\'s headset is faulty. Needs a new one from the office.', isPublic: false, by: 'Sana'),
      ComplaintEvent(action: 'escalated', at: now.subtract(const Duration(hours: 28)), note: 'Needs equipment from the office.', isPublic: false, by: 'Sana'),
      ComplaintEvent(action: 'escalated', at: now.subtract(const Duration(hours: 28)), note: 'Passed to our senior team.', by: 'Sana'),
    ];
  }

  bool get _family => _role == AppRole.parent || _role == AppRole.learner;

  @override
  Future<List<Complaint>> complaints() async => _role == AppRole.coordinator || _role == AppRole.admin
      ? List.of(_items)
      : _items
          // A QC never sees a complaint about the QC (as on the server).
          .where((c) => SampleData.learnerNames.contains(c.studentName) && !(_role == AppRole.qc && c.category == 'qc'))
          .toList();

  @override
  Future<List<ComplaintEvent>> events(String id) async {
    final c = _items.where((x) => x.id == id).firstOrNull;
    if (c == null || (_role == AppRole.qc && c.category == 'qc')) return const [];
    final staffNotes = !_family && c.showsStaffNotes(_role);
    return [for (final e in _events[id] ?? const <ComplaintEvent>[]) if (staffNotes || e.isPublic) e];
  }

  void _log(String id, String action, String? note, {bool isPublic = true}) =>
      (_events[id] ??= []).add(ComplaintEvent(action: action, at: clock.now(), note: note, isPublic: isPublic, by: _name));

  @override
  Future<void> raise(String studentId, String details, String category) async {
    DemoModuleStore.requireCurrent('parent_complaints');
    if (details.trim().isEmpty) throw StateError('Describe the problem');
    final id = 'demo-c${_items.length + 1}-${clock.now().microsecondsSinceEpoch}';
    _items.insert(
        0,
        Complaint(
          id: id,
          status: 'open',
          createdAt: clock.now(),
          studentId: studentId,
          studentName: studentId.replaceFirst('demo-', ''),
          details: details.trim(),
          category: category,
          level: category == 'qc' ? 2 : 1,
          dueAt: _due('normal'),
        ));
    _log(id, 'raised', details.trim());
  }

  @override
  Future<void> act(String id, String action, {String? note, String? priority}) async {
    final i = _items.indexWhere((c) => c.id == id);
    final c = _items[i];
    final text = note?.trim().isEmpty ?? true ? null : note!.trim();
    if (_role == AppRole.qc && !c.canWrite(_role) && !c.isClosed) {
      throw StateError('This complaint is with the ${complaintLevels[c.level < 2 ? 2 : c.level]} now');
    }
    if (c.isClosed) throw StateError('This complaint is closed');
    if (const {'acknowledge', 'resolve', 'reject', 'escalate', 'priority'}.contains(action) && !c.canAct(_role)) {
      throw StateError('This complaint is with the ${complaintLevels[c.level]} now');
    }
    switch (action) {
      case 'acknowledge':
        _items[i] = c.copyWith(status: 'in_progress', acknowledgedAt: clock.now());
        _log(id, 'acknowledged', text ?? 'We have received your complaint and are looking into it.');
      case 'reply':
        if (text == null) throw StateError('Write a reply');
        _items[i] = c.copyWith(status: c.status == 'open' ? 'in_progress' : null, acknowledgedAt: c.acknowledgedAt ?? clock.now());
        _log(id, 'replied', text);
      case 'note':
        if (text == null) throw StateError('Write a note');
        _log(id, 'note', text, isPublic: false);
      case 'priority':
        _items[i] = c.copyWith(priority: priority, dueAt: _due(priority ?? 'normal'));
        _log(id, 'priority', priority, isPublic: false);
      case 'escalate':
        if (text == null) throw StateError('Say why it needs escalating');
        if (c.level >= 3) throw StateError('Already with the Admin');
        _items[i] = c.copyWith(level: c.level + 1, status: 'escalated', dueAt: _due(c.priority));
        _log(id, 'escalated', text, isPublic: false);
        _log(id, 'escalated', 'Passed to our senior team.');
      case 'resolve' || 'reject':
        if (text == null) throw StateError('Write the answer for the family');
        _items[i] = c.copyWith(
            status: action == 'resolve' ? 'resolved' : 'rejected', resolution: text, resolvedAt: clock.now());
        _log(id, action == 'resolve' ? 'resolved' : 'rejected', text);
      default:
        throw StateError('Unknown action $action');
    }
  }

  @override
  Future<void> reopen(String id, String reason) async {
    final i = _items.indexWhere((c) => c.id == id);
    final c = _items[i];
    if (!c.isClosed) throw StateError('This complaint is still open');
    if (reason.trim().isEmpty) throw StateError('Say what is still wrong');
    _items[i] = c.copyWith(
        status: 'escalated', level: c.level < 3 ? c.level + 1 : 3, clearResolved: true, reopenedCount: c.reopenedCount + 1, dueAt: _due(c.priority));
    _log(id, 'reopened', reason.trim());
  }
}

final complaintsRepositoryProvider = Provider<ComplaintsRepository>((ref) {
  final user = ref.watch(sessionProvider);
  if (user == null || user.demo) return DemoComplaintsRepository(user?.role ?? AppRole.parent, user?.name ?? 'You');
  return SupabaseComplaintsRepository();
});

final complaintsProvider = FutureProvider<List<Complaint>>((ref) => ref.watch(complaintsRepositoryProvider).complaints());

final complaintEventsProvider =
    FutureProvider.family<List<ComplaintEvent>, String>((ref, id) => ref.watch(complaintsRepositoryProvider).events(id));
