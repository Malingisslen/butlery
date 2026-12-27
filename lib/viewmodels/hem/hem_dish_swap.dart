// lib/viewmodels/hem/hem_dish_swap.dart
//
// "Byt rätt" on Hem for a planned dish: the dish changes in place in the
// week, and Ångra puts the previous one back.
library;

import 'package:collection/collection.dart';

import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/menu/cook_quick_pool.dart';
import 'package:butlery/services/menu/lunchbox_follow.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/menu/reheat_rule.dart';
import 'package:butlery/viewmodels/hem/hem_leftover_evenings.dart';
import 'package:butlery/viewmodels/menu/leftover_evenings.dart';

/// A recipe as a planned dish stores it.
class HemDish {
  const HemDish({
    required this.recipeId,
    required this.title,
    this.imageUrl,
    this.variants = const [],
  });

  /// What was chosen and swapped on the dish, so Ångra puts it back as it was
  /// cooked (BUT-2488). None on a dish that is new there.
  final List<EntryVariant> variants;

  final String recipeId;
  final String title;
  final String? imageUrl;
}

/// A dish "Byt rätt" changed from [from] to [to], with what Ångra needs.
class HemDishSwap {
  const HemDishSwap({
    required this.weekOf,
    required this.entryId,
    required this.from,
    required this.to,
  });

  final DateTime weekOf;
  final String entryId;
  final HemDish from;
  final HemDish to;

  /// Ångra: the same dish back from [to] to [from].
  HemDishSwap get reversed =>
      HemDishSwap(weekOf: weekOf, entryId: entryId, from: to, to: from);
}

/// What the write of a [HemDishSwap] did.
enum HemDishWrite {
  saved,

  /// The dish is gone or holds another recipe than the swap started from:
  /// nothing was written over it.
  changed,

  /// The week could not be read, so nothing was written.
  readFailed,
}

enum HemSwapStatus { swapped, unchanged, readFailed, saveFailed }

class HemSwapResult {
  const HemSwapResult(this.status, [this.swap]);

  final HemSwapStatus status;

  /// The swap made, for Ångra; null unless [status] is
  /// [HemSwapStatus.swapped].
  final HemDishSwap? swap;
}

typedef HemReplaceDish = Future<HemDishWrite> Function(HemDishSwap swap);

/// The recipes "Byt rätt" may change a dish holding [currentRecipeId] to:
/// [pool] without that recipe and those the week's wish keeps out ([fits]),
/// and without the recipes already in the week ([inWeek]) when any other is
/// left.
List<Recipe> hemSwapCandidates(
  List<Recipe> pool, {
  required String currentRecipeId,
  required Set<String> inWeek,
  required bool Function(Recipe) fits,
}) {
  final others = [
    for (final r in pool)
      if (r.id != currentRecipeId && fits(r)) r,
  ];
  final notPlanned = [
    for (final r in others)
      if (!inWeek.contains(r.id)) r,
  ];
  return notPlanned.isNotEmpty ? notPlanned : others;
}

/// [pool] for a dish [cookId] cooks: when [cookId] is a child on [roster]
/// (the calendar's test in [cookQuickPool]), only the recipes of at most
/// [kCookQuickMaxMinutes] minutes, and none when there are none. Unlike the
/// calendar's sheet, "Byt rätt" puts a dish in the week without showing it
/// first, so it never falls back to a slower one.
List<Recipe> hemCookPool(
  List<Recipe> pool, {
  required String cookId,
  required List<HouseholdRosterMember> roster,
}) {
  final childCooks = roster.any((m) => m.memberId == cookId && m.isMinor);
  if (!childCooks) return pool;
  return [
    for (final r in pool)
      if ((r.timeMinutes ?? kCookQuickMaxMinutes + 1) <= kCookQuickMaxMinutes)
        r,
  ];
}

typedef HemReadRoster = Future<List<HouseholdRosterMember>?> Function();

/// The household roster "Byt rätt" tells a child cook by, read only for a
/// dish that has a cook and once per [reset].
class HemCookRoster {
  HemCookRoster(this._read);

  final HemReadRoster? _read;
  Future<void>? _pending;
  List<HouseholdRosterMember>? _roster;
  int _round = 0;

  /// A new load: the next dish with a cook reads the roster again.
  void reset() {
    _round++;
    _pending = null;
    _roster = null;
  }

  /// Reads the roster when [cookId] is set and it is not read yet, then
  /// calls [onRead]. A failed read counts as a roster without children, as
  /// the calendar reads it.
  Future<void> ensureFor(String? cookId, {required void Function() onRead}) {
    final read = _read;
    if (read == null || cookId == null || _roster != null) {
      return Future.value();
    }
    return _pending ??= () async {
      final round = _round;
      List<HouseholdRosterMember>? roster;
      try {
        roster = await read();
      } catch (_) {
        roster = null;
      }
      if (round != _round) return;
      _roster = roster ?? const [];
      onRead();
    }();
  }

  /// [pool] for a dish [cookId] cooks ([hemCookPool]); empty while the
  /// roster that decides it is not read.
  List<Recipe> poolFor(List<Recipe> pool, String? cookId) {
    if (_read == null || cookId == null) return pool;
    final roster = _roster;
    if (roster == null) return const [];
    return hemCookPool(pool, cookId: cookId, roster: roster);
  }
}

/// Writes [swap] into the week as the Meny tab's "Byt rätt" does
/// ([WeeklyMenuPlanService.replaceEntryRecipe], leftover lunchboxes kept on
/// their middag, choices on the new dish), read fresh and saved as a new
/// revision of what was read. Throws when the save is refused.
Future<HemDishWrite> hemReplaceDish(
  WeeklyMenuPlanService service,
  HemDishSwap swap, {
  required Recipe? Function(String recipeId) recipeById,
  required UserProfile? Function() profile,
  LeftoverEvenings? evenings,
}) async {
  final read = await service.readWeek(swap.weekOf);
  if (read.readFailed) return HemDishWrite.readFailed;
  final before = read.plan;
  final entry = before.entries.firstWhereOrNull((e) => e.id == swap.entryId);
  if (entry == null || entry.recipeId != swap.from.recipeId) {
    return HemDishWrite.changed;
  }
  final replaced = service.replaceEntryRecipe(
    plan: before,
    entryId: swap.entryId,
    recipeId: swap.to.recipeId,
    recipeTitle: swap.to.title,
    recipeImageUrl: swap.to.imageUrl,
    variants: swap.to.variants,
  );
  if (identical(replaced, before)) return HemDishWrite.changed;
  final followed = LunchboxFollow.apply(
    before: before,
    after: replaced,
    suitsLunchbox: (id) {
      final recipe = recipeById(id);
      return recipe != null && ReheatRule.suits(recipe);
    },
    recipeFor: recipeById,
  );
  await service.save(
    await hemSettled(
      evenings,
      before: before,
      after: followed.plan,
      opened: followed.opened,
      profile: profile,
      recipeById: recipeById,
    ),
  );
  return HemDishWrite.saved;
}

/// The swap that puts [recipe] where [entry] stands in the week of [weekOf].
HemDishSwap hemDishSwapTo(
  DateTime weekOf,
  WeeklyMenuPlanEntry entry,
  Recipe recipe,
) => HemDishSwap(
  weekOf: weekOf,
  entryId: entry.id,
  from: HemDish(
    recipeId: entry.recipeId,
    title: entry.recipeTitle,
    imageUrl: entry.recipeImageUrl,
    variants: entry.variants,
  ),
  to: HemDish(
    recipeId: recipe.id,
    title: recipe.title,
    imageUrl: recipe.primaryImageUrl,
  ),
);
