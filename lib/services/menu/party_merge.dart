// lib/services/menu/party_merge.dart

import 'package:collection/collection.dart';

import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// The parties of a household week two people saved at once (BUT-2546).
/// Whatever is unsure ends with more needs, never fewer: a need that stays by
/// mistake is one tap to remove, one that goes unseen is an allergy.
abstract final class PartyMerge {
  /// The parties of the merged week. A party one side removed goes unless the
  /// other changed it; needs both changed are joined; and a need added to a
  /// party the other side moved goes with it and stays on the old day too.
  static WeekParties? merge({
    required WeeklyMenuPlan base,
    required WeeklyMenuPlan mine,
    required WeeklyMenuPlan theirs,
  }) {
    if (mine.parties == null && theirs.parties == null) return null;
    final merged = <DayOfWeek, Set<String>>{};
    for (final day in DayOfWeek.values) {
      final b = base.parties?[day];
      final m = mine.parties?[day];
      final t = theirs.parties?[day];
      final needs = sameNeeds(b, m)
          ? t
          : sameNeeds(b, t)
          ? m
          : m == null || t == null
          ? m ?? t
          : {...m, ...t};
      if (needs != null) merged[day] = needs;
    }
    _carry(merged, base: base, added: theirs, moved: mine);
    _carry(merged, base: base, added: mine, moved: theirs);
    return merged;
  }

  static void _carry(
    Map<DayOfWeek, Set<String>> merged, {
    required WeeklyMenuPlan base,
    required WeeklyMenuPlan added,
    required WeeklyMenuPlan moved,
  }) {
    for (final day in DayOfWeek.values) {
      if (!base.isPartyOn(day)) continue;
      final extra = added
          .storedNeedsOn(day)
          .difference(base.storedNeedsOn(day));
      if (extra.isEmpty) continue;
      final main = base.entryAt(day, MealSlot.middag)?.id;
      for (final to in merged.keys.toList()) {
        if (to == day || !moved.isPartyOn(to)) continue;
        final tookMain =
            main != null && moved.entryAt(to, MealSlot.middag)?.id == main;
        final changed = !sameNeeds(base.parties?[to], moved.parties?[to]);
        final left = !sameNeeds(base.parties?[day], moved.parties?[day]);
        if (tookMain || (changed && left)) {
          merged[to] = {...merged[to]!, ...extra};
        }
      }
    }
  }

  /// [theirs] with my parties laid on it, for a week whose shared start is not
  /// known: theirs stands, but what my guests cannot eat is not dropped
  /// without a word. A middag they made a box is no party.
  static WeeklyMenuPlan onTop(WeeklyMenuPlan mine, WeeklyMenuPlan theirs) {
    var plan = theirs;
    for (final day in DayOfWeek.values) {
      if (!mine.isPartyOn(day) || plan.hasBoxAt(day, MealSlot.middag)) continue;
      final needs = mine.storedNeedsOn(day);
      if (plan.isPartyOn(day) && plan.storedNeedsOn(day).containsAll(needs)) {
        continue;
      }
      plan = plan.copyWith(
        parties: {
          ...?plan.parties,
          day: {...plan.storedNeedsOn(day), ...needs},
        },
        eaterCounts: withSlotCount(
          plan.eaterCounts,
          day,
          MealSlot.middag,
          plan.eaterCountFor(day, MealSlot.middag) ??
              mine.eaterCountFor(day, MealSlot.middag),
        ),
      );
    }
    return plan;
  }

  static bool sameParties(WeekParties? a, WeekParties? b) =>
      const DeepCollectionEquality().equals(a ?? const {}, b ?? const {});

  /// Two nulls are the same absence; a party without needs is not absent.
  static bool sameNeeds(Set<String>? a, Set<String>? b) =>
      const SetEquality<String>().equals(a, b);
}
