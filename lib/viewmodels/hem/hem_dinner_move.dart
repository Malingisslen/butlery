// lib/viewmodels/hem/hem_dinner_move.dart
//
// "Inte i kväll" on Hem: tonight's dinner moves to another day of the week,
// and Ångra moves it back.
library;

import 'package:collection/collection.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/menu/lunchbox_follow.dart';
import 'package:butlery/services/menu/next_week_mark.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/hem/hem_dish_swap.dart';
import 'package:butlery/services/menu/reheat_rule.dart';
import 'package:butlery/viewmodels/hem/hem_leftover_evenings.dart';
import 'package:butlery/viewmodels/menu/leftover_evenings.dart';

/// A dinner moved from [from] to [to] in the week of [weekOf].
class HemDinnerMove {
  const HemDinnerMove({
    required this.weekOf,
    required this.entryId,
    required this.title,
    required this.from,
    required this.to,
    this.restore = const {},
    this.joinsParty = false,
    this.leavesParty = false,
  });

  /// The dish becomes the main one of a party standing on [to] without one.
  final bool joinsParty;

  /// The dish was made the main one of the party on [from], so that party
  /// stays there instead of following it.
  final bool leavesParty;

  final DateTime weekOf;
  final String entryId;
  final String title;
  final DayOfWeek from;
  final DayOfWeek to;

  /// Leftover boxes to put back once the dish is on [to] again: the ones the
  /// move away gave another middag or took out.
  final Map<BoxSlot, Lunchbox> restore;

  /// Ångra, or a second move: the same dish from [to] to [newTo].
  HemDinnerMove movedTo(
    DayOfWeek newTo, {
    Map<BoxSlot, Lunchbox> restore = const {},
    bool joins = false,
  }) => HemDinnerMove(
    weekOf: weekOf,
    entryId: entryId,
    title: title,
    from: to,
    to: newTo,
    restore: restore,
    joinsParty: joins,
    leavesParty: joinsParty,
  );

  HemDinnerMove get reversed => movedTo(from);
}

/// [busy]: another move is still being saved; the caller says nothing.
enum HemMoveStatus {
  moved,
  noDay,
  unchanged,
  busy,
  readFailed,
  saveFailed,
}

class HemMoveResult {
  const HemMoveResult(this.status, [this.move, this.mark, this.markKept]);

  final HemMoveStatus status;

  /// The move made; null unless [status] is [HemMoveStatus.moved].
  final HemDinnerMove? move;

  /// "Nästa vecka": how asking for the dish next week ended. When it does not
  /// stand ([NextWeekMark.stands]) the dinner was left where it was.
  final NextWeekMark? mark;

  /// After Ångra of "Nästa vecka": the dish is back tonight, but this mark
  /// could not be taken back, so it is still asked for next week.
  final NextWeekMark? markKept;
}

typedef HemMoveDinner = Future<HemDishWrite> Function(HemDinnerMove move);

/// Writes [move] into the week through the Meny tab's own move
/// ([WeeklyMenuPlanService.moveEntry]: a free day is taken, an occupied one
/// trades places), leftover lunchboxes kept on their middag, read fresh and
/// saved as a new revision of what was read. Throws when the save is refused.
Future<HemDishWrite> hemMoveDinner(
  WeeklyMenuPlanService service,
  HemDinnerMove move, {
  required Recipe? Function(String recipeId) recipeById,
  required UserProfile? Function() profile,
  LeftoverEvenings? evenings,
}) async {
  final read = await service.readWeek(move.weekOf);
  if (read.readFailed) return HemDishWrite.readFailed;
  final before = read.plan;
  final entry = before.entries.firstWhereOrNull((e) => e.id == move.entryId);
  if (entry == null ||
      entry.day != move.from ||
      entry.slot != MealSlot.middag) {
    return HemDishWrite.changed;
  }
  final leavesParty = move.leavesParty && before.isPartyOn(move.from);
  // The two would trade places, and guests are never served leftovers.
  if (leavesParty && before.hasBoxAt(move.to, MealSlot.middag)) {
    return HemDishWrite.changed;
  }
  var moved = service.moveEntry(
    plan: before,
    entryId: move.entryId,
    toDay: move.to,
    toSlot: MealSlot.middag,
  );
  if (identical(moved, before)) return HemDishWrite.changed;
  // A move takes a party along with its main dish; this one was there first.
  if (leavesParty) {
    moved = moved.withPartiesSwapped(move.from, move.to);
  }
  final followed = LunchboxFollow.apply(
    before: before,
    after: moved,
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
      after: LunchboxFollow.restore(
        followed.plan,
        fromDay: move.to,
        boxes: move.restore,
      ),
      opened: followed.opened,
      profile: profile,
      recipeById: recipeById,
    ),
  );
  return HemDishWrite.saved;
}

/// Tonight's dinner struck from the week ("Stryk"), with what Ångra needs to
/// put it back exactly as it was.
class HemDinnerStrike {
  const HemDinnerStrike({
    required this.weekOf,
    required this.entry,
    this.lunchboxes = const {},
    this.nextWeek,
  });

  final DateTime weekOf;
  final WeeklyMenuPlanEntry entry;

  /// "Nästa vecka": the dish was asked for next week when it left tonight.
  /// Null for "Stryk".
  final NextWeekMark? nextWeek;

  /// The week's leftover lunchboxes as they stood before the strike.
  final Map<BoxSlot, Lunchbox> lunchboxes;
}

typedef HemStrikeDinner =
    Future<HemDishWrite> Function(HemDinnerStrike strike, {required bool undo});

/// Strikes the dish from the week, or with [undo] puts it back where it was.
/// Read fresh and saved as a new revision of what was read; throws when the
/// save is refused.
Future<HemDishWrite> hemStrikeDinner(
  WeeklyMenuPlanService service,
  HemDinnerStrike strike, {
  required bool undo,
  required Recipe? Function(String recipeId) recipeById,
  required UserProfile? Function() profile,
  LeftoverEvenings? evenings,
}) async {
  final read = await service.readWeek(strike.weekOf);
  if (read.readFailed) return HemDishWrite.readFailed;
  final before = read.plan;
  final id = strike.entry.id;
  final present = before.entries.firstWhereOrNull((e) => e.id == id);
  if (undo ? present != null : present == null) return HemDishWrite.changed;
  final changed = undo
      ? service.restoreEntry(
          plan: before,
          entry: strike.entry,
          lunchboxes: strike.lunchboxes,
        )
      : service.removeEntry(plan: before, entryId: id);
  if (identical(changed, before)) return HemDishWrite.changed;
  final followed = LunchboxFollow.apply(
    before: before,
    after: changed,
    suitsLunchbox: (rid) {
      final recipe = recipeById(rid);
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
