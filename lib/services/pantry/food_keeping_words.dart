import 'package:butlery/utils/text/swedish_word_boundary.dart';

/// The words in a name that say the food keeps. Apart from `FoodKeeping` so
/// that `tools/food_keeping_build.dart` runs without Flutter.
class FoodKeepingWords {
  const FoodKeepingWords._();

  // Words that say the food is tinned, dried, frozen, pickled, cooked down or
  // matured, and butter.
  // "sylta" is brawn, a cold cut.
  static final RegExp _keeps = RegExp(
    'burk|konserv|tork(?:ad|at)|frys|pulver|kondenserad|uht|kanderad|'
    'inlagd|picklad|fermenterad|karamell?iserad|krossad|passerad|'
    'kompott|compott|marmelad|sylt(?!a(?!d))|(?:äppel|päron|frukt)mos|'
    '(?:gelé|gele|likör|i lag)${SwedishWordBoundary.after}|'
    'smör${SwedishWordBoundary.after}|lagrad|hårdost|'
    'oliver|flingor|chips|surkål|saltad torsk|näringsjäst',
  );

  /// Whether [name] itself says that the food keeps ("fryst spenat").
  static bool saysItKeeps(String name) => _keeps.hasMatch(name.toLowerCase());
}
