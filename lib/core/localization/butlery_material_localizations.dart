// lib/core/localization/butlery_material_localizations.dart
//
// Flutter's Swedish words for a section that folds are wrong: the screen
// reader says "Komprimerades" (compressed) for a closed one. This replaces
// them for every ExpansionTile and expansion panel at once. English is right
// as Flutter has it.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

class ButleryMaterialLocalizationsSv extends MaterialLocalizationSv {
  const ButleryMaterialLocalizationsSv({
    required super.fullYearFormat,
    required super.compactDateFormat,
    required super.shortDateFormat,
    required super.mediumDateFormat,
    required super.longDateFormat,
    required super.yearMonthFormat,
    required super.shortMonthDayFormat,
    required super.decimalFormat,
    required super.twoDigitZeroPaddedFormat,
  });

  /// Goes before [GlobalMaterialLocalizations.delegate], which then answers
  /// every other language.
  static const LocalizationsDelegate<MaterialLocalizations> delegate =
      _Delegate();

  // Flutter names these two the other way round: "collapsedHint" is what is
  // said about an open section, "expandedHint" about a closed one.
  @override
  String get collapsedHint => 'Utfälld';

  @override
  String get expandedHint => 'Ihopfälld';

  @override
  String get collapsedIconTapHint => 'Fäll ut';

  @override
  String get expandedIconTapHint => 'Fäll ihop';

  @override
  String get expansionTileCollapsedHint => 'dubbeltryck för att fälla ut';

  @override
  String get expansionTileCollapsedTapHint => 'Fäll ut för mer information';

  @override
  String get expansionTileExpandedHint => 'dubbeltryck för att fälla ihop';

  @override
  String get expansionTileExpandedTapHint => 'Fäll ihop';
}

class _Delegate extends LocalizationsDelegate<MaterialLocalizations> {
  const _Delegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'sv';

  @override
  Future<MaterialLocalizations> load(Locale locale) async {
    // Loads the date symbols the formats below need.
    await GlobalMaterialLocalizations.delegate.load(locale);
    return ButleryMaterialLocalizationsSv(
      fullYearFormat: intl.DateFormat.y('sv'),
      compactDateFormat: intl.DateFormat.yMd('sv'),
      shortDateFormat: intl.DateFormat.yMMMd('sv'),
      mediumDateFormat: intl.DateFormat.MMMEd('sv'),
      longDateFormat: intl.DateFormat.yMMMMEEEEd('sv'),
      yearMonthFormat: intl.DateFormat.yMMMM('sv'),
      shortMonthDayFormat: intl.DateFormat.MMMd('sv'),
      decimalFormat: intl.NumberFormat.decimalPattern('sv'),
      twoDigitZeroPaddedFormat: intl.NumberFormat('00', 'sv'),
    );
  }

  @override
  bool shouldReload(_Delegate old) => false;
}
