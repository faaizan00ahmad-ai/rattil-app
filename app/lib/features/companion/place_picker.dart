import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../data/companion/companion_prefs.dart';
import '../../data/companion/places.dart';
import '../../shared/text_dialog.dart';

/// The place card: "London, UK", how times are worked out there, Change,
/// and Auto (follow the phone's location). The place stays on the phone.
class PlaceCard extends ConsumerWidget {
  const PlaceCard({super.key, this.showSettings = true});

  /// Show "Karachi method · Hanafi Asr" (prayer times) or the coordinates
  /// (Qibla).
  final bool showSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(companionPrefsProvider);
    final place = prefs.place;
    final s = prefs.settings;
    final text = Theme.of(context).textTheme;
    final country = countryName(place.country);
    return Glass(
      key: const ValueKey('place-card'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0x66FFFFFF),
              border: Border.all(color: RattilColors.glassEdge),
            ),
            child: const Icon(Icons.place_outlined, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(child: Text(place.name, style: text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    if (country.isNotEmpty) Text(', $country', style: text.titleMedium),
                  ],
                ),
                Text(
                  showSettings
                      ? '${s.method.short} method · ${s.asr.short} Asr'
                      : '${place.latitude.toStringAsFixed(2)}, ${place.longitude.toStringAsFixed(2)} · stays on this phone',
                  style: text.bodySmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => pickPlace(context, ref),
                  child: const Text('Change'),
                ),
              ],
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Auto', style: text.labelMedium),
              Switch(
                key: const ValueKey('place-auto'),
                value: prefs.autoLocate,
                onChanged: (on) => setAutoLocate(context, ref, on),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Turns Auto on (reading the phone's location now) or off.
Future<void> setAutoLocate(BuildContext context, WidgetRef ref, bool on) async {
  final messenger = ScaffoldMessenger.of(context);
  final ctrl = ref.read(companionPrefsProvider.notifier);
  if (!on) return ctrl.setAutoLocate(false);
  final ok = await ctrl.followPhone(ref.read(locateProvider));
  if (!ok) {
    showMessage(messenger, 'Could not get your location. Allow location for Rattil, or choose a city.');
    return;
  }
  await ctrl.setAutoLocate(true);
}

/// With Auto on, moves to the phone's location once (quietly: if it cannot
/// be read, the last place stays).
Future<void> followPhoneIfAuto(WidgetRef ref) async {
  final prefs = ref.read(companionPrefsProvider);
  if (!prefs.loaded || !prefs.autoLocate) return;
  await ref.read(companionPrefsProvider.notifier).followPhone(ref.read(locateProvider));
}

Future<void> pickPlace(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final choice = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(c).height * 0.7,
        child: ListView(
          children: [
            ListTile(
              leading: const Icon(Icons.my_location),
              title: const Text('Use my location'),
              subtitle: const Text('Your location is used on this phone only'),
              onTap: () => Navigator.pop(c, 'gps'),
            ),
            const Divider(),
            for (final p in cities)
              ListTile(
                title: Text(p.name),
                subtitle: Text(countryName(p.country)),
                onTap: () => Navigator.pop(c, p),
              ),
          ],
        ),
      ),
    ),
  );
  if (choice == null) return;
  Place? place = choice is Place ? choice : null;
  final ctrl = ref.read(companionPrefsProvider.notifier);
  if (choice == 'gps') {
    place = await ref.read(locateProvider)();
    if (place == null) {
      showMessage(messenger, 'Could not get your location. Allow location for Rattil, or choose a city.');
      return;
    }
  } else if (ref.read(companionPrefsProvider).autoLocate) {
    // Choosing a city by hand turns Auto off, or it would move back.
    await ctrl.setAutoLocate(false);
  }
  if (place != null) await ctrl.setPlace(place);
}
