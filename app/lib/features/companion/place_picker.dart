import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/companion/companion_prefs.dart';
import '../../data/companion/places.dart';
import '../../shared/text_dialog.dart';

/// "Location: London" with Change: choose a city or use the phone's location.
class PlaceBar extends ConsumerWidget {
  const PlaceBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = ref.watch(companionPrefsProvider).place;
    return ListTile(
      dense: true,
      leading: const Icon(Icons.place_outlined),
      title: Text(place.name),
      subtitle: Text('${place.latitude.toStringAsFixed(2)}, ${place.longitude.toStringAsFixed(2)} · stays on this phone'),
      trailing: TextButton(onPressed: () => pickPlace(context, ref), child: const Text('Change')),
    );
  }
}

Future<void> pickPlace(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final choice = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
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
            for (final p in cities) ListTile(title: Text(p.name), subtitle: Text(p.country), onTap: () => Navigator.pop(c, p)),
          ],
        ),
      ),
    ),
  );
  if (choice == null) return;
  Place? place = choice is Place ? choice : null;
  if (choice == 'gps') {
    place = await ref.read(locateProvider)();
    if (place == null) {
      showMessage(messenger, 'Could not get your location. Choose a city instead.');
      return;
    }
  }
  if (place != null) await ref.read(companionPrefsProvider.notifier).setPlace(place);
}
