import 'package:intl/intl.dart' as intl;
import 'package:material_ui/material_ui.dart';

/// B-109: the app runs in British English (date pickers start on Monday,
/// "22 Dec" order), but keeps 12-hour times ("9:00 PM") like the rest of
/// the app, also in time pickers and `TimeOfDay.format`.
const appLocale = Locale('en', 'GB');

class _RattilMaterialLocalizations extends MaterialLocalizationEnGb {
  _RattilMaterialLocalizations()
      : super(
          fullYearFormat: intl.DateFormat.y('en_GB'),
          compactDateFormat: intl.DateFormat.yMd('en_GB'),
          shortDateFormat: intl.DateFormat.yMMMd('en_GB'),
          mediumDateFormat: intl.DateFormat.MMMEd('en_GB'),
          longDateFormat: intl.DateFormat.yMMMMEEEEd('en_GB'),
          yearMonthFormat: intl.DateFormat.yMMMM('en_GB'),
          shortMonthDayFormat: intl.DateFormat.MMMd('en_GB'),
          decimalFormat: intl.NumberFormat.decimalPattern('en_GB'),
          twoDigitZeroPaddedFormat: intl.NumberFormat('00', 'en_GB'),
        );

  @override
  TimeOfDayFormat get timeOfDayFormatRaw => TimeOfDayFormat.h_colon_mm_space_a;
}

class _RattilMaterialDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  const _RattilMaterialDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'en';

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      // Loads the date data for every locale (needed for the en_GB formats);
      // a SynchronousFuture, so the first frame already has the text.
      GlobalMaterialLocalizations.delegate.load(appLocale).then<MaterialLocalizations>((_) => _RattilMaterialLocalizations());

  @override
  bool shouldReload(_RattilMaterialDelegate old) => false;
}

/// The delegates for MaterialApp: en_GB Material text with 12-hour times,
/// plus the standard widgets and Cupertino ones.
final List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  const _RattilMaterialDelegate(),
  ...GlobalMaterialLocalizations.delegates.where((d) => d.type != MaterialLocalizations),
];
