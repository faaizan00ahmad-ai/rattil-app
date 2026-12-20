import '../../../core/domain.dart';

/// A learner being added during onboarding, before it is saved.
class LearnerDraft {
  const LearnerDraft({
    this.fullName = '',
    this.category = LearnerCategory.child,
    this.age,
    this.gender = Gender.male,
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
  final Gender gender;
  final Course course;
  final String level;
  final int classMinutes;
  final Gender teacherGender;
  final Gender qcGender;
  final String? preferredSlotId;
  final bool recordingAddon;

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

  /// The JSON shape `submit_onboarding` expects.
  Map<String, Object?> toJson() => {
        'full_name': fullName.trim(),
        'category': category.name,
        'age': age,
        'gender': gender.name,
        'course': course.dbName,
        'level': level,
        'class_minutes': classMinutes,
        'teacher_gender': teacherGender.name,
        'qc_gender': qcGender.name,
        'preferred_slot_id': preferredSlotId,
        'recording_addon': recordingAddon,
      };
}
