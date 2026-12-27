import 'package:butlery/models/tagging/ingredient_data.dart';

/// "9 torkade lasagneplattor" is read as the ready-made lasagne, which holds
/// meat. A row that names dried sheets and nothing else is no meat (BUT-2743,
/// Malin 2026-12-27).
///
/// Only the meat goes. That such a row still warns for milk is part of the
/// decision, so the match is kept rather than swapped for the sheets.
abstract final class DriedLasagneSheets {
  static const _readyMade = 'lasagne-ready';

  static final _sheets = RegExp(
    r'(?<![a-zåäö])lasagn[ea][ -]?(?:platt(?:a|an|or|orna)|ark(?:en)?|'
    r'sheets?|noodles?)(?![a-zåäö])',
  );

  static const _dried = {
    'torkad', 'torkade', 'torr', 'torra', 'dried', 'dry', //
  };

  static const _besides = {
    'ca', 'cirka', 'ungefär', 'about', 'st', 'stycken', 'g', 'gr', 'gram', //
    'hg', 'kg', 'oz', 'ounce', 'ounces', 'lb', 'lbs', 'pound', 'pounds',
    'paket', 'pkt', 'förp', 'förpackning', 'förpackningar', 'pack', 'package',
    'packages', 'packet', 'box', 'pieces', 'of', 'en', 'ett', 'a', 'gärna',
    'ekologisk', 'ekologiska', 'eko', 'organic', 'grön', 'gröna', 'green',
    'glutenfri', 'glutenfria', 'gluten', 'free', 'okokt', 'okokta',
    'uncooked', 'förkokt', 'förkokta', 'no', 'boil', 'oven', 'ready', 'tunn',
    'tunna', 'thin', 'stor', 'stora', 'large',
  };

  static final _notALetter = RegExp('[^a-zåäöéü]+');

  /// [hit] without its meat when [line] names dried lasagne sheets only.
  static IngredientData mark(String line, IngredientData hit) {
    if (hit.id != _readyMade || !_isOnlySheets(line)) return hit;
    return hit.copyWith(properties: hit.properties.difference(const {'meat'}));
  }

  static bool _isOnlySheets(String line) {
    final written = line.toLowerCase();
    if (!_sheets.hasMatch(written)) return false;
    final rest = written
        .replaceAll(_sheets, ' ')
        .split(_notALetter)
        .where((word) => word.isNotEmpty);
    return rest.any(_dried.contains) &&
        rest.every((word) => _dried.contains(word) || _besides.contains(word));
  }
}
