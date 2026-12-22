import '../../../core/domain.dart';

/// A learner being added during onboarding, before it is saved.
///
/// [gender] starts empty: the parent must choose it (B-011). The Teacher and
/// QC gender start as male (no extra cost), except for girls aged 10+ and
/// women, where the parent must choose and a female team is recommended
/// (Decision D1): see [femaleTeamRecommended].
class LearnerDraft {
  const LearnerDraft({
    this.fullName = '',
    this.category = LearnerCategory.child,
    this.age,
    this.gender,
    this.course = Course.nooraniQaida,
    this.level = 'Complete beginner',
    this.classMinutes = 30,
    this.teacherGender = Gender.male,
    this.qcGender = Gender.male,
    this.preferredSlotId,
    this.recordingAddon = false,
  });

  final String fullName;
  final LearnerCategory category;
  final int? age;
  final Gender? gender;
  final Course course;
  final String level;
  final int classMinutes;
  final Gender? teacherGender;
  final Gender? qcGender;
  final String? preferredSlotId;
  final bool recordingAddon;

  /// Girls aged 10 and over, and women: no team preselected, female
  /// recommended (D1).
  bool get recommendsFemaleTeam => femaleTeamRecommended(gender: gender, category: category, age: age);

  /// The form can be saved: the learner's gender and the team are chosen.
  bool get choicesComplete => gender != null && teacherGender != null && qcGender != null;

  LearnerDraft copyWith({
    String? fullName,
    LearnerCategory? category,
    int? age,
    Gender? gender,
    Course? course,
    String? level,
    int? classMinutes,
    Gender? teacherGender,
    Gender? qcGender,
    String? preferredSlotId,
    bool? recordingAddon,
  }) =>
      LearnerDraft(
        fullName: fullName ?? this.fullName,
        category: category ?? this.category,
        age: age ?? this.age,
        gender: gender ?? this.gender,
        course: course ?? this.course,
        level: level ?? this.level,
        classMinutes: classMinutes ?? this.classMinutes,
        teacherGender: teacherGender ?? this.teacherGender,
        qcGender: qcGender ?? this.qcGender,
        preferredSlotId: preferredSlotId ?? this.preferredSlotId,
        recordingAddon: recordingAddon ?? this.recordingAddon,
      );

  /// The same learner with the Teacher and QC gender set as given (null:
  /// not chosen yet).
  LearnerDraft withTeam(Gender? teacher, Gender? qc) => LearnerDraft(
        fullName: fullName,
        category: category,
        age: age,
        gender: gender,
        course: course,
        level: level,
        classMinutes: classMinutes,
        teacherGender: teacher,
        qcGender: qc,
        preferredSlotId: preferredSlotId,
        recordingAddon: recordingAddon,
      );

  /// The JSON shape `submit_onboarding` expects.
  Map<String, Object?> toJson() => {
        'full_name': fullName.trim(),
        'category': category.name,
        'age': age,
        'gender': gender?.name,
        'course': course.dbName,
        'level': level,
        'class_minutes': classMinutes,
        'teacher_gender': teacherGender?.name,
        'qc_gender': qcGender?.name,
        'preferred_slot_id': preferredSlotId,
        'recording_addon': recordingAddon,
      };
}

/// D1: a female learner who is an adult, or a child aged 10 or over.
bool femaleTeamRecommended({required Gender? gender, required LearnerCategory category, required int? age}) =>
    gender == Gender.female && (category == LearnerCategory.adult || (age ?? 0) >= 10);
