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

  /// False when the week could not be read: the dish is then not checked.
  final bool isRead;

  /// The needs of [entry]'s meal in [plan], the week it was opened from. Null
  /// when there are none, and with the party switch off ([on]). Without a
  /// week, a dish that may stand on a party is not known to have none.
  static GuestNeeds? needsOf(
    WeeklyMenuPlan? plan,
    WeeklyMenuPlanEntry entry, {
    required bool on,
  }) {
    if (!on) return null;
    if (plan == null) {
      return entry.meal == MealSlot.middag ? const GuestNeeds.unread() : null;
    }
    final needs = PartyNeedsVerdict.needsAt(plan, entry.day, entry.meal);
    return needs.isEmpty ? null : GuestNeeds(needs, variants: entry.variants);
  }

  /// [recipe], the recipe as written, for [needs]. [shown] is what the page
  /// cooks it with, which may be older than the week's own: the worse of the
  /// two counts. Null when every need is known to be met.
  static GuestDishVerdict? of(
    Recipe recipe,
    GuestNeeds? needs, {
    List<EntryVariant> shown = const [],
  }) {
    if (needs == null) return null;
    if (!needs.isRead) return const GuestDishVerdict._({}, {}, isRead: false);
    final readings = [
      for (final variants in [needs.variants, shown])
        PartyNeedsVerdict.judge(recipe, needs: needs.keys, variants: variants),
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
    return broken.isEmpty && unchecked.isEmpty
        ? null
        : GuestDishVerdict._(broken, unchecked);
  }
}
