import 'package:flutter/foundation.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/utils/text/ingredient_swap.dart';

/// A ready-made adaptation with the options picked on it.
class AdaptationCard {
  AdaptationCard._(this.adaptation)
    : _picked = {for (final row in adaptation.rows) row.index: 0},
      _verdict = adaptation.verdict;

  final DishAdaptation adaptation;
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
  }) : _adaptations = adaptations,
       _avoided = avoided,
       _pantry = pantry,
       _search = search {
    for (final swap in ShownSwaps.of(recipe, variants)) {
      _own[swap.index] = OwnSwap._(swap.name, swap.row, 1);
    }
  }

  final Recipe recipe;

  /// The dish's variants as the sheet opened.
  final List<EntryVariant> variants;
  final DishAdaptations _adaptations;
  final Future<UserAllergenPreferences> Function() _avoided;
  final Future<List<PantryItem>> Function() _pantry;
  final Future<List<IngredientData>> Function(String query) _search;

  bool _disposed = false;
  bool _failed = false;
  List<AdaptationCard>? _first;
  List<AdaptationCard> _more = const [];
  List<SwappableRow>? _rows;
  final Map<int, OwnSwap> _own = {};

  /// Null while it is being worked out.
  List<AdaptationCard>? get first => _first;
  List<AdaptationCard> get more => _more;

  /// The swaps could not be worked out; the sheet says so.
  bool get failed => _failed;

  /// The rows "Välj själv" lists; null while they are read.
  List<SwappableRow>? get rows => _rows;

  OwnSwap? ownOn(int index) => _own[index];

  /// The chosen rows that differ from the dish as the sheet opened.
  Map<int, String> get ownSwaps {
    final before = _before;
    return {
      for (final MapEntry(key: index, value: swap) in _own.entries)
        if (before[index] != swap.row) index: swap.row,
    };
  }

  /// Rows that were swapped as the sheet opened and are the recipe's again.
  Set<int> get ownBack => _before.keys.toSet().difference(_own.keys.toSet());

  bool get ownChanged => ownSwaps.isNotEmpty || ownBack.isNotEmpty;

  Map<int, String> get _before => {
    for (final swap in ShownSwaps.of(recipe, variants)) swap.index: swap.row,
  };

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
      _first = [for (final a in offer.first) AdaptationCard._(a)];
      _more = [for (final a in offer.more) AdaptationCard._(a)];
      _changed();
      _rows = await _adaptations.rowsToSwap(
        recipe,
        variants: variants,
        avoided: avoided,
        pantry: pantry,
      );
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
      to / amountOfLine(swap._base)!.amount,
    );
    if (!DishAdaptations.fits(stepped.row)) return;
    _own[index] = stepped;
    _changed();
  }

  ({double amount, String unit})? _amountOn(int index) {
    final swap = _own[index];
    return swap == null || amountOfLine(swap._base) == null
        ? null
        : amountOfLine(swap.row);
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
