/// A row that holds several ingredients in a run, because the line breaks
/// between them were lost on the way in: "1 kg mjölig potatis 2–3 dl mjölk 1
/// klick smör". The parser reads one amount and one name, so the rest of the
/// row would go unseen (BUT-2608).
abstract final class MergedRow {
  /// The unit words a row's amount may end in, as a regex group.
  static const units =
      r'(?:kg|hg|g|gram|dl|cl|ml|l|liter|msk|tsk|krm|st|stycken|klick|klickar|'
      r'nypa|nypor|burk|burkar|paket|pkt|förp|påse|påsar|klyfta|klyftor|kruka|'
      r'krukor|knippe|näve|skiva|skivor|cups?|tbsp|tsp|tablespoons?|teaspoons?|'
      r'oz|lbs?|pounds?|cloves?|cans?|pinch)';

  static const _digits = r'[\d½¼¾⅓⅔⅛][\d½¼¾⅓⅔⅛.,/]*';

  /// "2", "1 1/2", "2–3", "2 ½–3".
  static const _number =
      '$_digits(?:\\s+\\d/\\d|\\s*[½¼¾⅓⅔⅛])?(?:\\s*[–-]\\s*$_digits)?';

  /// "1 lök" and "1 gädda" are not a litre and a gram.
  static const _unit = '$units(?![a-zåäöéèü])';

  static final _amount = RegExp(
    '(?<![\\d½¼¾⅓⅔⅛.,/–-])$_number\\s*(?:$_unit)?',
    caseSensitive: false,
  );
  static final _amountWithUnit = RegExp(
    '$_number\\s*$_unit',
    caseSensitive: false,
  );

  /// Words after which a second amount belongs to the same food or to an
  /// alternative to it: "1 msk + 1 tsk salt", "2 burkar à 400 g", "1 dl mjölk
  /// eller 2 dl grädde".
  static final _sameFood = RegExp(
    r'(?:[+=×/&,;:]|(?<![a-zåäöàá])(?:x|à|á|a|ca|cirka|eller|or|och|and|plus|motsvarar|'
    r'samt|per|på|till|for|för|about|of|med|with|ungefär|totalt|resp|'
    r'alternativt|varav|av|drygt?|knappt?|ev\.?|eventuellt?|minst|max|'
    r'högst|från|to|i|in))\s*$',
    caseSensitive: false,
  );
  static final _parenthesis = RegExp(r'\([^()]*\)');
  static final _word = RegExp(r'[a-zåäöéèü]{3,}', caseSensitive: false);

  /// The ingredients of [row] one by one, or a single piece when it is an
  /// ordinary row.
  static List<String> pieces(String row) {
    // An amount in a parenthesis starts no ingredient, but the piece keeps the
    // words: "100 g margarin (eller smör)".
    final text = row.replaceAllMapped(
      _parenthesis,
      (m) => ' ' * m[0]!.length,
    );
    final starts = <int>[0];
    for (final m in _amount.allMatches(text)) {
      final before = text.substring(starts.last, m.start);
      if (!_namesSomething(before) || _sameFood.hasMatch(before)) continue;
      if (!_namesSomething(_upToNextAmount(text, m.end))) continue;
      starts.add(m.start);
    }
    // One bare number is as often a size or a percentage ("grädde 40 %"):
    // the row must carry a second amount with a unit.
    final amounts = _amountWithUnit.allMatches(text).length;
    if (starts.length < 2 || amounts < (starts.length < 3 ? 2 : 1)) {
      return [row];
    }
    return [
      for (var i = 0; i < starts.length; i++)
        row
            .substring(
              starts[i],
              i + 1 < starts.length ? starts[i + 1] : row.length,
            )
            .trim(),
    ];
  }

  static bool isMerged(String row) => pieces(row).length > 1;

  static String _upToNextAmount(String text, int from) {
    final next = _amount.firstMatch(text.substring(from));
    return next == null
        ? text.substring(from)
        : text.substring(from, from + next.start);
  }

  static bool _namesSomething(String text) =>
      _word.allMatches(text.replaceAll(_amountWithUnit, ' ')).isNotEmpty;
}
