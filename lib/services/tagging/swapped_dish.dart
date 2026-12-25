import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/cooking/substitutions.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/tagging/missing_part_guard.dart';

/// A week's dish as it is cooked. [recipe] is for judging and never saved.
class CookedDish {
  const CookedDish(this.recipe, {required this.settled});

  final Recipe recipe;

  /// False while the app cannot say what the swaps put in the dish. [recipe]
  /// then reads free of nothing, and a view must say the dish is not checked
  /// even to someone who lets unknown dishes through.
  final bool settled;
}

/// The recipe's rows with its swaps made, and what the tagger says of them.
class SwapReading {
  const SwapReading({
    required this.rows,
    required this.result,
    required this.settled,
  });

  final List<String> rows;
  final TagResult result;

  /// Every substitute was read whole as one known food.
  final bool settled;
}

abstract interface class SwapReader {
  /// The reading of [recipe] with [swaps] (row index to substitute), or null
  /// until there is one; `CorrectionTrust.changes` fires when it arrives.
  SwapReading? readingFor(Recipe recipe, Map<int, String> swaps);
}

/// The one way to a verdict on a dish with swaps (BUT-2488): every judge of a
/// week's dish asks this first and then judges [CookedDish.recipe] as it
/// judges any recipe. A swap can make a safe dish unsafe (oat cream holds
/// gluten), so a judge that reads the recipe itself is wrong.
///
/// Static for the reason `HouseholdAnswers` is.
abstract final class SwappedDish {
  static SwapReader? _reader;

  // The service that sets this lives in the DI container; tests set their own.
  // ignore: use_setters_to_change_properties
  static void readAs(SwapReader? reader) {
    _reader = reader;
    CorrectionTrust.notifyChanged();
  }

  /// Whether [variants] hold anything but choices.
  static bool hasSwap(List<EntryVariant> variants) =>
      variants.any((v) => !v.isChoice);

  /// [recipe] itself when nothing in [variants] swaps a row of it as it is
  /// written now.
  static CookedDish asCooked(Recipe recipe, List<EntryVariant> variants) {
    if (!hasSwap(variants)) return CookedDish(recipe, settled: true);
    final rows = recipe.core.ingredients;
    final swaps = <int, String>{};
    var readable = true;
    for (final v in variants) {
      if (v.isChoice) continue;
      if (v.kind == EntryVariantKind.unreadable) {
        readable = false;
        continue;
      }
      final index = v.ingredientIndex;
      if (index >= rows.length ||
          LineChoices.hashOf(rows[index]) != v.lineHash) {
        continue;
      }
      if (v.auto && !Substitutions.offers(v.chosen)) continue;
      // One person's portion says nothing the whole dish can be judged by.
      if (v.personId != null) readable = false;
      if ((swaps[index] ?? v.chosen) != v.chosen) readable = false;
      swaps[index] = v.chosen;
    }
    if (readable && swaps.isEmpty) return CookedDish(recipe, settled: true);
    final reading = readable ? _reader?.readingFor(recipe, swaps) : null;
    if (reading == null) {
      return CookedDish(
        _judgedBy(recipe, recipe.tagResult?.withoutFree()),
        settled: false,
      );
    }
    return CookedDish(
      _judgedBy(
        recipe.copyWith(
          ingredients: reading.rows,
          structuredIngredients: null,
          ingredientsNormalized: null,
        ),
        reading.settled ? reading.result : reading.result.withoutFree(),
      ),
      settled: reading.settled,
    );
  }

  /// [recipe] with [result], and of its corrections only those that make it
  /// less safe: a person corrected the recipe as written, not this dish. An
  /// UNKNOWN is made part of the result, where it can take away a FREE and
  /// never hide a CONTAINS the swap brought in.
  static Recipe _judgedBy(Recipe recipe, TagResult? result) {
    final overrides = recipe.tagOverrides;
    Map<String, TriState> onlyContains(Map<String, TriState> from) => {
      for (final e in from.entries)
        if (e.value == TriState.contains) e.key: e.value,
    };
    Map<String, TriState> doubted(
      Map<String, TriState> statuses,
      Map<String, TriState>? corrections,
    ) => {
      for (final MapEntry(:key, :value) in statuses.entries)
        key: value == TriState.free && corrections?[key] == TriState.unknown
            ? TriState.unknown
            : value,
    };
    final own = result?.withoutHousehold();
    return recipe.copyWith(
      tagResult: own == null
          ? null
          : MissingPartGuard.capResult(
              recipe,
              own.copyWith(
                allergenStatus: doubted(
                  own.allergenStatus,
                  overrides?.allergenOverrides,
                ),
                dietaryStatus: doubted(
                  own.dietaryStatus,
                  overrides?.dietaryOverrides,
                ),
              ),
            ),
      tagOverrides: overrides == null
          ? null
          : TagOverrides(
              allergenOverrides: onlyContains(overrides.allergenOverrides),
              dietaryOverrides: onlyContains(overrides.dietaryOverrides),
              addedTags: overrides.addedTags,
              removedTags: overrides.removedTags,
              allergenEditedAt: overrides.allergenEditedAt,
              lastEditedAt: overrides.lastEditedAt,
              lastEditedBy: overrides.lastEditedBy,
            ),
    );
  }
}
