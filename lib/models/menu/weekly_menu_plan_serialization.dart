/// Firestore shape of [WeeklyMenuPlan] and [WeeklyMenuPlanEntry].
library;

import 'package:clock/clock.dart';
import 'package:butlery/core/types/app_timestamp.dart';
import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/models/menu/slot_member_map.dart';
import 'package:butlery/models/menu/week_review.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:uuid/uuid.dart';

const _changedBy = 'changedBy';
const _changedAt = 'changedAt';
const _cookId = 'cookId';
const _lastChangedBy = 'lastChangedBy';
const _lastChangedAt = 'lastChangedAt';

/// [withChangeStamp] is true only for a household week: a group's week and a
/// person's own week never store who changed a dish (BUT-2561) or who cooks
/// it (hushållet del 7).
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
    if (entry.course != null) 'course': entry.course!.name,
    if (withChangeStamp && changed != null)
      ...changed.toMap(byKey: _changedBy, atKey: _changedAt),
    if (withChangeStamp && entry.cookId != null && entry.cookId!.isNotEmpty)
      _cookId: entry.cookId,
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
    cookId: withChangeStamp
        ? _nonEmpty(SerializationUtils.safeNullableString(data, _cookId))
        : null,
    course: PartyCourse.fromName(data['course']),
  );
}

Map<String, dynamic> weeklyMenuPlanToFirestore(WeeklyMenuPlan plan) {
  final household = plan.householdId != null;
  final lastChanged = plan.lastChanged;
  final variantRows = _variantRows(plan, household: household);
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
    if (plan.usualEaters.isNotEmpty)
      'usualEaters': usualEatersToFirestore(plan.usualEaters),
    ...weekPartiesToFirestore(plan.parties),
    // BUT-2483: on the week, not in `entries`, so `firestore.rules` can bound
    // them.
    if (variantRows.isNotEmpty) 'variants': variantRows,
    // Hushållet del 8: written back exactly as read (`weekReviewLocked`).
    if (plan.review != null) 'review': plan.review!.stored,
    if (!plan.cooked.isEmpty) 'cooked': plan.cooked.stored,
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
  final parties = weekPartiesFromFirestore(data);
  final entries = withoutStrayCourses(
    SerializationUtils.safeObjectList<WeeklyMenuPlanEntry>(
      data,
      'entries',
      (e) => weeklyMenuPlanEntryFromMap(e, withChangeStamp: household),
    ),
    parties,
  );
  return WeeklyMenuPlan(
    id: id,
    userId: userId,
    weekStartDate: weekStart,
    entries: _withVariants(entries, data['variants'], household: household),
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
    usualEaters: usualEatersFromFirestore(data['usualEaters']),
    parties: parties,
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
    review: WeekReview.fromFirestore(data['review']),
    cooked: WeekCookedMarks.fromFirestore(data['cooked']),
  );
}

/// The first variants within bounds, in dish order: [kMaxWeekVariants] on a
/// person's own week. A household week takes [kMaxHouseholdWeekVariants],
/// only choices with a `reasonKey`, and never names a person (H-56/H-57).
///
/// A swap or an unreadable row (BUT-2488) goes back exactly as it was read
/// and before the choices: a dish that lost one would be judged as the recipe
/// is written, while a dish that lost a choice only reads as less safe.
List<Map<String, dynamic>> _variantRows(
  WeeklyMenuPlan plan, {
  required bool household,
}) {
  final cap = household ? kMaxHouseholdWeekVariants : kMaxWeekVariants;
  final changes = [
    for (final entry in plan.entries)
      for (final variant in entry.variants)
        if (!variant.isChoice) variant.toFirestore(entry.id),
  ];
  // A dish put back by Ångra can find the room taken meanwhile. A refused save
  // is shown; a swap left out would leave the dish judged as written.
  if (changes.length > cap) {
    throw StateError('The week holds ${changes.length} swaps, at most $cap');
  }
  return [
    ...changes,
    for (final entry in plan.entries)
      for (final variant in entry.variants)
        if (variant.isChoice &&
            variant.isWithinBounds &&
            entry.id.length <= kMaxVariantIdLength &&
            (!household || variant.reasonKey != null))
          (household ? _withoutPerson(variant) : variant).toFirestore(entry.id),
  ].take(cap).toList();
}

EntryVariant _withoutPerson(EntryVariant v) => v.personId == null
    ? v
    : EntryVariant(
        ingredientIndex: v.ingredientIndex,
        lineHash: v.lineHash,
        chosen: v.chosen,
        kind: v.kind,
        reasonKey: v.reasonKey,
        auto: v.auto,
      );

/// [entries] with each stored variant on its dish, at most the week's cap of
/// choices. A malformed choice and a row naming no dish on the week are
/// dropped; on a household week so is a choice naming a person or no
/// `reasonKey`. Every other row stays, past the cap too (BUT-2488).
List<WeeklyMenuPlanEntry> _withVariants(
  List<WeeklyMenuPlanEntry> entries,
  Object? raw, {
  required bool household,
}) {
  if (raw is! List || raw.isEmpty) return entries;
  final byEntry = <String, List<EntryVariant>>{};
  final cap = household ? kMaxHouseholdWeekVariants : kMaxWeekVariants;
  final onWeek = {for (final e in entries) e.id};
  var taken = 0;
  for (final row in raw) {
    final parsed = EntryVariant.fromFirestore(row);
    // A row whose dish was removed (a recipe scrub leaves it) does not use
    // up the cap.
    if (parsed == null || !onWeek.contains(parsed.entryId)) continue;
    if (parsed.variant.isChoice) {
      if (taken >= cap) continue;
      if (household &&
          (parsed.variant.personId != null ||
              parsed.variant.reasonKey == null)) {
        continue;
      }
      taken++;
    }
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
