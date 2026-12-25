import 'package:butlery/core/utils/season_utils.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/menu/novelty_wish.dart';
import 'package:butlery/models/menu/thrift_wish.dart';
import 'package:butlery/services/menu/dish_familiarity.dart';
import 'package:butlery/services/menu/menu_draw.dart';
import 'package:butlery/services/menu/menu_scoring.dart';

/// Why a dish was among the week's suggestions, as far as the picker's own
/// signals can prove it (BUT-2523). A reason is only listed when the signal
/// that tilted the draw is present for that dish, so absence means "chance".
enum MenuPickReason {
  cheap,
  safeCard,
  brandNew,
  notRecent,
  seasonal,
  familyFavourite,
  pantry,
}

/// What the last generation knew, kept so the screen can explain a dish
/// without reading anything again.
class MenuPickSignals {
  const MenuPickSignals({
    required this.recentIds,
    required this.recentKnown,
    required this.context,
    required this.seasonTag,
    this.novelty = NoveltyWish.none,
    this.thrift = ThriftWish.none,
  });

  final Set<String> recentIds;

  /// False when the earlier weeks could not be read: then "not on the menu
  /// lately" is unknown and must not be claimed.
  final bool recentKnown;
  final MenuScoringContext context;
  final String seasonTag;

  /// What the wish said about cooked and uncooked dishes.
  final NoveltyWish novelty;

  /// What the wish said about cheap dishes.
  final ThriftWish thrift;

  static MenuPickSignals now({
    required Set<String> recentIds,
    required bool recentKnown,
    required MenuScoringContext context,
    NoveltyWish novelty = NoveltyWish.none,
    ThriftWish thrift = ThriftWish.none,
  }) => MenuPickSignals(
    recentIds: recentIds,
    recentKnown: recentKnown,
    context: context,
    seasonTag: SeasonUtils.currentSeasonTag(),
    novelty: novelty,
    thrift: thrift,
  );
}

abstract final class MenuPickReasons {
  /// Pantry overlap at or above this share of the recipe counts as "you have
  /// it at home".
  static const double pantryThreshold = 0.5;

  /// Family average at or above this counts as a household favourite.
  static const double favouriteThreshold = 4.0;

  static List<MenuPickReason> forRecipe(
    Recipe recipe,
    MenuPickSignals signals,
  ) {
    final reasons = <MenuPickReason>[
      if (!signals.thrift.isNone && MenuDraw.isCheap(recipe))
        MenuPickReason.cheap,
      ...switch (DishFamiliarities.of(
        recipe,
        eatenIds: signals.context.eatenIds,
      )) {
        DishFamiliarity.safe => const [MenuPickReason.safeCard],
        // Unread weeks may hold the dish, so "new" is not known.
        DishFamiliarity.fresh when signals.recentKnown => const [
          MenuPickReason.brandNew,
        ],
        _ => const <MenuPickReason>[],
      },
    ];
    if (signals.recentKnown && !signals.recentIds.contains(recipe.id)) {
      reasons.add(MenuPickReason.notRecent);
    }
    final tags = recipe.tagResult?.tags;
    if (tags != null && tags.contains(signals.seasonTag)) {
      reasons.add(MenuPickReason.seasonal);
    }
    final familyAvg = recipe.core.familyAverage;
    if (familyAvg != null &&
        (recipe.core.familyRatingCount ?? 0) > 0 &&
        familyAvg >= favouriteThreshold) {
      reasons.add(MenuPickReason.familyFavourite);
    }
    final overlap = signals.context.pantryMatchByRecipeId[recipe.id] ?? 0.0;
    if (overlap >= pantryThreshold) reasons.add(MenuPickReason.pantry);
    return reasons;
  }
}
