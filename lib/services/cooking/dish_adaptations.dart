import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/week_admission.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_line.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/dish_adaptation.dart';
import 'package:butlery/services/cooking/divisible_dish.dart';
import 'package:butlery/services/cooking/substitution_safety_filter.dart';
import 'package:butlery/services/cooking/substitutions.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/menu/entry_choice_writer.dart';
import 'package:butlery/services/shopping/recipe_pantry_check.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:butlery/services/tagging/household_choice_verdict.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/services/tagging/swapped_dish_service.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';
import 'package:butlery/utils/text/ingredient_swap.dart';

export 'package:butlery/services/cooking/dish_adaptation.dart';

part 'portion_adaptations.dart';

/// The ready-made swaps for one dish (BUT-2488), from the substitution table
/// and the tagger's own judgement; no AI and no read of its own. The table
/// says what a food may be swapped for and never that the dish is safe.
class DishAdaptations extends BaseService {
  DishAdaptations({
    required SubstitutionSafetyFilter filter,
    required Future<double?> Function(String food) gramsPerPiece,
  }) : _filter = filter,
       _gramsPerPiece = gramsPerPiece;

  final SubstitutionSafetyFilter _filter;

  /// What one piece of a food weighs, or null when that is not known.
  final Future<double?> Function(String food) _gramsPerPiece;

  /// The needs anyone may ask for, whatever they eat themselves (Malin
  /// 2026-12-25).
  static const List<String> commonNeeds = ['mjölk', 'gluten', 'vegetarisk'];

  static const int maxOptions = 4;

  @override
  String get serviceName => 'DishAdaptations';

  /// The adaptations of [recipe] as it stands in the week with [variants].
  /// [avoided] is what the people eating it avoid; no option holds any of it.
  Future<DishAdaptationOffer> offersFor(
    Recipe recipe, {
    required List<EntryVariant> variants,
    required UserAllergenPreferences avoided,
    List<PantryItem> pantry = const [],
  }) async {
    final wanted = {...avoided.trackedAllergens, ...avoided.trackedDietary};
    final held = await _held(recipe, variants, {...wanted, ...commonNeeds});
    if (held.isEmpty) return const DishAdaptationOffer();
    final rows = await _rowsOf(recipe, variants);

    Future<DishAdaptation?> make(Set<String> keys) =>
        _adaptation(recipe, variants, rows, keys, avoided, pantry);

    final own = [
      for (final key in wanted)
        if (held.contains(key)) key,
    ];
    final first = <DishAdaptation>[
      ?own.isEmpty ? null : await make({...own}),
    ];
    final more = <DishAdaptation>[
      if (own.length > 1)
        for (final key in own) ?await make({key}),
      for (final key in commonNeeds)
        if (held.contains(key) && !own.contains(key)) ?await make({key}),
    ];
    // With nobody's need to put first there is nothing to hide the rest for.
    return first.isEmpty
        ? DishAdaptationOffer(first: more)
        : DishAdaptationOffer(first: first, more: more);
  }

  /// [recipe] with [swaps] made beside its [variants], judged for [keys].
  Future<AdaptedVerdict> judge(
    Recipe recipe, {
    required List<EntryVariant> variants,
    required Map<int, String> swaps,
    required Set<String> keys,
  }) async {
    final after = EntryChoiceWriter.variantsWith(variants, recipe, swaps);
    if (after == null) return AdaptedVerdict.unchecked;
    return judgeCooked(await SwappedDish.whenRead(recipe, after), after, keys);
  }

  /// [cooked], a dish with [variants] made, judged for [keys].
  static AdaptedVerdict judgeCooked(
    CookedDish cooked,
    List<EntryVariant> variants,
    Set<String> keys,
  ) {
    final verdicts = _verdicts(cooked.recipe, variants, keys).values;
    if (verdicts.contains(ChoiceVerdict.contains)) {
      return AdaptedVerdict.contains;
    }
    return cooked.settled && !verdicts.contains(ChoiceVerdict.unknown)
        ? AdaptedVerdict.free
        : AdaptedVerdict.unchecked;
  }

  /// The most rows the app swaps in one dish by itself.
  static const int maxAutomaticSwaps = 3;

  /// The swaps the app may make by itself so that [recipe] fits [avoided], or
  /// null when it cannot be sure: every row must have a substitute from the
  /// table, and the dish must then read free of all of [avoided], whatever
  /// the person lets through unchecked. [pickedFor] is what the substitute is
  /// chosen by when that is less than [avoided].
  Future<SuggestedSwap?> automaticFor(
    Recipe recipe, {
    required UserAllergenPreferences avoided,
    UserAllergenPreferences? pickedFor,
    List<PantryItem> pantry = const [],
  }) async {
    final keys = {
      ...avoided.trackedAllergens,
      ...avoided.trackedDietary.difference(DietaryConfig.hiddenFromUsers),
    };
    final held = await _held(recipe, const [], keys);
    if (held.isEmpty) return null;
    final swaps = <int, String>{};
    for (final row in await _rowsOf(recipe, const [])) {
      if (!await _holds(row.now, held)) continue;
      if (!row.whole || swaps.length == maxAutomaticSwaps) return null;
      final options = await _options(
        recipe,
        row,
        held,
        pickedFor ?? avoided,
        pantry,
        fromTableOnly: true,
      );
      if (options.isEmpty) return null;
      swaps[row.index] = options.first.row;
    }
    if (swaps.isEmpty) return null;
    final variants = EntryChoiceWriter.variantsWith(
      const [],
      recipe,
      swaps,
      auto: true,
    );
    if (variants == null) return null;
    final cooked = await SwappedDish.whenRead(recipe, variants);
    return judgeCooked(cooked, variants, keys) == AdaptedVerdict.free
        ? SuggestedSwap(variants: variants, freeOf: keys)
        : null;
  }

  static bool _free(
    Recipe recipe,
    List<EntryVariant> variants,
    Set<String> keys,
  ) =>
      judgeCooked(SwappedDish.asCooked(recipe, variants), variants, keys) ==
      AdaptedVerdict.free;

  static Set<String> _keysOf(UserAllergenPreferences prefs) => {
    ...prefs.trackedAllergens,
    ...prefs.trackedDietary.difference(DietaryConfig.hiddenFromUsers),
  };

  /// What the swaps in [variants] made [recipe] free of, for the name of a
  /// recipe of its own: only what the written recipe holds and the dish now is
  /// known to be free of. The copy carries the swaps and not the week's picks
  /// among a row's alternatives, so it is judged without those.
  Future<Set<String>> becameFreeOf(
    Recipe recipe, {
    required List<EntryVariant> variants,
    required UserAllergenPreferences avoided,
  }) async {
    final held = await _held(recipe, const [], {
      ...avoided.trackedAllergens,
      ...avoided.trackedDietary,
      ...commonNeeds,
    });
    final written = [
      for (final v in variants)
        if (!v.isChoice) v,
    ];
    return {
      for (final key in held)
        if (await judge(
              recipe,
              variants: written,
              swaps: const {},
              keys: {key},
            ) ==
            AdaptedVerdict.free)
          key,
    };
  }

  /// The rows "Välj själv" can swap, with the table's options that hold
  /// nothing in [avoided].
  Future<List<SwappableRow>> rowsToSwap(
    Recipe recipe, {
    required List<EntryVariant> variants,
    required UserAllergenPreferences avoided,
    List<PantryItem> pantry = const [],
  }) async => [
    for (final row in await _rowsOf(recipe, variants))
      if (row.whole)
        SwappableRow(
          index: row.index,
          food: row.food,
          row: await _weighed(row),
          options: await _options(recipe, row, const {}, avoided, pantry),
        ),
  ];

  /// [row] with [name] in place of its food, [times] the amount. Null when
  /// the amount cannot be told from the food.
  static String? rowWith(String row, String name, {double times = 1}) =>
      swappedIngredientLine(
        row,
        IngredientSubstitution(name: name, ratio: times),
      );

  /// Whether a week can store [row]; the week's rules bound its length.
  static bool fits(String row) => row.trim().length <= kMaxVariantChosenLength;

  /// The allergens the registry says [food] holds, in the app's order.
  /// A group is left out when one of its own allergens says more: "kräftdjur",
  /// not "kräftdjur, skaldjur".
  static List<String> allergensIn(IngredientData food) {
    final held = {
      for (final entry in AllergenConfig.all)
        if (food.hasAnyProperty(entry.triggerProperties)) entry.key,
    };
    return [
      for (final key in held)
        if (!(_kindsOf[key] ?? const <String>[]).any(held.contains)) key,
    ];
  }

  static const Map<String, List<String>> _kindsOf = {
    'skaldjur': ['kräftdjur', 'blötdjur'],
    'nötter': ['trädnötter', 'jordnötter'],
    'laktos': ['mjölk'],
  };

  /// Which of [keys] the dish holds as it is cooked now.
  Future<Set<String>> _held(
    Recipe recipe,
    List<EntryVariant> variants,
    Set<String> keys,
  ) async {
    final cooked = await SwappedDish.whenRead(recipe, variants);
    return {
      for (final MapEntry(:key, :value) in _verdicts(
        cooked.recipe,
        variants,
        keys,
      ).entries)
        if (value == ChoiceVerdict.contains) key,
    };
  }

  static Map<String, ChoiceVerdict> _verdicts(
    Recipe cooked,
    List<EntryVariant> variants,
    Set<String> keys,
  ) {
    final verdict = AllergenVerdict.forEntry(
      cooked,
      variants,
      allergens: keys.where(_isAllergen).toSet(),
      diets: keys.where((k) => !_isAllergen(k)).toSet(),
    );
    return {
      for (final MapEntry(:key, :value) in {
        ...verdict.allergens,
        ...verdict.diets,
      }.entries)
        key: value.verdict,
    };
  }

  static bool _isAllergen(String key) => AllergenConfig.getByKey(key) != null;

  Future<List<_Row>> _rowsOf(
    Recipe recipe,
    List<EntryVariant> variants,
  ) async {
    final made = SwappedRows.read(recipe, variants).rows;
    final rows = <_Row>[];
    for (final (index, written) in recipe.core.ingredients.indexed) {
      final read = await _filter.lookup(written);
      final line = read?.lines.singleOrNull;
      final chosen = variants
          .where((v) => v.isChoice && v.ingredientIndex == index)
          .firstOrNull;
      rows.add(
        _Row(
          index: index,
          written: written,
          now:
              made[index] ??
              (chosen == null ? null : rowWith(written, chosen.chosen)) ??
              written,
          line: line,
          whole:
              read != null &&
              foodNameOfLine(written) != null &&
              SwappedDishService.isReplacedWhole(read),
        ),
      );
    }
    return rows;
  }

  /// Null when no row can be pointed out as the reason: a person's own
  /// "innehåller" on the recipe, say, is nothing a swap can answer.
  Future<DishAdaptation?> _adaptation(
    Recipe recipe,
    List<EntryVariant> variants,
    List<_Row> rows,
    Set<String> keys,
    UserAllergenPreferences avoided,
    List<PantryItem> pantry,
  ) async {
    final swaps = <SwappableRow>[];
    final blocked = <String>[];
    for (final row in rows) {
      if (!await _holds(row.now, keys)) continue;
      final options = row.whole
          ? await _options(recipe, row, keys, avoided, pantry)
          : const <SwapOption>[];
      if (options.isEmpty) {
        blocked.add(row.food);
      } else {
        swaps.add(
          SwappableRow(
            index: row.index,
            food: row.food,
            row: await _weighed(row),
            options: options,
          ),
        );
      }
    }
    if (swaps.isEmpty && blocked.isEmpty) return null;
    return DishAdaptation(
      keys: keys,
      rows: swaps,
      blocked: blocked,
      verdict: blocked.isNotEmpty
          ? AdaptedVerdict.contains
          : await judge(
              recipe,
              variants: variants,
              swaps: {for (final r in swaps) r.index: r.options.first.row},
              keys: keys,
            ),
    );
  }

  Future<bool> _holds(String row, Set<String> keys) async {
    final read = await _filter.lookup(row);
    if (read == null) return false;
    final allergens = keys.where(_isAllergen).toSet();
    if (SubstitutionSafetyFilter.readingOf(read, allergens)
        is IngredientAllergenContains) {
      return true;
    }
    final diets = SubstitutionSafetyFilter.dietsOf(read);
    return keys.any((k) => !_isAllergen(k) && diets[k] == TriState.contains);
  }

  /// The other foods the row itself offers, then the table's, that keep
  /// [keys] and hold nothing in [avoided]; what is at home goes first.
  /// [fromTableOnly] leaves out what the table does not offer, [apartOnly] what
  /// it does not say can be cooked for one portion.
  Future<List<SwapOption>> _options(
    Recipe recipe,
    _Row row,
    Set<String> keys,
    UserAllergenPreferences avoided,
    List<PantryItem> pantry, {
    bool fromTableOnly = false,
    bool apartOnly = false,
  }) async {
    final alternatives = row.line?.choice ?? const <ChoiceNames>[];
    final candidates = <String, IngredientSubstitution>{
      for (final a in alternatives)
        if (a.names.length == 1 && !apartOnly)
          a.label: IngredientSubstitution(name: a.label, ratio: 1),
    };
    final apart = <String>{};
    for (final food in row.line?.ingredients ?? const <IngredientData>[]) {
      for (final s in Substitutions.forFood(food.id)) {
        if (s.cookedApart) apart.add(s.name);
        if (apartOnly && !s.cookedApart) continue;
        candidates.putIfAbsent(s.name, () => s.suggestion);
      }
    }
    final now = foodNameOfLine(row.now)?.toLowerCase();
    final kept = await _filter.allowedFor(
      candidates: [
        for (final c in candidates.values)
          if (c.name.toLowerCase() != now) c,
      ],
      allergenKeys: {...avoided.trackedAllergens, ...keys.where(_isAllergen)},
      dietKeys: {
        ...avoided.trackedDietary.difference(DietaryConfig.hiddenFromUsers),
        ...keys.where((k) => !_isAllergen(k)),
      },
    );
    final options = <SwapOption>[];
    for (final c in kept) {
      final text =
          swappedIngredientLine(row.written, c) ??
          swappedIngredientLine(await _weighed(row), c);
      if (text == null || !fits(text)) continue;
      // Read back from the row, as a saved swap is (`SwappedRows.read`).
      final food = foodNameOfLine(text);
      if (fromTableOnly && (food == null || !Substitutions.offers(food))) {
        continue;
      }
      options.add(
        SwapOption(
          name: c.name,
          row: text,
          note: c.context,
          apart: apart.contains(c.name),
          atHome: RecipePantryCheck.allAtHome(
            recipe.copyWith(
              ingredients: [text],
              structuredIngredients: null,
              ingredientsNormalized: null,
            ),
            pantry,
          ),
        ),
      );
    }
    return List.unmodifiable(
      [
        ...options.where((o) => o.atHome),
        ...options.where((o) => !o.atHome),
      ].take(maxOptions),
    );
  }

  /// "4 kycklingfiléer" as "500 g kycklingfiléer" when a piece has a weight,
  /// since nothing but another counted food can take over a number of pieces.
  Future<String> _weighed(_Row row) async {
    if (!isCountedLine(row.written)) return row.written;
    final grams = await _gramsPerPiece(
      foodNameOfLine(row.written) ?? row.written,
    );
    return grams == null
        ? row.written
        : weighedIngredientLine(row.written, grams) ?? row.written;
  }
}

class _Row {
  const _Row({
    required this.index,
    required this.written,
    required this.now,
    required this.line,
    required this.whole,
  });

  final int index;
  final String written;

  /// The row as the dish is cooked now, with its swap or choice made.
  final String now;
  final IngredientLine? line;

  /// Swapping the row takes its food away: one food, or one of several
  /// offered in place of one another.
  final bool whole;

  /// The food to show: the first one of a choice.
  String get food =>
      line?.choice?.firstOrNull?.label ?? foodNameOfLine(written) ?? written;
}
