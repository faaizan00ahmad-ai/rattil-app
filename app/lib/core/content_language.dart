import 'dart:ui' show PlatformDispatcher;

/// The language Rattil offers religious content in by default (Quran
/// translation now; the Dhikr side can use the same rule). The person can
/// always choose another; once they choose, their choice is kept.
enum ContentLanguage {
  english('en', 'English'),
  urdu('ur', 'Urdu'),
  hindi('hi', 'Hindi');

  const ContentLanguage(this.code, this.label);
  final String code;
  final String label;

  static ContentLanguage? fromCode(String? code) => values.where((l) => l.code == code).firstOrNull;
}

/// Pakistan reads Urdu, India Hindi, everywhere else English.
ContentLanguage contentLanguageFor(String? country) => switch (countryCode(country)) {
      'PK' => ContentLanguage.urdu,
      'IN' => ContentLanguage.hindi,
      _ => ContentLanguage.english,
    };

/// A two-letter country code from a code or an English country name
/// ("pk", "Pakistan", "PK" all give "PK"); null when empty.
String? countryCode(String? country) {
  final c = (country ?? '').trim();
  if (c.isEmpty) return null;
  if (c.length == 2) return c.toUpperCase();
  return switch (c.toLowerCase()) {
    'pakistan' => 'PK',
    'india' => 'IN',
    'united kingdom' || 'uk' || 'great britain' || 'england' || 'scotland' || 'wales' => 'GB',
    'ireland' => 'IE',
    'united states' || 'usa' || 'united states of america' => 'US',
    'canada' => 'CA',
    _ => null,
  };
}

/// The country to go by, in order: the signed-in parent's or learner's
/// profile, then the prayer place, then the phone's region.
String? contentCountry({String? profile, String? place, String? phone}) {
  for (final c in [profile, place, phone]) {
    final code = countryCode(c);
    if (code != null) return code;
  }
  return null;
}

/// The phone's region, e.g. "PK" from ur_PK; null when the phone has none.
String? phoneCountry() => PlatformDispatcher.instance.locale.countryCode;
