import 'class_item.dart';

/// Sample data for demo mode (no backend configured).
class SampleData {
  static List<ClassItem> todayClasses() {
    final now = DateTime.now().toUtc();
    DateTime at(int hour, int minute) =>
        DateTime.utc(now.year, now.month, now.day, hour, minute);
    return [
      ClassItem(id: 's1', studentName: 'Aisha', course: 'Noorani Qaida', startsAt: at(16, 0), endsAt: at(16, 30), status: 'scheduled'),
      ClassItem(id: 's2', studentName: 'Yusuf', course: 'Nazra', startsAt: at(16, 45), endsAt: at(17, 15), status: 'scheduled'),
      ClassItem(id: 's3', studentName: 'Maryam', course: 'Tajweed', startsAt: at(17, 30), endsAt: at(18, 15), status: 'scheduled'),
    ];
  }
}
