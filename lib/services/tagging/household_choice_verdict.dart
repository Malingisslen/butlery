import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';

/// What a household may read about one allergen or diet of a recipe once the
/// recipe's choice lines ("smör eller margarin") are counted.
///
/// [freeWithChoice] is its own answer, never a kind of [free]: the dish is
/// free only when cooked with the picked alternatives, so whatever shows it
/// has to say which ("Blir mjölkfritt om du väljer margarin").
enum ChoiceVerdict { contains, unknown, free, freeWithChoice }

/// One key's answer for a household.
class KeyChoiceVerdict {
  final ChoiceVerdict verdict;

  /// For [ChoiceVerdict.freeWithChoice], the alternative picked on each line
  /// the answer rests on, by the line's index in `recipe.core.ingredients`.
  /// Empty for every other answer.
  final Map<int, LineAlternative> picks;

  const KeyChoiceVerdict(this.verdict, [this.picks = const {}]);

  /// A pick the registry calls free of something some brands carry, so the
  /// answer must come with "läs förpackningen".
  bool get checkPackage => picks.values.any((a) => a.checkPackage);
}

/// A recipe read for everything a household avoids at once.
class HouseholdVerdict {
  final Map<String, KeyChoiceVerdict> allergens;
  final Map<String, KeyChoiceVerdict> diets;

  const HouseholdVerdict({required this.allergens, required this.diets});
}

/// BUT-2483: "fritt med val". An allergen or diet the recipe contains reads
/// [ChoiceVerdict.freeWithChoice] for a household only when ALL of these hold:
/// * the recipe's own verdict ([AllergenVerdict]) is CONTAINS from the
///   tagger, not from a person's correction;
/// * the stored choices are current: the result is not stale, no baked-in
///   part is missing, and every stored choice line still has the text it was
///   tagged with;
/// * every line outside the choice lines is known free of the key;
/// * every choice line that may carry the key (an alternative contains it or
///   is unknown) has a picked alternative: the first, in the order written,
///   that is fully known and free of EVERYTHING the household avoids. The same
///   pick serves every key.
/// Anything else is the recipe's own verdict.
abstract final class HouseholdChoiceVerdict {
  static HouseholdVerdict resolve(
    Recipe recipe, {
    required Set<String> allergens,
    required Set<String> diets,
  }) {
    final choices = _currentChoices(recipe);
    final lines = choices?.lines ?? const <ChoosableLine>[];
    final picks = <int, LineAlternative>{
      for (final line in lines) line.index: ?_pick(line, allergens, diets),
    };
    return _judgeAll(recipe, choices, allergens, diets, (line, _) {
      return picks[line.index];
    });
  }

  /// A dish on a week, read with the choices it carries ([variants]): a key
  /// reads [ChoiceVerdict.freeWithChoice] under the same conditions as
  /// [resolve], except that each choice line that may carry the key must
  /// have a stored choice, for that line as it is written now, naming a
  /// fully known alternative free of that key. A line without one keeps the
  /// recipe's own verdict.
  static HouseholdVerdict forEntry(
    Recipe recipe,
    List<EntryVariant> variants, {
    required Set<String> allergens,
    required Set<String> diets,
  }) {
    final choices = _currentChoices(recipe);
    final chosen = <int, LineAlternative>{};
    for (final line in choices?.lines ?? const <ChoosableLine>[]) {
      // A swap, or a choice made for one person, does not speak for the
      // whole meal; rows that disagree on a line leave it without a choice.
      final names = {
        for (final v in variants)
          if (v.ingredientIndex == line.index &&
              v.lineHash == line.hash &&
              v.kind == EntryVariantKind.choice &&
              v.personId == null)
            v.chosen,
      };
      if (names.length != 1) continue;
      for (final a in line.alternatives) {
        if (a.name == names.single && a.known) chosen[line.index] = a;
      }
    }
    return _judgeAll(recipe, choices, allergens, diets, (line, keyOf) {
      final pick = chosen[line.index];
      return pick == null || keyOf(pick) ? null : pick;
    });
  }

  static HouseholdVerdict _judgeAll(
    Recipe recipe,
    LineChoices? choices,
    Set<String> allergens,
    Set<String> diets,
    LineAlternative? Function(
      ChoosableLine line,
      bool Function(LineAlternative) carries,
    )
    pickFor,
  ) {
    final lines = choices?.lines ?? const <ChoosableLine>[];

    KeyChoiceVerdict judge(
      AllergenVerdict own,
      String key,
      Set<String> freeElsewhere,
      Set<String> Function(LineAlternative) keysOf,
    ) {
      switch (own.effective) {
        case TriState.free:
          return const KeyChoiceVerdict(ChoiceVerdict.free);
        case TriState.unknown:
          return const KeyChoiceVerdict(ChoiceVerdict.unknown);
        case TriState.contains:
          break;
      }
      const contains = KeyChoiceVerdict(ChoiceVerdict.contains);
      if (own.overridden || !freeElsewhere.contains(key)) return contains;
      final carriers = [
        for (final line in lines)
          if (line.alternatives.any((a) => !a.known || keysOf(a).contains(key)))
            line,
      ];
      if (carriers.isEmpty) return contains;
      bool carries(LineAlternative a) => keysOf(a).contains(key);
      final picks = <int, LineAlternative>{};
      for (final line in carriers) {
        final pick = pickFor(line, carries);
        if (pick == null) return contains;
        picks[line.index] = pick;
      }
      return KeyChoiceVerdict(ChoiceVerdict.freeWithChoice, picks);
    }

    return HouseholdVerdict(
      allergens: {
        for (final key in allergens)
          key: judge(
            AllergenVerdict.forAllergen(recipe, key),
            key,
            choices?.freeAllergens ?? const {},
            (a) => a.allergens,
          ),
      },
      diets: {
        for (final key in diets)
          key: judge(
            AllergenVerdict.forDietary(recipe, key),
            key,
            choices?.freeDiets ?? const {},
            (a) => a.diets,
          ),
      },
    );
  }

  /// The stored choices, or null when any of them may no longer describe the
  /// recipe. All or nothing: the rest-of-recipe lists were built without
  /// every choice line, so one line that changed leaves them unproven.
  static LineChoices? _currentChoices(Recipe recipe) {
    final result = recipe.tagResult;
    final choices = result?.lineChoices;
    if (result == null || choices == null) return null;
    if (result.needsRetagging || recipe.hasMissingParts) return null;
    final rows = recipe.core.ingredients;
    for (final line in choices.lines) {
      if (line.index >= rows.length) return null;
      if (LineChoices.hashOf(rows[line.index]) != line.hash) return null;
    }
    return choices;
  }

  static LineAlternative? _pick(
    ChoosableLine line,
    Set<String> allergens,
    Set<String> diets,
  ) {
    for (final a in line.alternatives) {
      if (a.known &&
          !a.allergens.any(allergens.contains) &&
          !a.diets.any(diets.contains)) {
        return a;
      }
    }
    return null;
  }
}
