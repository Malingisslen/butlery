import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/cache/lru_map.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/services/cooking/substitution_safety_filter.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/utils/text/ingredient_swap.dart';

/// Works out what a week's dish contains with its swaps made (BUT-2488), with
/// the registry and the tagger the recipe itself was read with, and keeps the
/// answers in memory. Writes nothing.
class SwappedDishService extends BaseService implements SwapReader {
  SwappedDishService({
    required IngredientLookupService? Function() lookup,
    required TaggingService? Function() tagging,
    required String? Function() currentUserId,
  }) : _lookup = lookup,
       _tagging = tagging,
       _currentUserId = currentUserId;

  final IngredientLookupService? Function() _lookup;
  final TaggingService? Function() _tagging;
  final String? Function() _currentUserId;

  /// Four weeks of dishes at three meals a day, and the dishes one suggestion
  /// tries with a swap.
  static const int _maxReadings = 160;

  /// A failed or open reading is tried again after this, on the next ask.
  static const Duration retryAfter = Duration(minutes: 1);

  /// A settled one is worked out again after this, since the registry and the
  /// person's own ingredients can change while the app is open.
  static const Duration refreshAfter = Duration(minutes: 10);

  final LruMap<String, _Kept> _kept = LruMap(maxSize: _maxReadings);
  int _loading = 0;
  bool _changed = false;

  @override
  String get serviceName => 'SwappedDishService';

  @override
  Future<void> onInitialize() async => SwappedDish.readAs(this);

  @override
  Future<void> onDispose() async => SwappedDish.readAs(null);

  @override
  SwapReading? readingFor(Recipe recipe, Map<int, String> swaps) =>
      _keptFor(recipe, swaps).reading;

  @override
  Future<void> ready(Recipe recipe, Map<int, String> swaps) async =>
      _keptFor(recipe, swaps).pending;

  _Kept _keptFor(Recipe recipe, Map<int, String> swaps) {
    // Whose own ingredients the lookup reads is part of the answer.
    final uid = _currentUserId();
    final key = jsonEncode([
      uid,
      recipe.id,
      recipe.hasMissingParts,
      recipe.tagResult?.generatedAt.millisecondsSinceEpoch,
      recipe.core.ingredients,
      for (final e in swaps.entries) [e.key, e.value],
    ]);
    final kept = _kept[key] ??= _Kept();
    final at = kept.readAt;
    final keepFor = (kept.reading?.settled ?? false)
        ? refreshAfter
        : retryAfter;
    if (kept.pending == null &&
        (at == null || clock.now().difference(at).abs() >= keepFor)) {
      final loading = _load(kept, recipe, swaps, uid);
      kept.pending = loading;
      unawaited(loading.whenComplete(() => kept.pending = null));
    }
    return kept;
  }

  Future<void> _load(
    _Kept kept,
    Recipe recipe,
    Map<int, String> swaps,
    String? uid,
  ) async {
    _loading++;
    final reading = await executeServiceOperation(
      () => _read(recipe, swaps, uid),
      operationName: 'Read a swapped dish',
      requiresAuth: false,
    );
    kept.readAt = clock.now();
    _loading--;
    if (!_same(kept.reading, reading)) _changed = true;
    kept.reading = reading;
    // One signal for a week of dishes, since every view of a verdict redraws.
    if (_loading == 0 && _changed) {
      _changed = false;
      CorrectionTrust.notifyChanged();
    }
  }

  static bool _same(SwapReading? a, SwapReading? b) => a == null || b == null
      ? identical(a, b)
      : a.settled == b.settled && a.result == b.result;

  Future<SwapReading?> _read(
    Recipe recipe,
    Map<int, String> swaps,
    String? uid,
  ) async {
    final lookup = _lookup();
    final tagging = _tagging();
    if (lookup == null || tagging == null) return null;
    final rows = List<String>.of(recipe.core.ingredients);
    final alsoThere = <String>[];
    final swappedOut = <String>[];
    var settled = true;
    for (final MapEntry(key: index, value: substitute) in swaps.entries) {
      final before = await lookup.lookupFromRaw([rows[index]], userId: uid);
      final after = await lookup.lookupFromRaw([substitute], userId: uid);
      if (!_isOneFood(after) ||
          !SubstitutionSafetyFilter.readsWholeName(
            after,
            foodNameOfLine(substitute) ?? substitute,
          )) {
        settled = false;
      }
      // "2 dl grädde och 50 g smör" does not say which food was swapped, so
      // the row stays. Added after the loop, since swaps go by row index.
      // The title and steps may still name the food the swap replaced.
      (isReplacedWhole(before) ? swappedOut : alsoThere).add(rows[index]);
      rows[index] = substitute;
    }
    rows.addAll(alsoThere);
    final result = await tagging.readTags(
      recipe.copyWith(
        ingredients: rows,
        structuredIngredients: null,
        ingredientsNormalized: null,
        tagResult: null,
        tagOverrides: null,
      ),
      swappedOut: swappedOut,
    );
    // A run that was cut short says nothing the dish can be free by, and the
    // recipe's own CONTAINS is worth more than a floor of unknowns.
    if (result == null || result.isPartial || result.needsRetagging) {
      return null;
    }
    if (_currentUserId() != uid) return null;
    return SwapReading(rows: rows, result: result, settled: settled);
  }

  static bool _isOneFood(IngredientLookupResult read) =>
      read.lines.length == 1 &&
      read.lines.single.known &&
      read.lines.single.names.length == 1;

  /// A row of one food, or one that offers foods in place of one another.
  static bool isReplacedWhole(IngredientLookupResult read) =>
      _isOneFood(read) ||
      read.lines.length == 1 &&
          read.lines.single.known &&
          read.lines.single.choice != null;
}

class _Kept {
  SwapReading? reading;
  DateTime? readAt;

  /// The reading under way, or null.
  Future<void>? pending;
}
