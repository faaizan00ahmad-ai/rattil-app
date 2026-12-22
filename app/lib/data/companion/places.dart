import 'dart:math' as math;

import 'prayer.dart';

/// A place for prayer times and the Qibla: a chosen city or the phone's GPS.
/// It stays on the phone.
class Place {
  const Place({required this.name, required this.country, required this.latitude, required this.longitude});
  final String name;

  /// ISO country code (GB, IE, US, CA, PK, ...), '' when unknown (GPS).
  final String country;
  final double latitude;
  final double longitude;

  Map<String, Object> toJson() => {'name': name, 'country': country, 'lat': latitude, 'lng': longitude};

  static Place? fromJson(Object? j) {
    if (j is! Map) return null;
    final lat = j['lat'], lng = j['lng'];
    if (lat is! num || lng is! num) return null;
    return Place(
      name: '${j['name'] ?? 'My location'}',
      country: '${j['country'] ?? ''}',
      latitude: lat.toDouble(),
      longitude: lng.toDouble(),
    );
  }

  /// The usual calculation for the country (the person can change it).
  PrayerSettings get defaultSettings => switch (country) {
    'PK' => const PrayerSettings(method: PrayerMethod.karachi, asr: AsrSchool.hanafi),
    'US' || 'CA' => const PrayerSettings(method: PrayerMethod.isna),
    'SA' => const PrayerSettings(method: PrayerMethod.ummAlQura),
    'EG' => const PrayerSettings(method: PrayerMethod.egyptian),
    _ => const PrayerSettings(method: PrayerMethod.mwl),
  };

  @override
  bool operator ==(Object other) => other is Place && other.name == name && other.latitude == latitude && other.longitude == longitude;
  @override
  int get hashCode => Object.hash(name, latitude, longitude);
}

/// Cities to choose from when the phone's location is not used (city-centre
/// coordinates, rounded).
const cities = <Place>[
  Place(name: 'London', country: 'GB', latitude: 51.5074, longitude: -0.1278),
  Place(name: 'Birmingham', country: 'GB', latitude: 52.4862, longitude: -1.8904),
  Place(name: 'Manchester', country: 'GB', latitude: 53.4808, longitude: -2.2426),
  Place(name: 'Bradford', country: 'GB', latitude: 53.7960, longitude: -1.7594),
  Place(name: 'Leicester', country: 'GB', latitude: 52.6369, longitude: -1.1398),
  Place(name: 'Glasgow', country: 'GB', latitude: 55.8642, longitude: -4.2518),
  Place(name: 'Dublin', country: 'IE', latitude: 53.3498, longitude: -6.2603),
  Place(name: 'Cork', country: 'IE', latitude: 51.8985, longitude: -8.4756),
  Place(name: 'New York', country: 'US', latitude: 40.7128, longitude: -74.0060),
  Place(name: 'Chicago', country: 'US', latitude: 41.8781, longitude: -87.6298),
  Place(name: 'Houston', country: 'US', latitude: 29.7604, longitude: -95.3698),
  Place(name: 'Los Angeles', country: 'US', latitude: 34.0522, longitude: -118.2437),
  Place(name: 'Toronto', country: 'CA', latitude: 43.6532, longitude: -79.3832),
  Place(name: 'Mississauga', country: 'CA', latitude: 43.5890, longitude: -79.6441),
  Place(name: 'Montreal', country: 'CA', latitude: 45.5017, longitude: -73.5673),
  Place(name: 'Calgary', country: 'CA', latitude: 51.0447, longitude: -114.0719),
  Place(name: 'Vancouver', country: 'CA', latitude: 49.2827, longitude: -123.1207),
  Place(name: 'Karachi', country: 'PK', latitude: 24.8607, longitude: 67.0011),
  Place(name: 'Lahore', country: 'PK', latitude: 31.5204, longitude: 74.3587),
  Place(name: 'Islamabad', country: 'PK', latitude: 33.6844, longitude: 73.0479),
  Place(name: 'Makkah', country: 'SA', latitude: 21.3891, longitude: 39.8579),
  Place(name: 'Madinah', country: 'SA', latitude: 24.5247, longitude: 39.5692),
];

/// The phone's position as a place: named after the nearest listed city
/// within 60 km ("Near Leicester"), and given that city's country so the
/// usual calculation for the country applies. Elsewhere "My location", with
/// the general default.
Place placeFromGps(double latitude, double longitude) {
  Place? best;
  var bestKm = double.infinity;
  for (final c in cities) {
    final km = _km(latitude, longitude, c.latitude, c.longitude);
    if (km < bestKm) {
      bestKm = km;
      best = c;
    }
  }
  final near = best != null && bestKm <= 60;
  return Place(
    name: near ? 'Near ${best.name}' : 'My location',
    country: near ? best.country : '',
    latitude: latitude,
    longitude: longitude,
  );
}

/// Country names for the place card.
String countryName(String code) => switch (code) {
  'GB' => 'UK',
  'IE' => 'Ireland',
  'US' => 'USA',
  'CA' => 'Canada',
  'PK' => 'Pakistan',
  'SA' => 'Saudi Arabia',
  'EG' => 'Egypt',
  _ => '',
};

double _km(double lat1, double lng1, double lat2, double lng2) {
  double rad(double d) => d * math.pi / 180;
  final dp = rad(lat2 - lat1), dl = rad(lng2 - lng1);
  final a = math.pow(math.sin(dp / 2), 2) + math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dl / 2), 2);
  return 6371.0 * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

/// Where the companion starts before the person chooses: London.
const defaultPlace = Place(name: 'London', country: 'GB', latitude: 51.5074, longitude: -0.1278);
