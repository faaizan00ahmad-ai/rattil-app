import 'package:clock/clock.dart' as package_clock;

export 'package:clock/clock.dart' show Clock;

package_clock.Clock? _override;

/// The app's time source: use `clock.now()`, never `DateTime.now()`, so tests
/// can run the app at any time of day. It follows `withClock` from
/// `package:clock` unless [debugSetClock] has set a clock for the whole run.
package_clock.Clock get clock => _override ?? package_clock.clock;

/// Sets (or with null, clears) the clock for the whole run. Tests only.
void debugSetClock(package_clock.Clock? value) => _override = value;

/// The clock set by [debugSetClock], if any. Tests only.
package_clock.Clock? get debugClockOverride => _override;
