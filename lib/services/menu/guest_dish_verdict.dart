import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';

/// What a recipe opened from a party (BUT-2546) is to its guests, judged by
/// [PartyNeedsVerdict] as on the party page.
class GuestDishVerdict {
  const GuestDishVerdict._(this.broken, this.unchecked, {this.isRead = true});

  /// The needs the dish is known to break.
  final Set<String> broken;

  /// The needs nobody could check the dish for.
  final Set<String> unchecked;

  /// False when a week could not be read: the dish is then not checked for
  /// what else the guests may need.
  final bool isRead;

  /// The needs of [entry]'s meal in [plan], the week it was opened from, and
  /// of the party days where boxes made from it are eaten. Null when there
  /// are none, and with the party switch off ([on]). Without a week, no dish
  /// is known to have none.
  static GuestNeeds? needsOf(
    WeeklyMenuPlan? plan,
    WeeklyMenuPlanEntry entry, {
    required bool on,
  }) {
    if (!on) return null;
    if (plan == null) return const GuestNeeds.unread();
    // By the slot: a course is an övrigt dish, and no box is made from one.
    final needs = PartyNeedsVerdict.needsToPlace(plan, entry.day, entry.slot);
    return needs.isEmpty ? null : GuestNeeds(needs, variants: entry.variants);
  }

  /// [needsOf] for a recipe opened outside [plan], which may name it by any of
  /// [recipeIds], by the party days it stands on, as a dish or in a box: all
  /// their needs together, and every way it is swapped there.
  static GuestNeeds? needsOfRecipe(WeeklyMenuPlan plan, Set<String> recipeIds) {
    final keys = <String>{};
    final swaps = <ServedSwaps>{};
    void serve(Set<String> needs, ServedSwaps as) {
      if (needs.isEmpty) return;
      keys.addAll(needs);
      if (as.variants.isNotEmpty) swaps.add(as);
    }

    for (final e in plan.entries) {
      if (!recipeIds.contains(e.recipeId)) continue;
      serve(
        PartyNeedsVerdict.needsAt(plan, e.day, e.meal),
        ServedSwaps(e.variants),
      );
    }
    for (final MapEntry(key: at, value: box) in plan.lunchboxes.entries) {
      if (!recipeIds.contains(box.recipeIdIn(plan))) continue;
      serve(
        PartyNeedsVerdict.needsAt(plan, at.day, at.slot),
        ServedSwaps(box.variantsIn(plan), alreadyCooked: true),
      );
    }
    return keys.isEmpty ? null : GuestNeeds(keys, served: swaps);
  }

  /// [recipe], the recipe as written, for [needs]. [shown] is what the page
  /// cooks it with, which may be older than the week's own: the worst of that
  /// and of every way the week serves it counts. Null when every need is known
  /// to be met.
  static GuestDishVerdict? of(
    Recipe recipe,
    GuestNeeds? needs, {
    List<EntryVariant> shown = const [],
  }) {
    if (needs == null) return null;
    final readings = [
      for (final as in [
        ServedSwaps(needs.variants),
        ServedSwaps(shown),
        ...needs.served,
      ])
        PartyNeedsVerdict.judge(
          recipe,
          needs: needs.keys,
          variants: as.variants,
          alreadyCooked: as.alreadyCooked,
        ),
    ];
    Set<String> keysAt(PartyNeedState state) => {
      for (final key in needs.keys)
        if (PartyNeedsVerdict.worst({
              for (final (i, reading) in readings.indexed)
                '$i': reading[key] ?? PartyNeedState.unchecked,
            }) ==
            state)
          key,
    };
    final broken = keysAt(PartyNeedState.contains);
    final unchecked = keysAt(PartyNeedState.unchecked);
    return needs.isRead && broken.isEmpty && unchecked.isEmpty
        ? null
        : GuestDishVerdict._(broken, unchecked, isRead: needs.isRead);
  }
}
