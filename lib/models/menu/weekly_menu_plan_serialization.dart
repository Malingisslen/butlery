/// Firestore shape of [WeeklyMenuPlan] and [WeeklyMenuPlanEntry].
library;

import 'package:clock/clock.dart';
import 'package:butlery/core/types/app_timestamp.dart';
import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/models/menu/slot_member_map.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:uuid/uuid.dart';

Map<String, dynamic> weeklyMenuPlanEntryToMap(WeeklyMenuPlanEntry entry) {
  return {
    'id': entry.id,
    'day': entry.day.name,
    'slot': entry.slot.name,
    'recipeId': entry.recipeId,
    'recipeTitle': entry.recipeTitle,
    if (entry.recipeImageUrl != null) 'recipeImageUrl': entry.recipeImageUrl,
    // Omitted when absent so a personal plan does not grow two dead fields
    // per entry — the same shape `recipeImageUrl` already uses.
    if (entry.proposedBy != null) 'proposedBy': entry.proposedBy,
    if (entry.votedInBy.isNotEmpty) 'votedInBy': entry.votedInBy,
    if (entry.previousRecipeId != null)
      'previousRecipeId': entry.previousRecipeId,
    if (entry.previousRecipeTitle != null)
      'previousRecipeTitle': entry.previousRecipeTitle,
  };
}

WeeklyMenuPlanEntry weeklyMenuPlanEntryFromMap(Map<String, dynamic> data) {
  return WeeklyMenuPlanEntry(
    id: SerializationUtils.safeString(
      data,
      'id',
      defaultValue: const Uuid().v4(),
    ),
    day: DayOfWeek.fromName(SerializationUtils.safeString(data, 'day')),
    slot: MealSlot.fromName(SerializationUtils.safeString(data, 'slot')),
    recipeId: SerializationUtils.safeString(data, 'recipeId'),
    recipeTitle: SerializationUtils.safeString(data, 'recipeTitle'),
    recipeImageUrl: SerializationUtils.safeNullableString(
      data,
      'recipeImageUrl',
    ),
    proposedBy: SerializationUtils.safeNullableString(data, 'proposedBy'),
    votedInBy: SerializationUtils.safeStringList(data, 'votedInBy'),
    previousRecipeId: SerializationUtils.safeNullableString(
      data,
      'previousRecipeId',
    ),
    previousRecipeTitle: SerializationUtils.safeNullableString(
      data,
      'previousRecipeTitle',
    ),
  );
}

Map<String, dynamic> weeklyMenuPlanToFirestore(WeeklyMenuPlan plan) {
  return {
    'userId': plan.userId,
    'weekStartDate': AppTimestamp.fromDateTime(
      plan.weekStartDate,
    ).toFirestore(),
    'entries': plan.entries.map(weeklyMenuPlanEntryToMap).toList(),
    'createdAt': AppTimestamp.fromDateTime(plan.createdAt).toFirestore(),
    'updatedAt': AppTimestamp.fromDateTime(plan.updatedAt).toFirestore(),
    'schemaVersion': plan.schemaVersion,
    if (plan.revId != null) 'revId': plan.revId,
    if (plan.baseRevId != null) 'baseRevId': plan.baseRevId,
    if (plan.presenceBySlot.isNotEmpty)
      'presenceBySlot': serializeSlotMemberMap(plan.presenceBySlot),
    if (plan.awayBySlot.isNotEmpty)
      'awayBySlot': serializeSlotMemberMap(plan.awayBySlot),
    if (plan.lunchboxes.isNotEmpty)
      'lunchboxes': Lunchbox.serializeAll(plan.lunchboxes),
    if (plan.eaterCounts.isNotEmpty)
      'eaterCounts': serializeSlotCountMap(plan.eaterCounts),
    if (plan.householdId != null) ...{
      'householdId': plan.householdId,
      'contributorUserIds': plan.contributorUserIds,
    },
  };
}

WeeklyMenuPlan weeklyMenuPlanFromMap(String id, Map<String, dynamic> data) {
  final userId = SerializationUtils.safeString(data, 'userId');
  final weekStart = SerializationUtils.safeRequiredDateTime(
    data,
    'weekStartDate',
    defaultValue: clock.now(),
  );
  return WeeklyMenuPlan(
    id: id,
    userId: userId,
    weekStartDate: weekStart,
    entries: SerializationUtils.safeObjectList<WeeklyMenuPlanEntry>(
      data,
      'entries',
      weeklyMenuPlanEntryFromMap,
    ),
    createdAt: SerializationUtils.safeRequiredDateTime(data, 'createdAt'),
    updatedAt: SerializationUtils.safeRequiredDateTime(data, 'updatedAt'),
    schemaVersion: SerializationUtils.safeInt(
      data,
      'schemaVersion',
      defaultValue: 1,
    ),
    presenceBySlot: parseSlotMemberMap(data['presenceBySlot']),
    awayBySlot: parseSlotMemberMap(data['awayBySlot']),
    lunchboxes: Lunchbox.parseAll(data['lunchboxes']),
    eaterCounts: parseSlotCountMap(data['eaterCounts']),
    revId: SerializationUtils.safeNullableString(data, 'revId'),
    baseRevId: SerializationUtils.safeNullableString(data, 'baseRevId'),
    householdId: SerializationUtils.safeNullableString(data, 'householdId'),
    contributorUserIds: SerializationUtils.safeStringList(
      data,
      'contributorUserIds',
    ),
  );
}
