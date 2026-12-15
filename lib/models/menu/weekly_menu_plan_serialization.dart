/// Firestore shape of [WeeklyMenuPlan] and [WeeklyMenuPlanEntry].
library;

import 'package:clock/clock.dart';
import 'package:butlery/core/types/app_timestamp.dart';
import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/models/menu/slot_member_map.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:uuid/uuid.dart';

const _changedBy = 'changedBy';
const _changedAt = 'changedAt';
const _lastChangedBy = 'lastChangedBy';
const _lastChangedAt = 'lastChangedAt';

/// [withChangeStamp] is true only for a household week: a group's week and a
/// person's own week never store who changed a dish (BUT-2561).
Map<String, dynamic> weeklyMenuPlanEntryToMap(
  WeeklyMenuPlanEntry entry, {
  bool withChangeStamp = false,
}) {
  final changed = entry.changed;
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
    if (entry.recipeOwnerId != null && entry.recipeOwnerId!.isNotEmpty)
      'recipeOwnerId': entry.recipeOwnerId,
    if (entry.votedInBy.isNotEmpty) 'votedInBy': entry.votedInBy,
    if (entry.previousRecipeId != null)
      'previousRecipeId': entry.previousRecipeId,
    if (entry.previousRecipeTitle != null)
      'previousRecipeTitle': entry.previousRecipeTitle,
    if (withChangeStamp && changed != null)
      ...changed.toMap(byKey: _changedBy, atKey: _changedAt),
  };
}

String? _nonEmpty(String? value) =>
    value == null || value.isEmpty ? null : value;

WeeklyMenuPlanEntry weeklyMenuPlanEntryFromMap(
  Map<String, dynamic> data, {
  bool withChangeStamp = false,
}) {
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
    recipeOwnerId: _nonEmpty(
      SerializationUtils.safeNullableString(data, 'recipeOwnerId'),
    ),
    votedInBy: SerializationUtils.safeStringList(data, 'votedInBy'),
    previousRecipeId: SerializationUtils.safeNullableString(
      data,
      'previousRecipeId',
    ),
    previousRecipeTitle: SerializationUtils.safeNullableString(
      data,
      'previousRecipeTitle',
    ),
    changed: withChangeStamp
        ? ChangeStamp.fromMap(data, byKey: _changedBy, atKey: _changedAt)
        : null,
  );
}

Map<String, dynamic> weeklyMenuPlanToFirestore(WeeklyMenuPlan plan) {
  final household = plan.householdId != null;
  final lastChanged = plan.lastChanged;
  final variantRows = household ? const [] : _variantRows(plan);
  return {
    'userId': plan.userId,
    'weekStartDate': AppTimestamp.fromDateTime(
      plan.weekStartDate,
    ).toFirestore(),
    'entries': [
      for (final e in plan.entries)
        weeklyMenuPlanEntryToMap(e, withChangeStamp: household),
    ],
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
    // BUT-2483: on the week, not in `entries`, so `firestore.rules` can bound
    // them; a household week's rules refuse the key, so it never writes one.
    if (variantRows.isNotEmpty) 'variants': variantRows,
    if (household) ...{
      'householdId': plan.householdId,
      'contributorUserIds': plan.contributorUserIds,
      if (lastChanged != null)
        ...lastChanged.toMap(byKey: _lastChangedBy, atKey: _lastChangedAt),
    },
  };
}

WeeklyMenuPlan weeklyMenuPlanFromMap(String id, Map<String, dynamic> data) {
  final userId = SerializationUtils.safeString(data, 'userId');
  final householdId = SerializationUtils.safeNullableString(
    data,
    'householdId',
  );
  final household = householdId != null;
  final weekStart = SerializationUtils.safeRequiredDateTime(
    data,
    'weekStartDate',
    defaultValue: clock.now(),
  );
  final entries = SerializationUtils.safeObjectList<WeeklyMenuPlanEntry>(
    data,
    'entries',
    (e) => weeklyMenuPlanEntryFromMap(e, withChangeStamp: household),
  );
  return WeeklyMenuPlan(
    id: id,
    userId: userId,
    weekStartDate: weekStart,
    entries: household ? entries : _withVariants(entries, data['variants']),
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
    householdId: householdId,
    contributorUserIds: SerializationUtils.safeStringList(
      data,
      'contributorUserIds',
    ),
    lastChanged: household
        ? ChangeStamp.fromMap(
            data,
            byKey: _lastChangedBy,
            atKey: _lastChangedAt,
          )
        : null,
  );
}

/// The first [kMaxWeekVariants] variants within bounds, in dish order.
List<Map<String, dynamic>> _variantRows(WeeklyMenuPlan plan) => [
  for (final entry in plan.entries)
    for (final variant in entry.variants)
      if (variant.isWithinBounds && entry.id.length <= kMaxVariantIdLength)
        variant.toFirestore(entry.id),
].take(kMaxWeekVariants).toList();

/// [entries] with each stored variant on its dish. A malformed row, a row
/// past [kMaxWeekVariants] and a row naming no dish on the week are dropped.
List<WeeklyMenuPlanEntry> _withVariants(
  List<WeeklyMenuPlanEntry> entries,
  Object? raw,
) {
  if (raw is! List || raw.isEmpty) return entries;
  final byEntry = <String, List<EntryVariant>>{};
  for (final row in raw.take(kMaxWeekVariants)) {
    final parsed = EntryVariant.fromFirestore(row);
    if (parsed == null) continue;
    byEntry.putIfAbsent(parsed.entryId, () => []).add(parsed.variant);
  }
  return [
    for (final e in entries)
      if (byEntry[e.id] case final variants?)
        e.copyWith(variants: List.unmodifiable(variants))
      else
        e,
  ];
}
