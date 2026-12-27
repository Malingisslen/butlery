import 'dart:math';

import 'package:clock/clock.dart';

import 'package:butlery/core/utils/season_utils.dart';
import 'package:butlery/models/menu/novelty_wish.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/dish_familiarity.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:butlery/services/menu/parser/thrift_reader.dart';
import 'package:butlery/services/menu/protein_category.dart';
import 'package:butlery/services/menu/shared_fresh_foods.dart';
import 'package:butlery/services/tagging/config/cuisine_config.dart';

/// The random draw behind one week suggestion (BUT-2537).
///
/// Every pick goes in tiers: dishes from the best tier the pool holds are
/// drawn by weight, and a lower tier is touched only when the one above is
/// empty. That is what keeps brand new dishes to [NoveltyWish.cap] a week
/// without ever leaving a day empty. The pool is already what was demanded,
/// so a tier never decides whether a dish may be eaten.
///
/// One instance covers one suggestion, since the limit is counted over all
/// its meals.
class MenuDraw {
  MenuDraw({
    required Random random,
    Set<String> recentlyUsedIds = const {},
    MenuScoringContext context = MenuScoringContext.empty,
    NoveltyWish wish = NoveltyWish.none,
  }) : _random = random,
       _recentlyUsedIds = recentlyUsedIds,
       _context = context,
       _wish = wish,
       _seasonTag = SeasonUtils.currentSeasonTag(),
       _foodCounts = {...context.foodsInWeek};

  final Random _random;
  final Set<String> _recentlyUsedIds;
  final MenuScoringContext _context;
  final NoveltyWish _wish;
  final String _seasonTag;

  int _freshDrawn = 0;

  /// How many dishes of the week hold each fresh food, the drawn ones
  /// counted.
  final Map<String, int> _foodCounts;

  /// Whether any dish of this suggestion was to be cheap, so the swaps for
  /// variety never trade a cheap dish for a dearer one.
  bool _cheapAsked = false;

  static const int _asked = -10;
  static const int _first = 0;
  static const int _overDefaultCap = 10;
  static const int _recent = 20;
  // "Högst en ny" said out loud: a dish from last week comes before a second.
  static const int _overAskedCap = 25;
  static const int _unwanted = 30;
  static const int _notPreferred = 100;
  // Above every sum of the tiers, so the group decides first.
  static const int _perGroup = 1000;

  static const int _recentlyCookedDays = 30;

  static bool isCheap(Recipe r) =>
      r.tagResult?.tags.contains(cheapTag) ?? false;

  /// Where a dish of [tier] goes when cheap ones are wanted: a cheap dish
  /// from last week before an ordinary one, and among dishes as far down as
  /// each other the cheap one first. Safe cards go before cheap ones when the
  /// wish asks for both.
  int _cheapTier(int tier, Recipe r) {
    final recent = _wish.safeOnly ? _overDefaultCap : _recent;
    if (isCheap(r)) return tier == recent ? _first + 1 : tier;
    return switch (tier) {
      _asked => _asked + 5,
      _first => _first + 5,
      _overDefaultCap => _overDefaultCap + 2,
      _recent => _wish.safeOnly ? _recent + 2 : _recent,
      _overAskedCap => _overAskedCap + 1,
      _ => tier,
    };
  }

  DishFamiliarity _kindOf(Recipe r) =>
      DishFamiliarities.of(r, eatenIds: _context.eatenIds);

  bool _isFresh(Recipe r) => _kindOf(r) == DishFamiliarity.fresh;

  bool _isPreferred(Recipe r) {
    if (_wish.favourites && !r.isFavorite) return false;
    if (_wish.recentCooked) {
      final cooked = r.lastCookedAt;
      return cooked != null &&
          clock.now().difference(cooked).inDays < _recentlyCookedDays;
    }
    return true;
  }

  /// Beside another week of the same wish (BUT-2548) a dish not in it goes
  /// before one that is, whatever else was wished, and one someone dislikes
  /// last. Zero for every dish when only one week is filled.
  int _groupOf(Recipe r) {
    final repeats = _context.repeatRecipeIds;
    if (repeats.isEmpty) return 0;
    if (_isUnwanted(r)) return 2;
    return repeats.contains(r.id) ? 1 : 0;
  }

  bool _isUnwanted(Recipe r) =>
      _kindOf(r) == DishFamiliarity.disliked ||
      _context.dislikedRecipeIds.contains(r.id);

  int _tierOf(Recipe r, {required int freshDrawn, required bool cheap}) {
    final tier = _noveltyTier(r, freshDrawn);
    return _groupOf(r) * _perGroup +
        (cheap ? _cheapTier(tier, r) : tier) +
        (_isPreferred(r) ? 0 : _notPreferred);
  }

  int _noveltyTier(Recipe r, int freshDrawn) {
    if (_isUnwanted(r)) return _unwanted;
    final isFresh = _isFresh(r);
    final inWeek = _context.freshInWeek + _context.freshInMenu + freshDrawn;
    if (isFresh &&
        (_wish.preferFresh ||
            _context.freshInMenu + freshDrawn < _wish.minFresh)) {
      return _asked;
    }
    final isRecent = _recentlyUsedIds.contains(r.id);
    if (_wish.safeOnly) {
      if (isFresh) return _recent;
      return isRecent ? _overDefaultCap : _first;
    }
    final overCap = isFresh && inWeek >= _wish.cap;
    if (isRecent) return overCap ? _overAskedCap : _recent;
    if (!overCap) return _first;
    return _wish.maxFresh == null ? _overDefaultCap : _overAskedCap;
  }

  /// The dishes of [pool] in the best tier it holds.
  List<Recipe> firstChoices(List<Recipe> pool, {bool cheap = false}) =>
      _bestTier(pool, freshDrawn: _freshDrawn, cheap: cheap);

  List<Recipe> _bestTier(
    List<Recipe> pool, {
    required int freshDrawn,
    required bool cheap,
  }) {
    if (pool.isEmpty) return const [];
    final tiers = [
      for (final r in pool) _tierOf(r, freshDrawn: freshDrawn, cheap: cheap),
    ];
    final best = tiers.reduce(min);
    return [
      for (final (i, r) in pool.indexed)
        if (tiers[i] == best) r,
    ];
  }

  /// Draws up to [count] dishes from [pool], tier by tier and by weight
  /// within a tier. With [cheap] the cheap ones go first, and dishes that
  /// share fresh food are preferred more strongly.
  List<Recipe> select(List<Recipe> pool, int count, {bool cheap = false}) {
    if (cheap) _cheapAsked = true;
    final available = [...pool];
    final selected = <Recipe>[];
    while (selected.length < count && available.isNotEmpty) {
      final chosen = _pick(firstChoices(available, cheap: cheap), cheap: cheap);
      available.remove(chosen);
      selected.add(chosen);
      _count(chosen, 1);
    }
    return selected;
  }

  void _count(Recipe r, int by) {
    if (_isFresh(r)) _freshDrawn += by;
    SharedFreshFoods.add(_foodCounts, _context.freshFoodsById[r.id], by);
  }

  /// A dish that needs a swap gives way to those in [candidates] that fit as
  /// written and weigh as much.
  Recipe _pick(List<Recipe> candidates, {required bool cheap}) {
    final pick = _weightedPick(candidates, cheap: cheap);
    if (!_isSwapped(pick)) return pick;
    final weight = _weight(pick, cheap: cheap);
    final asWritten = [
      for (final r in candidates)
        if (!_isSwapped(r) && _weight(r, cheap: cheap) >= weight) r,
    ];
    return asWritten.isEmpty ? pick : _weightedPick(asWritten, cheap: cheap);
  }

  bool _isSwapped(Recipe r) => _context.swappedIds.contains(r.id);

  Recipe _weightedPick(List<Recipe> candidates, {required bool cheap}) {
    final weights = [for (final r in candidates) _weight(r, cheap: cheap)];
    var pick = _random.nextDouble() * weights.fold(0.0, (sum, w) => sum + w);
    for (final (i, weight) in weights.indexed) {
      pick -= weight;
      if (pick <= 0) return candidates[i];
    }
    return candidates.first;
  }

  double _weight(Recipe r, {required bool cheap}) =>
      weightOf(
        r,
        seasonTag: _seasonTag,
        recentlyUsedIds: _recentlyUsedIds,
        context: _context,
      ) *
      shareFactor(r, cheap: cheap);

  /// What a dish gains by using the rest of a fresh food another dish of the
  /// week holds.
  double shareFactor(Recipe r, {required bool cheap}) =>
      SharedFreshFoods.makesAPair(_context.freshFoodsById[r.id], _foodCounts)
      ? (cheap ? SharedFreshFoods.strongNudge : SharedFreshFoods.nudge)
      : 1;

  /// Modest rating boost ceiling: a 5★ recipe gets at most this multiplier,
  /// an unrated one 1.0. Smaller than the season boost (1.5) on purpose, so
  /// ratings nudge but never dominate recency.
  static const double maxRatingBoost = 1.4;

  /// Down-weight for a dish in a recent weekly plan (BUT-1318). A decay, so
  /// it can still be picked when the pool is thin.
  static const double _recentUseDecay = 0.15;

  static const int _maxDays = 90;

  /// A dish with no cook date sits in the middle, neither as due as one not
  /// cooked for three months nor as fresh in memory as yesterday's.
  static const int _daysWithoutDate = 45;

  /// Weight = days since last cooked, 1 to 90, times the season (1.5), rating
  /// (up to [maxRatingBoost]), personalisation ([MenuScoringContext]) and
  /// recent-use factors. Always above zero.
  static double weightOf(
    Recipe recipe, {
    required String seasonTag,
    Set<String> recentlyUsedIds = const {},
    MenuScoringContext context = MenuScoringContext.empty,
  }) {
    final lastCooked = recipe.lastCookedAt;
    final days = lastCooked == null
        ? _daysWithoutDate
        : clock.now().difference(lastCooked).inDays.clamp(1, _maxDays);

    var weight = days.toDouble();
    if (recipe.tagResult?.tags.contains(seasonTag) ?? false) weight *= 1.5;
    weight *= _ratingMultiplier(recipe);
    weight *= context.multiplierFor(recipe);
    if (recentlyUsedIds.contains(recipe.id)) weight *= _recentUseDecay;
    return weight;
  }

  /// Linear in the average rating: 1★ → 1.0, 5★ → [maxRatingBoost]. The
  /// household's own average goes before the public or personal rating.
  static double _ratingMultiplier(Recipe recipe) {
    final familyAvg = recipe.core.familyAverage;
    final familyCount = recipe.core.familyRatingCount ?? 0;
    final byFamily = familyAvg != null && familyCount > 0;
    final rating = byFamily ? familyAvg : recipe.core.rating;
    final count = byFamily ? familyCount : recipe.core.ratingCount ?? 0;
    if (rating == null || count <= 0) return 1.0;
    final fraction = (rating.clamp(1.0, 5.0) - 1.0) / 4.0;
    return 1.0 + fraction * (maxRatingBoost - 1.0);
  }

  /// Most recipes of one category allowed in a single generated week, per
  /// dimension (cuisine, protein).
  static const int _maxPerCategory = 2;

  /// Each maps a recipe to its category, or null for no signal, which leaves
  /// it unconstrained.
  static final List<String? Function(Recipe)> _dimensions = [
    CuisineConfig.extractCuisineTag,
    ProteinCategory.categoryOf,
  ];

  /// [selected] with extras of a cuisine or protein category (more than
  /// [_maxPerCategory], BUT-359 and BUT-1324) swapped for another dish of
  /// [fullPool], keeping what the novelty wish and limit decided.
  ///
  /// Both dimensions are checked on every swap: a cuisine pass and a protein
  /// pass run one after the other can undo each other. Every accepted swap
  /// takes a recipe from an over-full category and creates no new one, so
  /// the loop converges; the iteration cap is a guard. When the pool cannot
  /// satisfy both, the best achievable selection is kept.
  List<Recipe> diversify(
    List<Recipe> selected,
    List<Recipe> fullPool, {
    required Set<String> usedIds,
    bool Function(Recipe outgoing, Recipe candidate)? keepsDemands,
  }) {
    if (selected.length <= _maxPerCategory) return selected;

    final result = [...selected];
    final resultIds = {for (final r in result) r.id, ...usedIds};

    final maxIterations = result.length * _dimensions.length * 2;
    for (var n = 0; n < maxIterations; n++) {
      final counts = _countCategories(result);
      var changed = false;
      for (final (i, outgoing) in result.indexed) {
        if (!_isOverfull(outgoing, counts)) continue;
        final replacement = _findBalancedReplacement(
          [
            for (final c in fullPool)
              if (!resultIds.contains(c.id) &&
                  (keepsDemands?.call(outgoing, c) ?? true) &&
                  _keepsNovelty(outgoing, c))
                c,
          ],
          outgoing,
          counts,
        );
        if (replacement == null) continue;

        resultIds.remove(outgoing.id);
        resultIds.add(replacement.id);
        _count(outgoing, -1);
        _count(replacement, 1);
        result[i] = replacement;
        changed = true;
        break; // Restart the scan with updated counts.
      }
      if (!changed) break;
    }
    return result;
  }

  static List<Map<String, int>> _countCategories(List<Recipe> recipes) => [
    for (final categoryOf in _dimensions)
      recipes.fold(<String, int>{}, (counts, r) {
        final key = categoryOf(r);
        if (key != null) counts[key] = (counts[key] ?? 0) + 1;
        return counts;
      }),
  ];

  static bool _isOverfull(Recipe r, List<Map<String, int>> counts) {
    for (final (d, categoryOf) in _dimensions.indexed) {
      if ((counts[d][categoryOf(r)] ?? 0) > _maxPerCategory) return true;
    }
    return false;
  }

  /// Whether swapping [outgoing] for [candidate] leaves the week within the
  /// limit on brand new dishes and as close to the wish as it was.
  bool _keepsNovelty(Recipe outgoing, Recipe candidate) {
    if (_groupOf(candidate) > _groupOf(outgoing)) return false;
    if (_isPreferred(outgoing) && !_isPreferred(candidate)) return false;
    if (_cheapAsked && isCheap(outgoing) && !isCheap(candidate)) return false;
    final before = _noveltyTier(outgoing, _freshDrawn - _freshOf(outgoing));
    final after = _noveltyTier(candidate, _freshDrawn - _freshOf(outgoing));
    // A dish from last week may still break up a cluster of three; a dish
    // someone dislikes or one new too many may not.
    return after <= before ||
        (before >= _first && after == _recent && !_wish.safeOnly);
  }

  int _freshOf(Recipe r) => _isFresh(r) ? 1 : 0;

  /// The best dish whose categories create no new cluster in any dimension,
  /// counted as if [outgoing] were already out: it frees a place in each of
  /// its own categories (BUT-1457).
  Recipe? _findBalancedReplacement(
    List<Recipe> pool,
    Recipe outgoing,
    List<Map<String, int>> counts,
  ) {
    bool clusters(Recipe r) {
      for (final (d, categoryOf) in _dimensions.indexed) {
        final key = categoryOf(r);
        if (key == null) continue;
        final freed = categoryOf(outgoing) == key ? 1 : 0;
        if ((counts[d][key] ?? 0) - freed >= _maxPerCategory) return true;
      }
      return false;
    }

    final candidates = _bestTier(
      [
        for (final r in pool)
          if (!clusters(r)) r,
      ],
      freshDrawn: _freshDrawn - _freshOf(outgoing),
      cheap: _cheapAsked,
    );
    // Its foods leave with it, so they are no reason to pick the next dish.
    final outgoingFoods = _context.freshFoodsById[outgoing.id];
    SharedFreshFoods.add(_foodCounts, outgoingFoods, -1);
    Recipe? best;
    var bestWeight = -1.0;
    for (final recipe in candidates) {
      final weight = _weight(recipe, cheap: _cheapAsked);
      if (weight > bestWeight ||
          (weight == bestWeight && _isSwapped(best!) && !_isSwapped(recipe))) {
        bestWeight = weight;
        best = recipe;
      }
    }
    SharedFreshFoods.add(_foodCounts, outgoingFoods);
    return best;
  }
}
