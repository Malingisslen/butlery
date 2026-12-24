import 'package:butlery/models/tagging/ingredient_data.dart';

/// One alternative of a line that offers a choice: its label, the names the
/// lookup used ([IngredientLine.names]' spelling) and each name as written
/// in the line, in the same order.
typedef ChoiceNames = ({
  String label,
  List<String> names,
  List<String> written,
});

/// One ingredient line of a recipe as the tagging sees it: the names parsed
/// from it ("salt och peppar" is two), the database rows they matched, and
/// its weight when the amount could be turned into grams.
class IngredientLine {
  final List<String> names;
  final List<IngredientData> ingredients;

  final bool known;

  /// The name when a row was found but does not account for all of
  /// it ("kexchoklad" matched to "kex"): [ingredients] then say what it
  /// contains and nothing about what it is free of, so it is not [known].
  /// For a line of several names, the first such name.
  final String? partialName;

  /// The line names a food without something the match holds ("mjölk eller
  /// vegansk mjölk"), or leaves the kind to the cook: [ingredients] say what
  /// it contains, and it is not [known].
  final bool claimed;

  final double? grams;

  /// The lookup of each of [names] on its own, so a part of the line can be
  /// judged without the rest. Empty when the line was not looked up name by
  /// name.
  final List<IngredientLine> parts;

  /// For a line that offers alternatives in place of one another ("smör
  /// eller margarin"), each alternative in the order written; null for any
  /// other line.
  final List<ChoiceNames>? choice;

  /// The key a household may say what this line is under, when it is a line
  /// the household may answer for (`certifiedLookup`); null for any other.
  final String? answerKey;

  const IngredientLine({
    required this.names,
    required this.ingredients,
    required this.known,
    this.partialName,
    this.claimed = false,
    this.grams,
    this.parts = const [],
    this.choice,
    this.answerKey,
  });

  /// [ingredients] are read off the line, not guessed from a dish's name.
  bool get saysWhatItContains => known || partialName != null || claimed;

  IngredientLine answerableAs(String key) => IngredientLine(
    names: names,
    ingredients: ingredients,
    known: known,
    partialName: partialName,
    claimed: claimed,
    grams: grams,
    parts: parts,
    choice: choice,
    answerKey: key,
  );

  IngredientLine withGrams(double? grams) => IngredientLine(
    names: names,
    ingredients: ingredients,
    known: known,
    partialName: partialName,
    claimed: claimed,
    grams: grams,
    parts: parts,
    choice: choice,
    answerKey: answerKey,
  );

  @override
  String toString() =>
      'IngredientLine(${names.join(' + ')}, ${grams?.round() ?? '?'} g)';
}
