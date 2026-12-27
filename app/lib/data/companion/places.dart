import 'dart:math' as math;

import 'prayer.dart';

/// A place for prayer times and the Qibla: a chosen city or the phone's GPS.
/// It stays on the phone.
class Place {
  const Place({required this.name, required this.country, required this.latitude, required this.longitude, this.zone = ''});
  final String name;

  /// ISO country code (GB, IE, US, CA, PK, ...), '' when unknown (GPS).
  final String country;
  final double latitude;
  final double longitude;

  /// The place's time zone ("Europe/London"), '' when unknown. For a GPS
  /// place it is the phone's zone when the place was read.
  final String zone;

  /// From the phone's GPS with no listed city nearby ("My location").
  bool get isGps => country.isEmpty;

  Map<String, Object> toJson() => {'name': name, 'country': country, 'lat': latitude, 'lng': longitude, if (zone.isNotEmpty) 'zone': zone};

  static Place? fromJson(Object? j) {
    if (j is! Map) return null;
    final lat = j['lat'], lng = j['lng'];
    if (lat is! num || lng is! num) return null;
    if (!lat.isFinite || !lng.isFinite || lat.abs() > 90 || lng.abs() > 180) return null;
    return Place(
      name: '${j['name'] ?? 'My location'}',
      country: '${j['country'] ?? ''}',
      latitude: lat.toDouble(),
      longitude: lng.toDouble(),
      zone: '${j['zone'] ?? ''}',
    );
  }

  /// The usual calculation for the country (the person can change it).
  PrayerSettings get defaultSettings => switch (country) {
    'PK' || 'IN' => const PrayerSettings(method: PrayerMethod.karachi, asr: AsrSchool.hanafi),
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
/// coordinates, rounded), with their time zones.
const cities = <Place>[
  Place(name: 'London', country: 'GB', latitude: 51.5074, longitude: -0.1278, zone: 'Europe/London'),
  Place(name: 'Birmingham', country: 'GB', latitude: 52.4862, longitude: -1.8904, zone: 'Europe/London'),
  Place(name: 'Manchester', country: 'GB', latitude: 53.4808, longitude: -2.2426, zone: 'Europe/London'),
  Place(name: 'Bradford', country: 'GB', latitude: 53.7960, longitude: -1.7594, zone: 'Europe/London'),
  Place(name: 'Leeds', country: 'GB', latitude: 53.8008, longitude: -1.5491, zone: 'Europe/London'),
  Place(name: 'Leicester', country: 'GB', latitude: 52.6369, longitude: -1.1398, zone: 'Europe/London'),
  Place(name: 'Luton', country: 'GB', latitude: 51.8787, longitude: -0.4200, zone: 'Europe/London'),
  Place(name: 'Sheffield', country: 'GB', latitude: 53.3811, longitude: -1.4701, zone: 'Europe/London'),
  Place(name: 'Cardiff', country: 'GB', latitude: 51.4816, longitude: -3.1791, zone: 'Europe/London'),
  Place(name: 'Edinburgh', country: 'GB', latitude: 55.9533, longitude: -3.1883, zone: 'Europe/London'),
  Place(name: 'Glasgow', country: 'GB', latitude: 55.8642, longitude: -4.2518, zone: 'Europe/London'),
  Place(name: 'Belfast', country: 'GB', latitude: 54.5973, longitude: -5.9301, zone: 'Europe/London'),
  // R6-4: more towns with large Muslim communities.
  Place(name: 'Liverpool', country: 'GB', latitude: 53.4084, longitude: -2.9916, zone: 'Europe/London'),
  Place(name: 'Nottingham', country: 'GB', latitude: 52.9548, longitude: -1.1581, zone: 'Europe/London'),
  Place(name: 'Coventry', country: 'GB', latitude: 52.4068, longitude: -1.5197, zone: 'Europe/London'),
  Place(name: 'Bristol', country: 'GB', latitude: 51.4545, longitude: -2.5879, zone: 'Europe/London'),
  Place(name: 'Newcastle', country: 'GB', latitude: 54.9783, longitude: -1.6178, zone: 'Europe/London'),
  Place(name: 'Blackburn', country: 'GB', latitude: 53.7480, longitude: -2.4820, zone: 'Europe/London'),
  Place(name: 'Bolton', country: 'GB', latitude: 53.5769, longitude: -2.4282, zone: 'Europe/London'),
  Place(name: 'Oldham', country: 'GB', latitude: 53.5409, longitude: -2.1114, zone: 'Europe/London'),
  Place(name: 'Rochdale', country: 'GB', latitude: 53.6097, longitude: -2.1561, zone: 'Europe/London'),
  Place(name: 'Preston', country: 'GB', latitude: 53.7632, longitude: -2.7031, zone: 'Europe/London'),
  Place(name: 'Burnley', country: 'GB', latitude: 53.7893, longitude: -2.2405, zone: 'Europe/London'),
  Place(name: 'Huddersfield', country: 'GB', latitude: 53.6458, longitude: -1.7850, zone: 'Europe/London'),
  Place(name: 'Dewsbury', country: 'GB', latitude: 53.6910, longitude: -1.6290, zone: 'Europe/London'),
  Place(name: 'Slough', country: 'GB', latitude: 51.5105, longitude: -0.5950, zone: 'Europe/London'),
  Place(name: 'Reading', country: 'GB', latitude: 51.4543, longitude: -0.9781, zone: 'Europe/London'),
  Place(name: 'Peterborough', country: 'GB', latitude: 52.5695, longitude: -0.2405, zone: 'Europe/London'),
  Place(name: 'Derby', country: 'GB', latitude: 52.9225, longitude: -1.4746, zone: 'Europe/London'),
  Place(name: 'Stoke-on-Trent', country: 'GB', latitude: 53.0027, longitude: -2.1794, zone: 'Europe/London'),
  Place(name: 'Wolverhampton', country: 'GB', latitude: 52.5862, longitude: -2.1288, zone: 'Europe/London'),
  Place(name: 'Walsall', country: 'GB', latitude: 52.5862, longitude: -1.9829, zone: 'Europe/London'),
  Place(name: 'Swansea', country: 'GB', latitude: 51.6214, longitude: -3.9436, zone: 'Europe/London'),
  Place(name: 'Dundee', country: 'GB', latitude: 56.4620, longitude: -2.9707, zone: 'Europe/London'),
  Place(name: 'Aberdeen', country: 'GB', latitude: 57.1497, longitude: -2.0943, zone: 'Europe/London'),
  Place(name: 'Dublin', country: 'IE', latitude: 53.3498, longitude: -6.2603, zone: 'Europe/Dublin'),
  Place(name: 'Cork', country: 'IE', latitude: 51.8985, longitude: -8.4756, zone: 'Europe/Dublin'),
  Place(name: 'Galway', country: 'IE', latitude: 53.2707, longitude: -9.0568, zone: 'Europe/Dublin'),
  Place(name: 'Limerick', country: 'IE', latitude: 52.6638, longitude: -8.6267, zone: 'Europe/Dublin'),
  Place(name: 'Waterford', country: 'IE', latitude: 52.2593, longitude: -7.1101, zone: 'Europe/Dublin'),
  Place(name: 'New York', country: 'US', latitude: 40.7128, longitude: -74.0060, zone: 'America/New_York'),
  Place(name: 'Philadelphia', country: 'US', latitude: 39.9526, longitude: -75.1652, zone: 'America/New_York'),
  Place(name: 'Washington', country: 'US', latitude: 38.9072, longitude: -77.0369, zone: 'America/New_York'),
  Place(name: 'Atlanta', country: 'US', latitude: 33.7490, longitude: -84.3880, zone: 'America/New_York'),
  Place(name: 'Detroit', country: 'US', latitude: 42.3314, longitude: -83.0458, zone: 'America/Detroit'),
  Place(name: 'Chicago', country: 'US', latitude: 41.8781, longitude: -87.6298, zone: 'America/Chicago'),
  Place(name: 'Houston', country: 'US', latitude: 29.7604, longitude: -95.3698, zone: 'America/Chicago'),
  Place(name: 'Dallas', country: 'US', latitude: 32.7767, longitude: -96.7970, zone: 'America/Chicago'),
  Place(name: 'Minneapolis', country: 'US', latitude: 44.9778, longitude: -93.2650, zone: 'America/Chicago'),
  Place(name: 'Denver', country: 'US', latitude: 39.7392, longitude: -104.9903, zone: 'America/Denver'),
  Place(name: 'Phoenix', country: 'US', latitude: 33.4484, longitude: -112.0740, zone: 'America/Phoenix'),
  Place(name: 'Los Angeles', country: 'US', latitude: 34.0522, longitude: -118.2437, zone: 'America/Los_Angeles'),
  Place(name: 'San Francisco', country: 'US', latitude: 37.7749, longitude: -122.4194, zone: 'America/Los_Angeles'),
  Place(name: 'Seattle', country: 'US', latitude: 47.6062, longitude: -122.3321, zone: 'America/Los_Angeles'),
  Place(name: 'Boston', country: 'US', latitude: 42.3601, longitude: -71.0589, zone: 'America/New_York'),
  Place(name: 'Paterson', country: 'US', latitude: 40.9168, longitude: -74.1718, zone: 'America/New_York'),
  Place(name: 'Miami', country: 'US', latitude: 25.7617, longitude: -80.1918, zone: 'America/New_York'),
  Place(name: 'Austin', country: 'US', latitude: 30.2672, longitude: -97.7431, zone: 'America/Chicago'),
  Place(name: 'San Diego', country: 'US', latitude: 32.7157, longitude: -117.1611, zone: 'America/Los_Angeles'),
  Place(name: 'Toronto', country: 'CA', latitude: 43.6532, longitude: -79.3832, zone: 'America/Toronto'),
  Place(name: 'Mississauga', country: 'CA', latitude: 43.5890, longitude: -79.6441, zone: 'America/Toronto'),
  Place(name: 'Ottawa', country: 'CA', latitude: 45.4215, longitude: -75.6972, zone: 'America/Toronto'),
  Place(name: 'Montreal', country: 'CA', latitude: 45.5017, longitude: -73.5673, zone: 'America/Toronto'),
  Place(name: 'Winnipeg', country: 'CA', latitude: 49.8951, longitude: -97.1384, zone: 'America/Winnipeg'),
  Place(name: 'Calgary', country: 'CA', latitude: 51.0447, longitude: -114.0719, zone: 'America/Edmonton'),
  Place(name: 'Edmonton', country: 'CA', latitude: 53.5461, longitude: -113.4938, zone: 'America/Edmonton'),
  Place(name: 'Vancouver', country: 'CA', latitude: 49.2827, longitude: -123.1207, zone: 'America/Vancouver'),
  Place(name: 'Brampton', country: 'CA', latitude: 43.7315, longitude: -79.7624, zone: 'America/Toronto'),
  Place(name: 'Hamilton', country: 'CA', latitude: 43.2557, longitude: -79.8711, zone: 'America/Toronto'),
  Place(name: 'Halifax', country: 'CA', latitude: 44.6488, longitude: -63.5752, zone: 'America/Halifax'),
  Place(name: 'Surrey', country: 'CA', latitude: 49.1913, longitude: -122.8490, zone: 'America/Vancouver'),
  Place(name: 'Karachi', country: 'PK', latitude: 24.8607, longitude: 67.0011, zone: 'Asia/Karachi'),
  Place(name: 'Lahore', country: 'PK', latitude: 31.5204, longitude: 74.3587, zone: 'Asia/Karachi'),
  Place(name: 'Islamabad', country: 'PK', latitude: 33.6844, longitude: 73.0479, zone: 'Asia/Karachi'),
  Place(name: 'Rawalpindi', country: 'PK', latitude: 33.5651, longitude: 73.0169, zone: 'Asia/Karachi'),
  Place(name: 'Faisalabad', country: 'PK', latitude: 31.4504, longitude: 73.1350, zone: 'Asia/Karachi'),
  Place(name: 'Multan', country: 'PK', latitude: 30.1575, longitude: 71.5249, zone: 'Asia/Karachi'),
  Place(name: 'Peshawar', country: 'PK', latitude: 34.0151, longitude: 71.5249, zone: 'Asia/Karachi'),
  Place(name: 'Quetta', country: 'PK', latitude: 30.1798, longitude: 66.9750, zone: 'Asia/Karachi'),
  Place(name: 'Gujranwala', country: 'PK', latitude: 32.1877, longitude: 74.1945, zone: 'Asia/Karachi'),
  Place(name: 'Sialkot', country: 'PK', latitude: 32.4945, longitude: 74.5229, zone: 'Asia/Karachi'),
  Place(name: 'Hyderabad (Sindh)', country: 'PK', latitude: 25.3960, longitude: 68.3578, zone: 'Asia/Karachi'),
  Place(name: 'Sargodha', country: 'PK', latitude: 32.0740, longitude: 72.6861, zone: 'Asia/Karachi'),
  Place(name: 'Bahawalpur', country: 'PK', latitude: 29.3956, longitude: 71.6836, zone: 'Asia/Karachi'),
  Place(name: 'Sukkur', country: 'PK', latitude: 27.7052, longitude: 68.8574, zone: 'Asia/Karachi'),
  Place(name: 'Larkana', country: 'PK', latitude: 27.5570, longitude: 68.2264, zone: 'Asia/Karachi'),
  Place(name: 'Abbottabad', country: 'PK', latitude: 34.1688, longitude: 73.2215, zone: 'Asia/Karachi'),
  Place(name: 'Mardan', country: 'PK', latitude: 34.1986, longitude: 72.0404, zone: 'Asia/Karachi'),
  Place(name: 'Gujrat', country: 'PK', latitude: 32.5731, longitude: 74.0789, zone: 'Asia/Karachi'),
  Place(name: 'Jhelum', country: 'PK', latitude: 32.9425, longitude: 73.7257, zone: 'Asia/Karachi'),
  Place(name: 'Sheikhupura', country: 'PK', latitude: 31.7167, longitude: 73.9850, zone: 'Asia/Karachi'),
  Place(name: 'Rahim Yar Khan', country: 'PK', latitude: 28.4202, longitude: 70.2952, zone: 'Asia/Karachi'),
  Place(name: 'Dera Ghazi Khan', country: 'PK', latitude: 30.0459, longitude: 70.6403, zone: 'Asia/Karachi'),
  Place(name: 'Mirpur (AJK)', country: 'PK', latitude: 33.1478, longitude: 73.7517, zone: 'Asia/Karachi'),
  Place(name: 'Muzaffarabad', country: 'PK', latitude: 34.3700, longitude: 73.4711, zone: 'Asia/Karachi'),
  Place(name: 'Gilgit', country: 'PK', latitude: 35.9208, longitude: 74.3089, zone: 'Asia/Karachi'),
  Place(name: 'Delhi', country: 'IN', latitude: 28.6139, longitude: 77.2090, zone: 'Asia/Kolkata'),
  Place(name: 'Mumbai', country: 'IN', latitude: 19.0760, longitude: 72.8777, zone: 'Asia/Kolkata'),
  Place(name: 'Hyderabad', country: 'IN', latitude: 17.3850, longitude: 78.4867, zone: 'Asia/Kolkata'),
  Place(name: 'Bengaluru', country: 'IN', latitude: 12.9716, longitude: 77.5946, zone: 'Asia/Kolkata'),
  Place(name: 'Kolkata', country: 'IN', latitude: 22.5726, longitude: 88.3639, zone: 'Asia/Kolkata'),
  Place(name: 'Dhaka', country: 'BD', latitude: 23.8103, longitude: 90.4125, zone: 'Asia/Dhaka'),
  Place(name: 'Chattogram', country: 'BD', latitude: 22.3569, longitude: 91.7832, zone: 'Asia/Dhaka'),
  Place(name: 'Dubai', country: 'AE', latitude: 25.2048, longitude: 55.2708, zone: 'Asia/Dubai'),
  Place(name: 'Abu Dhabi', country: 'AE', latitude: 24.4539, longitude: 54.3773, zone: 'Asia/Dubai'),
  Place(name: 'Doha', country: 'QA', latitude: 25.2854, longitude: 51.5310, zone: 'Asia/Qatar'),
  Place(name: 'Makkah', country: 'SA', latitude: 21.3891, longitude: 39.8579, zone: 'Asia/Riyadh'),
  Place(name: 'Madinah', country: 'SA', latitude: 24.5247, longitude: 39.5692, zone: 'Asia/Riyadh'),
  Place(name: 'Riyadh', country: 'SA', latitude: 24.7136, longitude: 46.6753, zone: 'Asia/Riyadh'),
  Place(name: 'Jeddah', country: 'SA', latitude: 21.4858, longitude: 39.1925, zone: 'Asia/Riyadh'),
  Place(name: 'Cairo', country: 'EG', latitude: 30.0444, longitude: 31.2357, zone: 'Africa/Cairo'),
  Place(name: 'Istanbul', country: 'TR', latitude: 41.0082, longitude: 28.9784, zone: 'Europe/Istanbul'),
  Place(name: 'Kuala Lumpur', country: 'MY', latitude: 3.1390, longitude: 101.6869, zone: 'Asia/Kuala_Lumpur'),
  Place(name: 'Jakarta', country: 'ID', latitude: -6.2088, longitude: 106.8456, zone: 'Asia/Jakarta'),
  Place(name: 'Lagos', country: 'NG', latitude: 6.5244, longitude: 3.3792, zone: 'Africa/Lagos'),
  Place(name: 'Johannesburg', country: 'ZA', latitude: -26.2041, longitude: 28.0473, zone: 'Africa/Johannesburg'),
  Place(name: 'Paris', country: 'FR', latitude: 48.8566, longitude: 2.3522, zone: 'Europe/Paris'),
  Place(name: 'Berlin', country: 'DE', latitude: 52.5200, longitude: 13.4050, zone: 'Europe/Berlin'),
  Place(name: 'Amsterdam', country: 'NL', latitude: 52.3676, longitude: 4.9041, zone: 'Europe/Amsterdam'),
  Place(name: 'Sydney', country: 'AU', latitude: -33.8688, longitude: 151.2093, zone: 'Australia/Sydney'),
  Place(name: 'Melbourne', country: 'AU', latitude: -37.8136, longitude: 144.9631, zone: 'Australia/Melbourne'),
];

/// Cities whose name or country matches [query] ("lah", "pak", "uk").
List<Place> searchCities(String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return cities;
  return [
    for (final c in cities)
      if (c.name.toLowerCase().contains(q) || countryName(c.country).toLowerCase().contains(q) || c.country.toLowerCase() == q) c,
  ];
}

/// Where the companion starts before the person chooses a place: the first
/// listed city in the phone's time zone (Asia/Karachi gives Karachi,
/// America/Toronto gives Toronto), else London.
Place defaultPlaceForZone(String? zone) {
  if (zone == null || zone.isEmpty) return defaultPlace;
  final z = zone == 'Asia/Calcutta' ? 'Asia/Kolkata' : zone;
  return cities.where((c) => c.zone == z).firstOrNull ?? defaultPlace;
}

/// The phone's position as a place: named after the nearest listed city
/// within 60 km ("Near Leicester"), and given that city's country so the
/// usual calculation for the country applies. Elsewhere "My location", with
/// the general default. [zone] is the phone's time zone.
Place placeFromGps(double latitude, double longitude, {String zone = ''}) {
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
    zone: zone.isNotEmpty ? zone : (near ? best.zone : ''),
  );
}

/// Country names for the place card.
String countryName(String code) => switch (code) {
  'GB' => 'UK',
  'IE' => 'Ireland',
  'US' => 'USA',
  'CA' => 'Canada',
  'PK' => 'Pakistan',
  'IN' => 'India',
  'BD' => 'Bangladesh',
  'AE' => 'UAE',
  'SA' => 'Saudi Arabia',
  'EG' => 'Egypt',
  'QA' => 'Qatar',
  'TR' => 'Turkey',
  'MY' => 'Malaysia',
  'ID' => 'Indonesia',
  'NG' => 'Nigeria',
  'ZA' => 'South Africa',
  'FR' => 'France',
  'DE' => 'Germany',
  'NL' => 'Netherlands',
  'AU' => 'Australia',
  _ => '',
};

double _km(double lat1, double lng1, double lat2, double lng2) {
  double rad(double d) => d * math.pi / 180;
  final dp = rad(lat2 - lat1), dl = rad(lng2 - lng1);
  final a = math.pow(math.sin(dp / 2), 2) + math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dl / 2), 2);
  return 6371.0 * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

/// Where the companion starts before the person chooses: London.
const defaultPlace = Place(name: 'London', country: 'GB', latitude: 51.5074, longitude: -0.1278, zone: 'Europe/London');
