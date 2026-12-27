import 'package:flutter/foundation.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';
import 'package:butlery/utils/text/ingredient_swap.dart';

/// Which of the nameless people [offer] is among [offers], counted from 1:
/// two of them must not both read "en i hushållet". 1 for anyone named.
int nthNameless(PortionOffer offer, Iterable<PortionOffer?> offers) {
  String? nameless(PortionOffer? o) =>
      o == null || o.who.any((e) => e.isSelf || e.name != null)
      ? null
      : (o.who.map((e) => e.memberId).toList()..sort()).join(',');
  final wanted = nameless(offer);
  if (wanted == null) return 1;
  final seen = <String>{for (final o in offers) ?nameless(o)};
  final at = seen.toList().indexOf(wanted);
  return at < 0 ? 1 : at + 1;
}

/// A ready-made adaptation with the options picked on it.
class AdaptationCard {
  AdaptationCard._(this.adaptation, this._offer)
    : _picked = {for (final row in adaptation.rows) row.index: 0},
      _verdict = adaptation.verdict;

  final DishAdaptation adaptation;

  final PortionOffer? _offer;

  /// Whom the swaps can be made for alone; null when they are for the whole
  /// dish only, as when a picked food cannot be cooked apart.
  PortionOffer? get offer =>
      adaptation.rows.every((row) => pickedOn(row).apart) ? _offer : null;
  bool _forAll = false;

  /// "Alla" is picked, or there is nobody to make it for alone.
  bool get forAll => offer == null || _forAll;

  /// The needs each row is swapped for, when it is on some portions only.
  Map<int, Set<String>>? get portionFor => forAll ? null : offer!.needs;

  final Map<int, int> _picked;
  AdaptedVerdict? _verdict;
  int _asked = 0;

  /// Of the dish with the picked options; null while it is being read.
  AdaptedVerdict? get verdict => _verdict;

  /// A row of an adaptation always has an option; one without is in
  /// [DishAdaptation.blocked].
  SwapOption pickedOn(SwappableRow row) => row.options[_picked[row.index]!];

  Map<int, String> get swaps => {
    for (final row in adaptation.rows) row.index: pickedOn(row).row,
  };

  /// "Använd" can be pressed: every row has a swap, and the dish is read and
  /// holds none of what it was adapted for.
  bool get usable =>
      adaptation.blocked.isEmpty &&
      adaptation.rows.isNotEmpty &&
      _verdict != null &&
      _verdict != AdaptedVerdict.contains;
}

/// A food the person chose for a row, and how much of it.
class OwnSwap {
  const OwnSwap._(this.name, this._base, this._times);

  final String name;
  final String _base;
  final double _times;

  /// The whole new row.
  String get row =>
      DishAdaptations.rowWith(_base, name, times: _times) ?? _base;
}

/// The state of "Anpassa" for one dish (BUT-2488): the ready-made cards with
/// their picks, and "Välj själv". Saves nothing; the view hands [recipe]'s new
/// rows to the week or to cooking mode.
class AdaptDishViewModel extends ChangeNotifier {
  AdaptDishViewModel({
    required this.recipe,
    required this.variants,
    required DishAdaptations adaptations,
    required Future<UserAllergenPreferences> Function() avoided,
    required Future<List<PantryItem>> Function() pantry,
    required Future<List<IngredientData>> Function(String query) search,
    Future<PortionMeal?> Function()? meal,
  }) : _meal = meal,
       _adaptations = adaptations,
       _avoided = avoided,
       _pantry = pantry,
       _search = search {
    for (final swap in ShownSwaps.of(recipe, variants)) {
      _own[swap.index] = OwnSwap._(swap.name, swap.row, 1);
    }
    for (final v in SwappedRows.portionsIn(recipe, variants)) {
      final index = v.ingredientIndex;
      final own = _own[index];
      if (own != null && (own.row != v.chosen || !_needs.containsKey(index))) {
        _mixed.add(index);
        continue;
      }
      _own[index] = OwnSwap._(
        foodNameOfLine(v.chosen) ?? v.chosen,
        v.chosen,
        1,
      );
      (_needs[index] ??= {}).add(v.reasonKey!);
    }
    _before = {
      for (final MapEntry(:key, :value) in _own.entries) key: value.row,
    };
  }

  final Recipe recipe;

  /// The dish's variants as the sheet opened.
  final List<EntryVariant> variants;
  final DishAdaptations _adaptations;
  final Future<UserAllergenPreferences> Function() _avoided;
  final Future<List<PantryItem>> Function() _pantry;

  /// Who eats the dish, where a swap may be on one person's portion.
  final Future<PortionMeal?> Function()? _meal;
  final Future<List<IngredientData>> Function(String query) _search;

  bool _disposed = false;
  bool _failed = false;
  List<AdaptationCard>? _first;
  List<AdaptationCard> _more = const [];
  List<SwappableRow>? _rows;
  final Map<int, OwnSwap> _own = {};
  late final Map<int, String> _before;

  /// The needs of each row that is swapped on one person's portion.
  final Map<int, Set<String>> _needs = {};

  /// Rows cooked in more than two ways. One new food there would change
  /// somebody else's, so they can only be taken off.
  final Set<int> _mixed = {};
  PortionMeal? _eating;

  /// Null while it is being worked out.
  List<AdaptationCard>? get first => _first;
  List<AdaptationCard> get more => _more;

  /// [nthNameless] of [offer] over every card.
  int nthOf(PortionOffer offer) => nthNameless(offer, [
    for (final card in [...?_first, ..._more]) card._offer,
  ]);

  /// The swaps could not be worked out; the sheet says so.
  bool get failed => _failed;

  /// The rows "Välj själv" lists; null while they are read.
  List<SwappableRow>? get rows => _rows;

  /// [ownSwaps]' rows that stay on one person's portion.
  Map<int, Set<String>>? get ownPortionFor {
    final kept = {
      for (final index in ownSwaps.keys) index: ?_needs[index],
    };
    return kept.isEmpty ? null : kept;
  }

  /// How much of a row those who avoid one of [needs] eat.
  double _partFor(Set<String> needs) {
    final meal = _eating;
    if (meal == null) return 1;
    return _partOf(meal.eaters.where((e) => needs.any(e.avoids)).length);
  }

  double _partOf(int who) {
    final meal = _eating;
    final written = recipe.portions ?? 0;
    return meal == null ||
            written < 1 ||
            who < 1 ||
            who >= meal.people ||
            who >= meal.cooked
        ? 1
        : who / written;
  }

  double _partAt(int index) => switch (_needs[index]) {
    final needs? => _partFor(needs),
    null => 1,
  };

  static String _part(String row, double part) {
    final food = foodNameOfLine(row);
    return part == 1 || food == null
        ? row
        : DishAdaptations.rowWith(row, food, times: part) ?? row;
  }

  /// [row], the one at [index], as much of it as the swap there is for.
  String partAt(int index, String row) => _part(row, _partAt(index));

  /// [row] as much of it as [card]'s swaps are for.
  String partOn(AdaptationCard card, String row) =>
      card.forAll ? row : _part(row, _partOf(card.offer!.who.length));

  OwnSwap? ownOn(int index) => _own[index];

  /// The chosen rows that differ from the dish as the sheet opened.
  Map<int, String> get ownSwaps => {
    for (final MapEntry(key: index, value: swap) in _own.entries)
      if (_before[index] != swap.row) index: swap.row,
  };

  /// Rows that were swapped as the sheet opened and are the recipe's again.
  Set<int> get ownBack => _before.keys.toSet().difference(_own.keys.toSet());

  bool get ownChanged => ownSwaps.isNotEmpty || ownBack.isNotEmpty;

  Future<void> load() async {
    try {
      final avoided = await _avoided();
      final pantry = await _pantryOrNone();
      final offer = await _adaptations.offersFor(
        recipe,
        variants: variants,
        avoided: avoided,
        pantry: pantry,
      );
      final meal = _eating = await _meal?.call();
      Future<List<AdaptationCard>> cards(List<DishAdaptation> all) async => [
        for (final a in all)
          AdaptationCard._(
            a,
            meal == null || a.rows.isEmpty || a.blocked.isNotEmpty
                ? null
                : await _adaptations.portionOffer(
                    recipe,
                    keys: a.keys,
                    rows: [for (final row in a.rows) row.index],
                    meal: meal,
                  ),
          ),
      ];
      final first = await cards(offer.first);
      _more = await cards(offer.more);
      _first = first;
      _changed();
      final rows = await _adaptations.rowsToSwap(
        recipe,
        variants: variants,
        avoided: avoided,
        pantry: pantry,
      );
      _rows = [
        for (final row in rows)
          if (!_mixed.contains(row.index)) row,
      ];
    } catch (e) {
      AppLogger.warning(
        'Could not work out a dish\'s swaps (${e.runtimeType})',
        'AdaptDishViewModel',
      );
      _failed = true;
      _first ??= const [];
      _rows ??= const [];
    }
    _changed();
  }

  /// Only "finns hemma" hangs on the pantry, so a failed read takes nothing
  /// else away.
  Future<List<PantryItem>> _pantryOrNone() async {
    try {
      return await _pantry();
    } catch (_) {
      return const [];
    }
  }

  /// [option] on [row] of [card]. The dish is judged again, since an option
  /// can be known where another is not.
  Future<void> pick(
    AdaptationCard card,
    SwappableRow row,
    SwapOption option,
  ) async {
    final at = row.options.indexOf(option);
    if (at < 0 || card._picked[row.index] == at) return;
    card
      .._picked[row.index] = at
      .._verdict = null;
    final asked = ++card._asked;
    _changed();
    final verdict = await _adaptations.judge(
      recipe,
      variants: variants,
      swaps: card.swaps,
      keys: card.adaptation.keys,
    );
    if (asked != card._asked) return;
    card._verdict = verdict;
    _changed();
  }

  /// "Bara Elsa" or "Alla" on [card].
  void setForAll(AdaptationCard card, {required bool forAll}) {
    if (card.offer == null || card._forAll == forAll) return;
    card._forAll = forAll;
    _changed();
  }

  /// Whether [name] can take the food's place on [row] and be stored.
  bool canChoose(SwappableRow row, String name) {
    final made = DishAdaptations.rowWith(row.row, name);
    return made != null && DishAdaptations.fits(made);
  }

  /// A food from the search, in the recipe's amount.
  void chooseFood(SwappableRow row, String name) {
    if (canChoose(row, name)) _choose(row.index, OwnSwap._(name, row.row, 1));
  }

  /// One of the table's suggestions, in the amount it is used in.
  void chooseOption(SwappableRow row, SwapOption option) =>
      _choose(row.index, OwnSwap._(option.name, option.row, 1));

  void _choose(int index, OwnSwap swap) {
    _own[index] = swap;
    _changed();
  }

  /// "Som i receptet".
  void useRecipeFood(int index) {
    if (_own.remove(index) != null) _changed();
  }

  /// Whether the amount on [index] can be stepped, and [stepAmount] down.
  bool canStep(int index) => _amountOn(index) != null;
  bool canStepDown(int index) {
    final now = _amountOn(index);
    return now != null && now.amount - _stepFor(now) > 0;
  }

  void stepAmount(int index, {required bool up}) {
    final now = _amountOn(index);
    final swap = _own[index];
    if (now == null || swap == null || !up && !canStepDown(index)) return;
    final to = now.amount + (up ? _stepFor(now) : -_stepFor(now));
    final stepped = OwnSwap._(
      swap.name,
      swap._base,
      to / _partAt(index) / amountOfLine(swap._base)!.amount,
    );
    if (!DishAdaptations.fits(stepped.row)) return;
    _own[index] = stepped;
    _changed();
  }

  ({double amount, String unit})? _amountOn(int index) {
    final swap = _own[index];
    return swap == null || amountOfLine(swap._base) == null
        ? null
        : amountOfLine(partAt(index, swap.row));
  }

  static double _stepFor(({double amount, String unit}) now) =>
      switch (now.unit) {
        'g' || 'gram' || 'ml' => now.amount > 100 ? 50 : 10,
        'dl' || 'kg' || 'l' || 'liter' => 0.5,
        _ => now.amount > 1 ? 1 : 0.5,
      };

  /// The pantry, for "finns hemma" on a searched food.
  Future<List<PantryItem>> pantry() => _pantryOrNone();

  /// Foods for [query]. Nothing for an empty one.
  Future<List<IngredientData>> search(String query) async =>
      query.trim().isEmpty ? const [] : _search(query.trim());

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
