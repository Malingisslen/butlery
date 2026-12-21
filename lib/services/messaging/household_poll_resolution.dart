import 'package:clock/clock.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/messaging/conversation.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';

/// The two lookups a menu poll needs to land in a household's week
/// (BUT-2561): which household's week the closer plans in (the week scope,
/// null with the feature flag off) and that household's members.
class HouseholdPollTarget {
  const HouseholdPollTarget({
    required this.householdIdFor,
    required this.membersOf,
    required this.closerIsAdult,
  });

  final Future<String?> Function(String userId) householdIdFor;

  /// The member uids of a household, or null when it cannot be found.
  final Future<Set<String>?> Function(String householdId) membersOf;

  /// Whether the signed-in closer is an adult: only adults write the
  /// household's week, so a teen's poll closes with the winner left for an
  /// adult to put in (H-23, Malin 2026-12-21).
  final bool Function() closerIsAdult;
}

/// Whether a poll's winner goes to the household's week, and the write when it
/// does. [applies] false means the chat is not a household week's chat for
/// this closer, and the group week takes the winner as before. [leftForAdult]
/// means it is, and the closer is a teen: the poll closes and writes nothing.
typedef HouseholdPollPlan = ({
  bool applies,
  Future<void> Function()? commit,
  bool leftForAdult,
});

const HouseholdPollPlan notHouseholdWeek = (
  applies: false,
  commit: null,
  leftForAdult: false,
);

/// Reads what the household-week append needs and returns the write, without
/// performing it: like the other `_prepareWinnerFor…` paths it runs before the
/// poll's one-way close, so every refusal here leaves the poll open (BUT-1925).
///
/// The chat must carry the server's household link, the closer's week scope
/// must name the same household, and every participant must still be a member
/// of it. The link is written only when that last condition holds, but adding
/// someone to the chat later does not remove it, so it is checked again here
/// at the cost of one household read per close; on any mismatch the winner
/// goes to the group week, as for every other group chat.
Future<HouseholdPollPlan> prepareWinnerForHouseholdWeek({
  required HouseholdPollTarget target,
  required Conversation conversation,
  required String creatorId,
  required WeeklyMenuPlanService planService,
  required Recipe winnerRecipe,
  required String proposedBy,
  required List<String> votedInBy,
  required ({DayOfWeek day, MealSlot slot}) Function(
    DateTime anchor,
    bool Function(DayOfWeek day, MealSlot slot) isOccupied,
  )
  pickSlot,
}) async {
  final householdId = conversation.householdId;
  if (householdId == null) return notHouseholdWeek;
  if (await target.householdIdFor(creatorId) != householdId) {
    return notHouseholdWeek;
  }
  final members = await target.membersOf(householdId);
  if (members == null || !members.containsAll(conversation.participantIds)) {
    AppLogger.info(
      'Poll winner goes to the group week: the chat has people outside '
      'household $householdId',
    );
    return notHouseholdWeek;
  }
  if (!target.closerIsAdult()) {
    return (applies: true, commit: null, leftForAdult: true);
  }

  final now = clock.now();
  final read = await planService.readWeek(now);
  if (read.readFailed) {
    throw StateError(
      'Refusing to write the poll winner: the household week could not be read',
    );
  }
  final plan = read.plan;
  if (plan.householdId != householdId) {
    throw StateError(
      'Refusing to write the poll winner: the week read is not household '
      '$householdId',
    );
  }

  final slot = pickSlot(now, plan.isOccupied);
  final added = planService.addEntry(
    plan: plan,
    day: slot.day,
    slot: slot.slot,
    recipe: winnerRecipe,
  );
  final before = {for (final e in plan.entries) e.id};
  final proposer = members.contains(proposedBy) ? proposedBy : null;
  final voters = [
    for (final v in votedInBy)
      if (members.contains(v)) v,
  ];
  final entries = [
    for (final e in added.entries)
      before.contains(e.id)
          ? e
          : e.copyWith(proposedBy: proposer, votedInBy: voters),
  ];
  // A box at the picked place: the dish is not put over it, so the poll
  // closes with nothing planned, as the personal path does.
  if (entries.every((e) => before.contains(e.id))) {
    return (applies: true, commit: null, leftForAdult: false);
  }

  final updated = added.copyWith(entries: entries);
  return (
    applies: true,
    commit: () => planService.save(updated),
    leftForAdult: false,
  );
}
