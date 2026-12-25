import 'package:material_ui/material_ui.dart';

import '../reader/quran_screens.dart';

/// Where everything in the companion comes from, and its licence.
class AboutContentScreen extends StatelessWidget {
  const AboutContentScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget item(String title, String body) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: text.titleMedium),
          Text(body),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('About the content')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          item(
            'Quran, recitations and Adhkar',
            'Tanzil Quran Text (CC BY 3.0, used verbatim), quran-meta surah names (MIT), Amiri Quran font (OFL 1.1), '
                'Morning and Evening Adhkar DB (MIT). Full notices on "About the text".',
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AboutTextScreen())),
              child: const Text('About the text'),
            ),
          ),
          item('Prayer times', 'Calculated on this phone with the adhan library (MIT licence, Copyright 2020 Riajul Islam).'),
          item(
            'Qibla',
            'Great-circle direction to the Kaaba, worked out on this phone. Compass correction uses the '
                'World Magnetic Model 2025 (NOAA NCEI and the British Geological Survey), bundled in the geomag library (MIT licence).',
          ),
          item(
            'Hijri calendar',
            'Umm al-Qura calendar from the hijri library (BSD 2-clause licence, Copyright 2018 Ahmed Aljoaid), '
                'with the academy\'s moon-sighting correction.',
          ),
          item('Zakat calculator', 'Arithmetic only, with gold and silver prices set by the academy.'),
          item(
            'Translations, 99 Names and Hadith',
            'Not included yet: added only from a licensed source, checked by a qualified teacher.',
          ),
          item('Your location', 'Used only on this phone, for prayer times and the Qibla. Never sent to Rattil.'),
        ],
      ),
    );
  }
}
