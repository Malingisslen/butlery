import 'package:butlery/models/tagging/household_tag_result.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_line.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/services/tagging/composite_food.dart';
import 'package:butlery/services/tagging/dried_fruit.dart';
import 'package:butlery/services/tagging/household_meaning_key.dart';
import 'package:butlery/services/tagging/match_certainty.dart';

/// Lays the household's answers on a recipe's lines while `certifiedLookup`
/// judges them (BUT-2483), one line at a time and by the line's own text, so
/// two lines looked up under one name never share an answer.
class HouseholdLookupReader {
  HouseholdLookupReader(this._meanings, this._foods);

  /// Line key to the registry ingredient the household gives for it.
  final Map<String, IngredientData> _meanings;

  /// Every name the registry has.
  final Set<String> _foods;

  final Map<String, String> _answers = {};
  final Map<String, IngredientData> _given = {};
  final List<IngredientLine> _lines = [];
  final Set<String> _runTogether = {};

  /// Takes [line], read from [raw], and gives back the line the recipe's
  /// ordinary result keeps: still unknown, but holding what the given
  /// ingredient contains beside what the line already did.
  IngredientLine take(
    String raw,
    IngredientLine line, {
    required bool merged,
  }) {
    if (merged) _runTogether.add(raw.trim());
    final key = _keyOf(raw, line);
    final meaning = key == null ? null : _meanings[key];
    if (key == null) {
      _lines.add(line);
      return line;
    }
    if (meaning == null) {
      final open = line.answerableAs(key);
      _lines.add(open);
      return open;
    }
    _answers[key] = HouseholdMeaningKey.stamp(meaning);
    final given = DriedFruit.mark(raw, key, meaning);
    _given[given.id] = given;
    final part = line.parts.single;
    final held = [
      ...part.ingredients,
      if (!part.ingredients.any((i) => i.id == given.id)) given,
    ];
    final name = part.partialName ?? part.names.single;
    IngredientLine answered({required bool known}) => IngredientLine(
      names: line.names,
      ingredients: held,
      known: known,
      partialName: known ? null : name,
      grams: line.grams,
      parts: [
        IngredientLine(
          names: part.names,
          ingredients: held,
          known: known,
          partialName: known ? null : name,
        ),
      ],
      answerKey: key,
    );
    _lines.add(answered(known: _isOneFood(key, part, held)));
    return answered(known: false);
  }

  /// The key [line] may be answered under. A line the registry knows, one that
  /// names several foods, and one that claims to be without something have
  /// none.
  static String? _keyOf(String raw, IngredientLine line) {
    if (line.known ||
        line.claimed ||
        line.choice != null ||
        line.parts.length != 1 ||
        line.parts.single.known) {
      return null;
    }
    return HouseholdMeaningKey.of(raw);
  }

  /// Whether [held] can be all there is on the line. Not for a dish, by its
  /// name or because the lookup read it as made of the food it found
  /// (BUT-2234), and not while the name holds a registry food that [held]
  /// leaves out: "nötter mandel cashew" is more than the one that was chosen.
  bool _isOneFood(
    String key,
    IngredientLine part,
    List<IngredientData> held,
  ) =>
      !CompositeFood.isNamedIn(key) &&
      !(part.partialName == null && part.ingredients.isNotEmpty) &&
      key
          .split('_')
          .where(_foods.contains)
          .every((w) => held.any((i) => MatchCertainty.isOwnName(w, i)));

  /// Adds the given ingredients [matched] does not hold yet.
  List<IngredientData> withGiven(List<IngredientData> matched) {
    final ids = {for (final i in matched) i.id};
    return [
      ...matched,
      for (final i in _given.values)
        if (!ids.contains(i.id)) i,
    ];
  }

  /// The whole recipe with the answered lines known, or null when no line had
  /// an answer, or more than a recipe keeps.
  HouseholdLookup? result(List<IngredientData> matched) {
    if (_answers.isEmpty || _answers.length > kMaxHouseholdAnswers) return null;
    final certain = <String>{};
    final unmatched = {..._runTogether};
    for (final line in _lines) {
      for (final p in line.parts) {
        (p.known ? certain : unmatched).add(p.partialName ?? p.names.single);
      }
    }
    final total = certain.length + unmatched.length;
    return HouseholdLookup(
      answers: Map.unmodifiable(_answers),
      given: List.unmodifiable(_given.values),
      lookup: IngredientLookupResult(
        matched: matched,
        unmatched: unmatched.toList(),
        coverage: total == 0 ? 0.0 : certain.length / total,
        lines: _lines,
      ),
    );
  }
}
