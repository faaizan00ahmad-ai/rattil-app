/// Shared value types. Names match the Postgres enums in supabase/migrations.
library;

enum LearnerCategory {
  child('Child'),
  adult('Adult');

  const LearnerCategory(this.label);
  final String label;
}

enum Gender {
  male('Male'),
  female('Female');

  const Gender(this.label);
  final String label;
}

enum Course {
  nooraniQaida('noorani_qaida', 'Noorani Qaida'),
  nazra('nazra', 'Nazra (reading)'),
  tajweed('tajweed', 'Tajweed'),
  hifz('hifz', 'Hifz (memorising)'),
  islamicStudies('islamic_studies', 'Islamic Studies');

  const Course(this.dbName, this.label);
  final String dbName;
  final String label;
}

enum Country {
  gb('GB', 'United Kingdom', 'GBP'),
  ie('IE', 'Ireland', 'EUR'),
  us('US', 'United States', 'USD'),
  ca('CA', 'Canada', 'CAD');

  const Country(this.code, this.label, this.currency);
  final String code;
  final String label;
  final String currency;
}

const learnerLevels = ['Complete beginner', 'Knows some letters', 'Reads slowly', 'Reads fluently'];

/// Label for a course stored by its database name; passes other text through.
String courseLabel(String value) {
  for (final c in Course.values) {
    if (c.dbName == value) return c.label;
  }
  return value;
}

/// One parent account holds up to this many learners (server: max_learners_per_family).
const maxLearnersPerFamily = 5;
