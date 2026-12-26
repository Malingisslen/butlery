import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/shopping/menu_shopping_merge.dart';
import 'package:butlery/services/shopping/sent_weeks.dart';

/// Weeks sent to the list together, read as one source (BUT-2548). Pure.
abstract final class TwoWeekSource {
  /// [sources] are the weeks of [sent], in its order.
  static MenuShoppingSource join(
    List<MenuShoppingSource> sources,
    SentWeeks sent,
  ) {
    assert(sources.length == sent.weeks.length, 'one source for each week');
    final first = sources.first;
    final placements = <ScaledRecipe>[];
    final slots = <ShoppingPlacementSlot>[];
    final choices = <List<EntryVariant>>[];
    final weeks = <String>[];
    for (final (index, source) in sources.indexed) {
      // The aggregator ignores a list that is not as long as the placements,
      // so a week without one is filled out.
      final slotOf = source.slots;
      final choiceOf = source.choices;
      for (final (i, placement) in source.placements.indexed) {
        placements.add(placement);
        slots.add(slotOf?[i] ?? (day: null, meal: null));
        choices.add(choiceOf?[i] ?? const []);
        weeks.add(sent.weeks[index]);
      }
    }
    int sum(int Function(MenuShoppingSource source) of) =>
        sources.fold(0, (n, source) => n + of(source));
    return MenuShoppingSource(
      week: first.week,
      ownWeek: first.ownWeek,
      origin: first.origin,
      placements: List.unmodifiable(placements),
      slots: List.unmodifiable(slots),
      choices: List.unmodifiable(choices),
      weeks: List.unmodifiable(weeks),
      sent: sent,
      recipeCount: {for (final p in placements) p.recipe.id}.length,
      unresolvedRecipes: sum((s) => s.unresolvedRecipes),
      scaledMeals: sum((s) => s.scaledMeals),
      lunchboxPortions: sum((s) => s.lunchboxPortions),
    );
  }
}
