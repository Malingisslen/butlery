/// "Hur gick veckan" (hushållet del 8): the one write that settles a week,
/// the one that undoes it, and the reads the card needs.
library;

import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// Which week, and the revision the write builds on (`weekReviewLocked` and
/// the week's `revId` check refuse a write built on any other).
class WeekReviewTarget {
  /// Null for a person's own week.
  final String? householdId;

  /// The week's owner id: the person's uid, or the household id.
  final String ownerId;

  /// `YYYY-Www`.
  final String weekKey;

  final String? storedRevId;

  const WeekReviewTarget({
    required this.householdId,
    required this.ownerId,
    required this.weekKey,
    required this.storedRevId,
  });
}

/// One pantry row's part of a settling: [amount] taken, in the row's unit.
/// [row] holds the fields that put it back if it is gone by Ångra.
class WeekReviewPantryTake {
  final String itemId;
  final double amount;
  final bool emptiesRow;
  final Map<String, Object?> row;

  const WeekReviewPantryTake({
    required this.itemId,
    required this.amount,
    required this.emptiesRow,
    required this.row,
  });

  Map<String, dynamic> toJson() => {
    'id': itemId,
    'take': amount,
    'emptied': emptiesRow,
    'row': row,
  };

  static WeekReviewPantryTake? fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final take = json['take'];
    final row = json['row'];
    if (id is! String || take is! num || row is! Map) return null;
    return WeekReviewPantryTake(
      itemId: id,
      amount: take.toDouble(),
      emptiesRow: json['emptied'] == true,
      row: Map<String, Object?>.from(row),
    );
  }
}

/// A cook event the answer writes for a dinner, and, for the writer's own
/// recipe or one they are invited to, the count it raises.
class WeekReviewCook {
  /// Letters and digits only, the shape the recipe's undo rule accepts, and
  /// the same on a retry (K6).
  final String eventId;
  final String recipeId;
  final DateTime cookedAt;

  /// Whether the writer has a count of the recipe and it goes up by one in
  /// this write. At most one cook per recipe does.
  final bool bumpsRecipe;

  /// Set for a recipe the writer is invited to (BUT-2660): the count is on
  /// their copy, and the owner's recipe is not touched.
  final String? invitedCopyId;

  /// The recipe's `lastCookedAt` before, to set only a later one (P5).
  final DateTime? previousLastCookedAt;

  const WeekReviewCook({
    required this.eventId,
    required this.recipeId,
    required this.cookedAt,
    required this.bumpsRecipe,
    required this.previousLastCookedAt,
    this.invitedCopyId,
  });

  /// The same cook without the count.
  WeekReviewCook get eventOnly => WeekReviewCook(
    eventId: eventId,
    recipeId: recipeId,
    cookedAt: cookedAt,
    bumpsRecipe: false,
    previousLastCookedAt: previousLastCookedAt,
  );
}

/// A recipe Ångra lowers again: the event it deletes with it (the rules
/// bind the decrement to that delete) and the `lastCookedAt` to put back.
class WeekReviewUnbump {
  final String recipeId;
  final String eventId;
  final DateTime? lastCookedAt;

  /// As [WeekReviewCook.invitedCopyId].
  final String? invitedCopyId;

  const WeekReviewUnbump({
    required this.recipeId,
    required this.eventId,
    required this.lastCookedAt,
    this.invitedCopyId,
  });
}

abstract class WeekReviewRepository {
  /// The week from the server, never the device's cache: a cached copy
  /// without `review` would ask again about a week another member settled.
  /// Null when it has no document. Throws when the server cannot be reached.
  Future<WeeklyMenuPlan?> readWeekFromServer({
    required String? householdId,
    required String ownerId,
    required String weekKey,
  });

  /// The writer's cook events with `cookedAt` in [from, to): recipe id and
  /// time each.
  Future<List<({String recipeId, DateTime cookedAt})>> cookEventsBetween(
    String userId,
    DateTime from,
    DateTime to,
  );

  /// One batch: `review` {server time, [auto]} and a new revision on the
  /// week, every take on the pantry [pantryHouseholdId] belongs to (the
  /// person's own when null), [cooks], and a cooked mark on each of the
  /// household week's entries in [marks], which is how a dish another member
  /// owns is counted on their recipe (BUT-2537). Waits for the server at most two
  /// seconds; a refusal after that goes to [onLateRefusal]. A refusal while
  /// waiting is thrown.
  Future<void> settle({
    required String userId,
    required WeekReviewTarget week,
    required bool auto,
    required String? pantryHouseholdId,
    required List<WeekReviewPantryTake> takes,
    required List<WeekReviewCook> cooks,
    List<String> marks = const [],
    required void Function(Object error) onLateRefusal,
  });

  /// One batch: `review.undone` and a new revision on the week, every take
  /// put back (a row that is gone is made again), [eventIds] deleted and
  /// [unbumps] lowered, and the cooked marks in [marks] taken off. The owner's
  /// recipe keeps what a mark gave it. A copy that is gone has no count to lower.
  Future<void> undo({
    required String userId,
    required WeekReviewTarget week,
    required String? pantryHouseholdId,
    required List<WeekReviewPantryTake> takes,
    required List<String> eventIds,
    required List<WeekReviewUnbump> unbumps,
    List<String> marks = const [],
  });

  /// Hushållet del 8, card P4: marks [entryId] cooked on the household week
  /// [week] (or takes the mark off), as its own new revision. Any member may.
  Future<void> setCookedMark({
    required WeekReviewTarget week,
    required String entryId,
    required bool cooked,
  });
}
