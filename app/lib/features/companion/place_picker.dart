import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../data/companion/companion_prefs.dart';
import '../../data/companion/places.dart';
import '../../data/companion/prayer_location.dart';
import '../../data/companion/prayer_online.dart';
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
                    Flexible(child: Text(place.name, key: const ValueKey('place-name'), style: text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    if (country.isNotEmpty) Text(', $country', style: text.titleMedium),
                  ],
                ),
                if (!prefs.placeChosen)
                  Text('Set your location', key: const ValueKey('place-not-set'), style: text.bodySmall?.copyWith(color: RattilColors.ink, fontWeight: FontWeight.w600)),
                Text(
                  [
                    if (showSettings) '${s.method.short} method · ${s.asr.short} Asr',
                    // A GPS place with no listed city nearby: where it is.
                    if (!showSettings || place.isGps) '${place.latitude.toStringAsFixed(2)}, ${place.longitude.toStringAsFixed(2)}',
                    if (place.isGps && place.zone.isNotEmpty) place.zone.replaceAll('_', ' '),
                  ].join(' · '),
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

/// Says why the location could not be read, with a button to the settings
/// page that fixes it (location services, or the app's permissions).
void showLocateFailure(ScaffoldMessengerState messenger, LocationService service, LocateFailure failure) {
  final m = locateMessage(failure);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        key: ValueKey('locate-${failure.name}'),
        content: Text(m.text),
        duration: const Duration(seconds: 8),
        action: switch (m.fix) {
          LocateFix.none => null,
          LocateFix.locationSettings => SnackBarAction(label: 'Settings', onPressed: () => service.openLocationSettings().catchError((_) => false)),
          LocateFix.appSettings => SnackBarAction(label: 'App settings', onPressed: () => service.openAppSettings().catchError((_) => false)),
        },
      ),
    );
}

/// Reads the phone's location with a "Finding your location" note, moves
/// there, and says what happened. True when the place was set.
Future<bool> useMyLocation(ScaffoldMessengerState messenger, WidgetRef ref) async {
  final ctrl = ref.read(companionPrefsProvider.notifier);
  final service = ref.read(locationServiceProvider);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(key: ValueKey('locating'), content: Text('Finding your location…'), duration: Duration(seconds: 40)));
  final result = await ctrl.followPhone(ref.read(locateProvider));
  final failure = result.failure;
  if (failure != null) {
    showLocateFailure(messenger, service, failure);
    return false;
  }
  final p = result.place!;
  showMessage(messenger, 'Location set: ${p.name}${countryName(p.country).isEmpty ? '' : ', ${countryName(p.country)}'}.');
  return true;
}

/// Turns Auto on (reading the phone's location now) or off.
Future<void> setAutoLocate(BuildContext context, WidgetRef ref, bool on) async {
  final messenger = ScaffoldMessenger.of(context);
  final ctrl = ref.read(companionPrefsProvider.notifier);
  if (!on) return ctrl.setAutoLocate(false);
  if (await useMyLocation(messenger, ref)) await ctrl.setAutoLocate(true);
}

/// With Auto on, moves to the phone's location once (quietly: if it cannot
/// be read, the last place stays).
Future<void> followPhoneIfAuto(WidgetRef ref) async {
  final prefs = ref.read(companionPrefsProvider);
  if (!prefs.loaded || !prefs.autoLocate) return;
  await ref.read(companionPrefsProvider.notifier).followPhone(ref.read(locateProvider));
}

/// Choose a city (search the on-phone list) or use the phone's location.
Future<void> pickPlace(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final choice = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => const _CitySheet(),
  );
  if (choice == null) return;
  final ctrl = ref.read(companionPrefsProvider.notifier);
  if (choice == 'gps') {
    await useMyLocation(messenger, ref);
    return;
  }
  if (choice is! Place) return;
  if (ref.read(companionPrefsProvider).autoLocate) {
    // Choosing a city by hand turns Auto off, or it would move back.
    await ctrl.setAutoLocate(false);
  }
  await ctrl.setPlace(choice);
}

class _CitySheet extends ConsumerStatefulWidget {
  const _CitySheet();

  @override
  ConsumerState<_CitySheet> createState() => _CitySheetState();
}

class _CitySheetState extends ConsumerState<_CitySheet> {
  String _query = '';
  bool _searching = false;
  String? _onlineNote;

  /// Not in the list: asks aladhan.com where the typed city is (only the
  /// name is sent).
  Future<void> _findOnline(Future<Place?> Function(String) find) async {
    final q = _query.trim();
    setState(() {
      _searching = true;
      _onlineNote = null;
    });
    Place? found;
    try {
      found = await find(q);
    } catch (_) {
      found = null;
    }
    if (!mounted) return;
    if (found != null) {
      Navigator.pop(context, found);
      return;
    }
    setState(() {
      _searching = false;
      _onlineNote = 'Could not find "$q" online. Check the spelling and your internet, or choose a nearby city.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final found = searchCities(_query);
    final find = ref.watch(findPlaceOnlineProvider);
    final online = ref.watch(companionPrefsProvider).onlineTimes && find != null && _query.trim().length >= 2;
    final mq = MediaQuery.of(context);
    // Above the keyboard, the sheet never reaches past the top of the screen,
    // so the search box is never cut off.
    final room = mq.size.height - mq.viewInsets.bottom - mq.padding.top - 48;
    final height = (mq.size.height * 0.75).clamp(160.0, room < 160 ? 160.0 : room);
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
        child: SizedBox(
          height: height,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  key: const ValueKey('city-search'),
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search a city or country'),
                  onChanged: (v) => setState(() {
                    _query = v;
                    _onlineNote = null;
                  }),
                  onSubmitted: (_) {
                    if (found.isEmpty && online && !_searching) unawaited(_findOnline(find));
                  },
                ),
              ),
              Expanded(
                child: ListView(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    ListTile(
                      key: const ValueKey('place-gps'),
                      leading: const Icon(Icons.my_location),
                      title: const Text('Use my location'),
                      subtitle: const Text('Your location is used on this phone to find the Qibla and prayer times.'),
                      onTap: () => Navigator.pop(context, 'gps'),
                    ),
                    for (final p in found)
                      ListTile(
                        key: ValueKey('city-${p.name}'),
                        title: Text(p.name),
                        subtitle: Text(countryName(p.country)),
                        onTap: () => Navigator.pop(context, p),
                      ),
                    if (online)
                      ListTile(
                        key: const ValueKey('city-online'),
                        leading: _searching
                            ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.travel_explore),
                        title: Text('Find "${_query.trim()}" online', maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: const Text('Asks aladhan.com where it is. Only the name is sent.'),
                        onTap: _searching ? null : () => _findOnline(find),
                      ),
                    if (found.isEmpty && !online)
                      const Padding(padding: EdgeInsets.all(24), child: Text('No city found. Use your location, or try a nearby big city.')),
                    if (_onlineNote != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                        child: Text(_onlineNote!, key: const ValueKey('city-online-note'), style: text.bodySmall),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
