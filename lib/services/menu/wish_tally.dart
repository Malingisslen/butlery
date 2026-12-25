import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/dish_familiarity.dart';
import 'package:butlery/services/menu/menu_draw.dart';
import 'package:butlery/services/menu/menu_pick_reasons.dart';

/// What a wish asked for and the suggestion fell short of, each its own count.
typedef WishTallies = ({WishTally? safe, WishTally? cheap});

/// How far a suggestion came toward what the wish asked of its dishes:
/// [met] of [of]. Only made when the wish fell short.
class WishTally {
  const WishTally({required this.met, required this.of});

  final int met;
  final int of;

  /// The safe cards among [dishes], counted from the dishes as they are now,
  /// so a swap moves the number. Null when the wish did not ask for them or
  /// got them all.
  static WishTally? safeCards(
    Iterable<Recipe> dishes,
    MenuPickSignals? signals,
  ) {
    final wish = signals?.novelty;
    if (signals == null || wish == null || !wish.safeOnly) return null;
    var total = 0;
    var safe = 0;
    var fresh = 0;
    for (final dish in dishes) {
      total++;
      switch (DishFamiliarities.of(dish, eatenIds: signals.context.eatenIds)) {
        case DishFamiliarity.safe:
          safe++;
        case DishFamiliarity.fresh:
          fresh++;
        case DishFamiliarity.disliked:
      }
    }
    final invited = fresh < wish.minFresh ? fresh : wish.minFresh;
    final asked = wish.safeCount ?? total - invited;
    final of = asked < total ? asked : total;
    return safe >= of ? null : WishTally(met: safe, of: of);
  }

  /// The cheap dishes among [dishes], counted as [safeCards] counts. Null
  /// when the wish did not ask for them or got them all.
  static WishTally? cheap(Iterable<Recipe> dishes, MenuPickSignals? signals) {
    final wish = signals?.thrift;
    if (wish == null || wish.isNone) return null;
    final total = dishes.length;
    final of = wish.wholeWeek || wish.dishes > total ? total : wish.dishes;
    final met = dishes.where(MenuDraw.isCheap).length;
    return met >= of ? null : WishTally(met: met, of: of);
  }

  @override
  bool operator ==(Object other) =>
      other is WishTally && other.met == met && other.of == of;

  @override
  int get hashCode => Object.hash(met, of);

  @override
  String toString() => 'WishTally($met of $of)';
}
