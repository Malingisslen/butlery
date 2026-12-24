/// What a menu wish says about cooked and uncooked dishes ("säkra kort",
/// "något nytt", "högst en ny", "favoriter"). Always a wish, never a demand:
/// when the recipes run out the week is filled with other dishes.
library;

import 'dart:math' as math;

class NoveltyWish {
  const NoveltyWish({
    this.minFresh = 0,
    this.maxFresh,
    this.safeOnly = false,
    this.safeCount,
    this.preferFresh = false,
    this.favourites = false,
    this.recentCooked = false,
  });

  static const none = NoveltyWish();

  /// Brand new dishes in a week nobody said anything about (Malin 2026-12-05).
  static const defaultMaxFresh = 2;

  /// "något nytt" asks for one, "två nya rätter" for two.
  final int minFresh;

  /// "högst en ny"; null when the wish names no limit.
  final int? maxFresh;

  /// "säkra kort", "inget nytt".
  final bool safeOnly;

  /// How many of the dishes were to be safe cards, when the wish says so for
  /// some of them only ("varav 3 säkra kort"); null means all.
  final int? safeCount;

  /// "bara nytt".
  final bool preferFresh;

  final bool favourites;

  /// "senaste": dishes cooked in the last month.
  final bool recentCooked;

  /// How many brand new dishes the week takes before the rest wait for last.
  int get cap => math.max(maxFresh ?? defaultMaxFresh, minFresh);

  bool get isNone =>
      minFresh == 0 &&
      maxFresh == null &&
      !safeOnly &&
      !preferFresh &&
      !favourites &&
      !recentCooked;
}
