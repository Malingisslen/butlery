import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/services/ingredients/free_from_marks.dart';

/// "LF mjölk" is a registry name of the lactose-free milk but can be low-fat
/// milk, and "pasta, ej glutenfri" is read as the gluten-free pasta. No verdict
/// may call such a row free of what only that match says it is free of
/// (BUT-2760).
abstract final class UnsureFreeFrom {
  /// What a registry name claims, what the claim rules out, and the property
  /// laid on the match when the row does not say it.
  static const _claims = [
    (
      mark: 'laktosfri',
      ruledOut: 'contains-lactose',
      open: 'unsaid-lactose',
      negated: {'ejlaktosfri', 'ejlbokstav', 'ejlmärkt', 'ejlf', 'ejlfri'},
    ),
    (
      mark: 'glutenfri',
      ruledOut: 'contains-gluten',
      open: 'unsaid-gluten',
      negated: {'ejglutenfri', 'ejgbokstav', 'ejgmärkt', 'ejgf', 'ejgfri'},
    ),
  ];

  /// Codes and letters that can mean something else, and any "ej glutenfri".
  static final _unsure = RegExp(
    '^(?:ej.+|${FreeFromMarks.unsureCodes.join('|')}|'
    '[lgm](?:fri|bokstav|märkt))\$',
  );
  static final _notFree = RegExp(
    '(?<![a-z])(?:not|non)[ -](?:lactose|gluten)[ -]?free',
  );
  static final _aside = RegExp('[,;()]');

  /// What no verdict may call [row] free of.
  static Set<String> openFor(IngredientData row) => {
    for (final claim in _claims)
      if (row.hasProperty(claim.open)) claim.ruledOut,
  };

  /// [hit], marked when [line] or the part of it that was read, [written],
  /// does not say in words what the match is free of.
  static IngredientData mark(String line, String written, IngredientData hit) {
    final own = FreeFromMarks.of(hit.swedish).marks;
    final open = {
      for (final claim in _claims)
        if (own.contains(claim.mark) &&
            (_leavesOpen(line, claim) ||
                _leavesOpen(written, claim) &&
                    !_isSaidBeside(line, claim.mark)))
          claim.open,
    };
    return open.isEmpty
        ? hit
        : hit.copyWith(properties: {...hit.properties, ...open});
  }

  static bool _leavesOpen(
    String text,
    ({String mark, String ruledOut, String open, Set<String> negated}) claim,
  ) {
    final marks = FreeFromMarks.of(text).marks;
    return marks.any(claim.negated.contains) ||
        _notFree.hasMatch(text.toLowerCase()) ||
        !marks.contains(claim.mark) && marks.any(_unsure.hasMatch);
  }

  /// "LF mjölk (laktosfri)", but not "laktosfri mjölk, LF grädde".
  static bool _isSaidBeside(String line, String mark) => line
      .split(_aside)
      .map(FreeFromMarks.of)
      .any((said) => said.words.isEmpty && said.marks.contains(mark));
}
