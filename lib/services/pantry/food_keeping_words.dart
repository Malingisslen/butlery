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

  // The two lists below are the ones "buy later" was measured with (BUT-2545).
  static final RegExp _noDays = RegExp(
    'burk|konserv|tork|frys|frusen|pulver|inlagd|picklad|gravad|gravlax|'
    'rökt|rimma[dt]|saltad|kallrökt|varmrökt|lufttork|marinad|buljong|fond|'
    'sås|pastej|paté|konfit|krossad|passerad|soppa|chips|(?<!k)olja|vinäger|'
    'surkål|fermenterad|kokt|sill${SwedishWordBoundary.after}|'
    'strömming inlagd|stekt|grillad|panerad|strössel|nuggets|bullar|pulled|'
    r'medwurst|blod$|färdig|sillsallad|nubbesallad|rödbetssallad|'
    r'potatissallad|havssallad|gubbröra|caviar|masago|bläck$|frikadell|'
    'fiskbakelse|pytt|pölsa|tjälknöl|suovas|saltrulle|tjock|foie|weisswurst|'
    'bratwurst|kebab|schnitzel|gravat',
  );

  static final RegExp _cured = RegExp(
    'bacon|skinka|falukorv|korv|salami|chorizo|prosciutto|pancetta|parma|'
    'serrano|salsiccia|kassler|leverpastej|mortadella|bresaola|coppa|pastrami|'
    'pepperoni|kabanoss|spam|corned|guanciale|speck|sylta|aladåb|blodpudding|'
    r'rostbiff|pålägg|lardo|fläsksvål|späck|talg|ister|gelatin|ben$|märg|'
    'svål|nduja|jerky|biltong|haggis',
  );

  static final RegExp _rawSausage = RegExp('salsiccia|råkorv|färskkorv');

  static bool isRawSausage(String name) =>
      _rawSausage.hasMatch(name.toLowerCase());

  /// Whether [name] rules out a number of days in the fridge. Wider than
  /// [saysItKeeps]: cooked and smoked food has no number either.
  static bool rulesOutDays(String name) =>
      !isRawSausage(name) &&
      (saysItKeeps(name) || _noDays.hasMatch(name.toLowerCase()));

  /// Cured or otherwise kept meat, which only a meat name is read for.
  static bool isCured(String name) =>
      !isRawSausage(name) && _cured.hasMatch(name.toLowerCase());
}
