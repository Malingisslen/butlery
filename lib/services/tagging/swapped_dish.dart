import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/tagging/missing_part_guard.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';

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

  /// Done when [readingFor] has its answer, a failed one included.
  Future<void> ready(Recipe recipe, Map<int, String> swaps);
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
  /// written now. A dish with a swap on one person's portion is two dishes, and
  /// here it is free only of what both are: a judge that knows who eats what
  /// asks for each with [SwappedRows.restOf] and [SwappedRows.withPortion].
  /// [alreadyCooked] is for food in a box: see [SwappedRows.read].
  static CookedDish asCooked(
    Recipe recipe,
    List<EntryVariant> variants, {
    bool alreadyCooked = false,
  }) {
    if (!hasSwap(variants)) return CookedDish(recipe, settled: true);
    if (!alreadyCooked) {
      final portions = SwappedRows.portionsIn(recipe, variants);
      if (portions.isNotEmpty) {
        return _eitherOf(
          asCooked(recipe, SwappedRows.restOf(variants)),
          asCooked(recipe, SwappedRows.withPortion(variants, portions)),
        );
      }
    }
    final (rows: swaps, :readable) = SwappedRows.read(
      recipe,
      variants,
      alreadyCooked: alreadyCooked,
    );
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

  /// One answer for a dish cooked as [rest] and as [portion]: it contains what
  /// either does and is free only of what both are.
  static CookedDish _eitherOf(CookedDish rest, CookedDish portion) {
    final a = rest.recipe.tagResult;
    final b = portion.recipe.tagResult;
    if (a == null || b == null) {
      return CookedDish(_judgedBy(rest.recipe, null), settled: false);
    }
    var same = true;
    Map<String, TriState> both(
      Map<String, TriState> one,
      Map<String, TriState> other,
    ) => {
      for (final key in {...one.keys, ...other.keys})
        key: () {
          final states = {one[key], other[key]};
          if (states.length > 1) same = false;
          if (states.contains(TriState.contains)) return TriState.contains;
          return states.length == 1 && states.single == TriState.free
              ? TriState.free
              : TriState.unknown;
        }(),
    };
    final allergens = both(a.allergenStatus, b.allergenStatus);
    final diets = both(a.dietaryStatus, b.dietaryStatus);
    return CookedDish(
      // A correction is of the recipe as written, and the portion is not that.
      _judgedBy(
        rest.recipe,
        // Without the line choices, which are one of the two dishes' own.
        a.withoutFree().copyWith(
          allergenStatus: allergens,
          dietaryStatus: diets,
        ),
      ),
      settled: rest.settled && portion.settled && same,
    );
  }

  /// [asCooked] once the reading is there, for a dish somebody waits on.
  static Future<CookedDish> whenRead(
    Recipe recipe,
    List<EntryVariant> variants,
  ) async {
    final portions = SwappedRows.portionsIn(recipe, variants);
    if (portions.isNotEmpty) {
      await whenRead(recipe, SwappedRows.restOf(variants));
      await whenRead(recipe, SwappedRows.withPortion(variants, portions));
    } else if (hasSwap(variants)) {
      final (rows: swaps, :readable) = SwappedRows.read(recipe, variants);
      if (readable && swaps.isNotEmpty) await _reader?.ready(recipe, swaps);
    }
    return asCooked(recipe, variants);
  }

  /// [recipe] with [result], and of its corrections only those that make it
  /// less safe: a person corrected the recipe as written, not this dish. An
  /// UNKNOWN is made part of the result, where it can take away a FREE and
  /// never hide a CONTAINS the swap brought in.
  static Recipe _judgedBy(Recipe recipe, TagResult? result) {
    final overrides = recipe.tagOverrides;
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
      tagOverrides: _onlyContains(overrides),
    );
  }

  static TagOverrides? _onlyContains(TagOverrides? from) =>
      _corrections(from, {TriState.contains});

  /// [from] with only the corrections in [states]. An allergen's UNKNOWN goes
  /// undated: it then takes away a FREE and hides no CONTAINS a swap brought
  /// in ([CorrectionTrust]).
  static TagOverrides? _corrections(TagOverrides? from, Set<TriState> states) {
    if (from == null) return null;
    Map<String, TriState> kept(Map<String, TriState> corrections) => {
      for (final e in corrections.entries)
        if (states.contains(e.value)) e.key: e.value,
    };
    final allergens = kept(from.allergenOverrides);
    return TagOverrides(
      allergenOverrides: allergens,
      dietaryOverrides: kept(from.dietaryOverrides),
      addedTags: from.addedTags,
      removedTags: from.removedTags,
      allergenEditedAt: {
        for (final e in from.allergenEditedAt.entries)
          if (allergens[e.key] == TriState.contains) e.key: e.value,
      },
      lastEditedAt: from.lastEditedAt,
      lastEditedBy: from.lastEditedBy,
    );
  }

  /// [recipe] with its swaps written in, to be saved as a recipe of its own
  /// ("Spara som eget recept"): untagged, so it is read anew, with only the
  /// corrections that make it less safe, and without the site's nutrition,
  /// which was for the food swapped out.
  static Recipe asOwnRecipe(Recipe recipe, List<EntryVariant> variants) =>
      SwappedRows.shown(recipe, variants).copyWith(
        tagResult: null,
        nutritionInfo: null,
        tagOverrides: _corrections(recipe.tagOverrides, {
          TriState.contains,
          TriState.unknown,
        }),
      );
}
