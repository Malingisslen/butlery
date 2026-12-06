/// Weekly menu plan model — calendar view of `MenuGenerator` output.
library;

import 'package:clock/clock.dart';
import 'package:butlery/core/types/app_timestamp.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/models/menu/slot_member_map.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:uuid/uuid.dart';

/// Meal slot for weekly planning. Frukost is intentionally absent — breakfast
/// recipes go in [ovrigt] alongside desserts, baking, mellanmål, fika, snacks.
enum MealSlot {
  lunch,
  middag,
  ovrigt;

  /// Whether multiple recipes per day are allowed in this slot.
  /// Lunch and middag are single-recipe; övrigt is the catch-all bucket.
  bool get isMulti => this == MealSlot.ovrigt;

  /// Swedish display label (lowercase, matches the design system).
  String get displayLabel {
    switch (this) {
      case MealSlot.lunch:
        return 'lunch';
      case MealSlot.middag:
        return 'middag';
      case MealSlot.ovrigt:
        return 'övrigt';
    }
  }

  static MealSlot fromName(String name) =>
      SerializationUtils.safeEnumByName(MealSlot.values, name, MealSlot.middag);
}

/// BUT-1611: the meal slots "who's home" applies to. Övrigt (snacks/baking)
/// has no presence concept, so presence — and the "Hela dagen" shortcut —
/// span lunch + middag only. Canonical: the service, viewmodel, and calendar
/// UI all reference this one list so the set can never drift between them.
const List<MealSlot> kPresenceSlots = [MealSlot.lunch, MealSlot.middag];

/// Day of the week. ISO order — Monday is index 0.
enum DayOfWeek {
  mon,
  tue,
  wed,
  thu,
  fri,
  sat,
  sun;

  /// Maps to `DateTime.weekday` (1=Mon..7=Sun).
  int get isoWeekday => index + 1;

  /// Swedish 3-letter label.
  String get displayLabel {
    switch (this) {
      case DayOfWeek.mon:
        return 'mån';
      case DayOfWeek.tue:
        return 'tis';
      case DayOfWeek.wed:
        return 'ons';
      case DayOfWeek.thu:
        return 'tor';
      case DayOfWeek.fri:
        return 'fre';
      case DayOfWeek.sat:
        return 'lör';
      case DayOfWeek.sun:
        return 'sön';
    }
  }

  static DayOfWeek fromDateTime(DateTime date) =>
      DayOfWeek.values[date.weekday - 1];

  static DayOfWeek fromName(String name) =>
      SerializationUtils.safeEnumByName(DayOfWeek.values, name, DayOfWeek.mon);
}

/// A single placement target inside one week: (day, slot). Lives next to the
/// enums it combines so service- and widget-layer consumers share one type
/// without a services-layer import (BUT-999).
typedef SlotTarget = ({DayOfWeek day, MealSlot slot});

/// A single placement of a recipe into a day + slot of the weekly plan.
///
/// Cached `recipeTitle` and `recipeImageUrl` keep the calendar renderable
/// offline and gracefully handle deleted recipes (entry stays as a tombstone
/// instead of crashing the view).
class WeeklyMenuPlanEntry {
  final String id;
  final DayOfWeek day;
  final MealSlot slot;
  final String recipeId;
  final String recipeTitle;
  final String? recipeImageUrl;

  /// Who put this dish on the ballot, for a dish a group poll voted in.
  ///
  /// Written ONLY by the group poll-close path (BUT-1971). A personal plan
  /// never fills it — but nothing in the type stops one, so that is a fact
  /// about today's callers rather than a guarantee. What holds it today is the
  /// personal service's signature: `WeeklyMenuPlanService.addEntry` has no such
  /// parameter.
  final String? proposedBy;

  /// Who voted for this dish in the poll that put it here. Same provenance as
  /// [proposedBy]: group poll-close only, empty everywhere else.
  final List<String> votedInBy;

  const WeeklyMenuPlanEntry({
    required this.id,
    required this.day,
    required this.slot,
    required this.recipeId,
    required this.recipeTitle,
    this.recipeImageUrl,
    this.proposedBy,
    this.votedInBy = const [],
  });

  /// The name to show: the recipe's own title when [current] is loaded, so a
  /// renamed recipe reads the same in the calendar as in the library, else
  /// [recipeTitle].
  String titleFor(Recipe? current) {
    final title = current?.title;
    return title == null || title.trim().isEmpty ? recipeTitle : title;
  }

  factory WeeklyMenuPlanEntry.create({
    required DayOfWeek day,
    required MealSlot slot,
    required String recipeId,
    required String recipeTitle,
    String? recipeImageUrl,
    String? proposedBy,
    List<String> votedInBy = const [],
  }) {
    return WeeklyMenuPlanEntry(
      id: const Uuid().v4(),
      day: day,
      slot: slot,
      recipeId: recipeId,
      recipeTitle: recipeTitle,
      recipeImageUrl: recipeImageUrl,
      proposedBy: proposedBy,
      votedInBy: votedInBy,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'day': day.name,
      'slot': slot.name,
      'recipeId': recipeId,
      'recipeTitle': recipeTitle,
      if (recipeImageUrl != null) 'recipeImageUrl': recipeImageUrl,
      // Omitted when absent so a personal plan does not grow two dead fields
      // per entry — the same shape `recipeImageUrl` already uses.
      if (proposedBy != null) 'proposedBy': proposedBy,
      if (votedInBy.isNotEmpty) 'votedInBy': votedInBy,
    };
  }

  factory WeeklyMenuPlanEntry.fromMap(Map<String, dynamic> data) {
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
    );
  }

  /// Every field is listed explicitly rather than spread from `this`, so a
  /// field added without a line here is dropped SILENTLY on every move. That is
  /// the one data-loss path on the provenance fields: `moveEntry` in both menu
  /// services rebuilds the entry through this method.
  WeeklyMenuPlanEntry copyWith({
    DayOfWeek? day,
    MealSlot? slot,
    String? proposedBy,
    List<String>? votedInBy,
  }) {
    return WeeklyMenuPlanEntry(
      id: id,
      day: day ?? this.day,
      slot: slot ?? this.slot,
      recipeId: recipeId,
      recipeTitle: recipeTitle,
      recipeImageUrl: recipeImageUrl,
      proposedBy: proposedBy ?? this.proposedBy,
      votedInBy: votedInBy ?? this.votedInBy,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is WeeklyMenuPlanEntry && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// A user's planned meals for one ISO week, persisted as a single Firestore
/// document keyed by `{userId}_{YYYY}-W{WW}`.
class WeeklyMenuPlan {
  final String id;
  final String userId;
  final DateTime weekStartDate;
  final List<WeeklyMenuPlanEntry> entries;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// BUT-648: Schema version for lazy migration on read.
  /// Default 1 — old docs without this field are treated as v1.
  final int schemaVersion;

  /// BUT-1611: who's home per (weekday, meal-slot), as roster memberIds
  /// (accounts AND diner profiles — same key space as
  /// `HouseholdRosterMember.memberId`). Presence is per meal, not per day:
  /// a diner can be home for middag but away at lunch on the same day. A slot
  /// WITHOUT an entry has no explicit selection, which downstream consumers
  /// treat as "everyone" (default whole-household filtering). An explicitly
  /// emptied slot is stored as an empty list and must NOT be read as "no
  /// filtering". Additive: docs saved before this field parse to an empty map.
  final Map<DayOfWeek, Map<MealSlot, List<String>>> presenceBySlot;

  /// BUT-2362: who was marked AWAY when [presenceBySlot] was set, same shape
  /// and key space. Written beside every explicit selection, so a member who
  /// joins the roster afterwards is in neither list and counts as home
  /// wherever this list decides who is home. Docs saved before this field
  /// parse to an empty map.
  final Map<DayOfWeek, Map<MealSlot, List<String>>> awayBySlot;

  /// BUT-2215: the id of the save that wrote this copy, or null for a week
  /// no current app has saved yet. Every save mints a new one.
  final String? revId;

  /// BUT-2215: the [revId] of the copy this one was built on, or null when
  /// that copy had none. `firestore.rules` (`weekSaveBuiltOnStored`) accepts
  /// an update that carries [revId] only when this equals the stored
  /// [revId], so a save built on a stale copy is refused instead of
  /// silently overwriting the save that landed first — however many saves
  /// either side queued.
  final String? baseRevId;

  /// BUT-2486: the week's boxes, at most one per day and meal. Docs saved
  /// before this field parse to an empty map.
  final Map<BoxSlot, Lunchbox> lunchboxes;

  /// "Vilka äter?": how many eat at (weekday, meal-slot), stored only when it
  /// differs from the ticked members. Docs without it parse to an empty map.
  final Map<DayOfWeek, Map<MealSlot, int>> eaterCounts;

  const WeeklyMenuPlan({
    required this.id,
    required this.userId,
    required this.weekStartDate,
    required this.entries,
    required this.createdAt,
    required this.updatedAt,
    this.schemaVersion = 1,
    this.presenceBySlot = const {},
    this.awayBySlot = const {},
    this.revId,
    this.baseRevId,
    this.lunchboxes = const {},
    this.eaterCounts = const {},
  });

  /// Creates an empty plan for the ISO week containing [date].
  factory WeeklyMenuPlan.empty({
    required String userId,
    required DateTime date,
  }) {
    final weekStart = IsoWeekUtils.weekStartOf(date);
    final now = clock.now();
    return WeeklyMenuPlan(
      id: IsoWeekUtils.weekIdFor(userId, weekStart),
      userId: userId,
      weekStartDate: weekStart,
      entries: const [],
      createdAt: now,
      updatedAt: now,
    );
  }

  /// First entry at [day]/[slot], or null. Use for lunch/middag (single-recipe slots).
  WeeklyMenuPlanEntry? entryAt(DayOfWeek day, MealSlot slot) {
    for (final entry in entries) {
      if (entry.day == day && entry.slot == slot) return entry;
    }
    return null;
  }

  /// All entries at [day]/[slot], in insertion order. Use for övrigt (multi-recipe slot).
  List<WeeklyMenuPlanEntry> entriesAt(DayOfWeek day, MealSlot slot) {
    return entries.where((e) => e.day == day && e.slot == slot).toList();
  }

  /// Whether [day]/[slot] is occupied. For multi slots, "occupied" means
  /// at least one entry exists; the distribution algorithm handles multi
  /// vs single semantics separately. A box (BUT-2486) at a lunch or middag
  /// is that meal, so it is occupied even without an entry.
  bool isOccupied(DayOfWeek day, MealSlot slot) {
    return entryAt(day, slot) != null || hasBoxAt(day, slot);
  }

  /// Whether [day]/[slot] is a lunch or middag that is a box (BUT-2486). No
  /// dish may be placed there: the calendar draws only the box. A box at
  /// övrigt sits beside its dishes, so it never blocks övrigt.
  bool hasBoxAt(DayOfWeek day, MealSlot slot) =>
      !slot.isMulti && lunchboxes.containsKey((day: day, slot: slot));

  /// The box at [day]/[slot], or null.
  Lunchbox? boxAt(DayOfWeek day, MealSlot slot) =>
      lunchboxes[(day: day, slot: slot)];

  bool get isEmpty => entries.isEmpty;
  bool get isNotEmpty => entries.isNotEmpty;

  /// Explicit presence selection for [day]/[slot], or null when the slot has
  /// none (= "everyone", the default). Never returns an empty list as a
  /// selection distinct from null — an explicitly-emptied slot is stored and
  /// returned as an empty list, which consumers must NOT read as "no filtering".
  List<String>? presentMemberIdsFor(DayOfWeek day, MealSlot slot) =>
      presenceBySlot[day]?[slot];

  /// BUT-2362: the members the allergen filter may leave out at [day]/[slot].
  ///
  /// Empty unless the slot holds a NON-EMPTY presence selection with an away
  /// list recorded beside it: an unset slot means everyone, an emptied one is
  /// read as "not said", and a selection saved before away lists existed
  /// cannot tell a later member from an absent one. Övrigt never has one.
  Set<String> allergenAwayIdsFor(DayOfWeek day, MealSlot slot) {
    final present = presentMemberIdsFor(day, slot);
    if (present == null || present.isEmpty) return const {};
    if (_guestsWidenAllergenCheck(day, slot, present)) return const {};
    final away = awayBySlot[day]?[slot];
    if (away == null) return const {};
    return away.toSet().difference(present.toSet());
  }

  /// A count only widens the allergen check: guests (more eating than ticked)
  /// have allergies the app cannot know, so the whole household is checked.
  bool _guestsWidenAllergenCheck(DayOfWeek d, MealSlot s, List<String> ids) =>
      (eaterCounts[d]?[s] ?? 0) > ids.length;

  /// The "Vilka äter?" count at [day]/[slot], or null when none is stored.
  int? eaterCountFor(DayOfWeek day, MealSlot slot) => eaterCounts[day]?[slot];

  /// BUT-1611: whether [memberId] is present for BOTH real meal slots of [day]
  /// — a slot with no explicit selection counts as "everyone present" (the
  /// default). The single owner of the "present the whole day" rule so the
  /// week-overview never drifts from the per-slot cells.
  bool isPresentWholeDay(DayOfWeek day, String memberId) {
    for (final slot in kPresenceSlots) {
      final ids = presentMemberIdsFor(day, slot);
      if (ids != null && !ids.contains(memberId)) return false;
    }
    return true;
  }

  /// BUT-1613: the effective serving count for [day]/[slot] — the stored
  /// eater count when there is one, else the number of members present when
  /// the slot has an explicit, NON-EMPTY selection, otherwise [fallback] (the
  /// recipe's own authored serving count).
  ///
  /// Both `null` (no selection = everyone/default) and `[]` (explicitly "nobody
  /// home") fall back to [fallback]: the shopping list buys the full amount
  /// rather than under-buying when presence was left unset or deliberately
  /// emptied — decided 2026-07-23. This is the shopping-list scaler's serving
  /// count (raw `ids.length`). Cooking mode derives its own count at the
  /// calendar call site, roster-filtered so it matches the portion number shown
  /// on the presence row; the two agree unless a member is removed from the
  /// roster after being marked present (then the stale id counts here but not
  /// there — a rare, bounded divergence).
  int servingsFor(DayOfWeek day, MealSlot slot, {required int fallback}) {
    final count = eaterCountFor(day, slot);
    if (count != null) return count;
    final ids = presentMemberIdsFor(day, slot);
    if (ids == null || ids.isEmpty) return fallback;
    return ids.length;
  }

  /// The plan as it stands once a new suggestion replaces the rest of the
  /// week: dishes on days that have already passed in the current week stay,
  /// because they were cooked and belong to the week's history. A future or
  /// past week has no such days and is emptied whole.
  WeeklyMenuPlan withoutEntriesFromToday(DateTime now) {
    if (IsoWeekUtils.weekStartOf(now) !=
        IsoWeekUtils.weekStartOf(weekStartDate)) {
      return copyWith(entries: const []);
    }
    final today = DayOfWeek.fromDateTime(now).index;
    return copyWith(
      entries: entries.where((e) => e.day.index < today).toList(),
    );
  }

  WeeklyMenuPlan copyWith({
    List<WeeklyMenuPlanEntry>? entries,
    DateTime? updatedAt,
    int? schemaVersion,
    Map<DayOfWeek, Map<MealSlot, List<String>>>? presenceBySlot,
    Map<DayOfWeek, Map<MealSlot, List<String>>>? awayBySlot,
    Map<BoxSlot, Lunchbox>? lunchboxes,
    Map<DayOfWeek, Map<MealSlot, int>>? eaterCounts,
  }) {
    return WeeklyMenuPlan(
      id: id,
      userId: userId,
      weekStartDate: weekStartDate,
      entries: entries ?? this.entries,
      createdAt: createdAt,
      updatedAt: updatedAt ?? clock.now(),
      schemaVersion: schemaVersion ?? this.schemaVersion,
      presenceBySlot: presenceBySlot ?? this.presenceBySlot,
      awayBySlot: awayBySlot ?? this.awayBySlot,
      lunchboxes: lunchboxes ?? this.lunchboxes,
      eaterCounts: eaterCounts ?? this.eaterCounts,
      revId: revId,
      baseRevId: baseRevId,
    );
  }

  /// The copy to save next: the same plan as a new revision built on this
  /// one. Every save of a week goes through this exactly once (BUT-2215).
  WeeklyMenuPlan nextRevision() => WeeklyMenuPlan(
    id: id,
    userId: userId,
    weekStartDate: weekStartDate,
    entries: entries,
    createdAt: createdAt,
    updatedAt: updatedAt,
    schemaVersion: schemaVersion,
    presenceBySlot: presenceBySlot,
    awayBySlot: awayBySlot,
    lunchboxes: lunchboxes,
    eaterCounts: eaterCounts,
    revId: const Uuid().v4(),
    baseRevId: revId,
  );

  Map<String, dynamic> toFirestore() {
    return {
      'userId': userId,
      'weekStartDate': AppTimestamp.fromDateTime(weekStartDate).toFirestore(),
      'entries': entries.map((e) => e.toMap()).toList(),
      'createdAt': AppTimestamp.fromDateTime(createdAt).toFirestore(),
      'updatedAt': AppTimestamp.fromDateTime(updatedAt).toFirestore(),
      'schemaVersion': schemaVersion,
      if (revId != null) 'revId': revId,
      if (baseRevId != null) 'baseRevId': baseRevId,
      if (presenceBySlot.isNotEmpty)
        'presenceBySlot': serializeSlotMemberMap(presenceBySlot),
      if (awayBySlot.isNotEmpty)
        'awayBySlot': serializeSlotMemberMap(awayBySlot),
      if (lunchboxes.isNotEmpty)
        'lunchboxes': Lunchbox.serializeAll(lunchboxes),
      if (eaterCounts.isNotEmpty)
        'eaterCounts': serializeSlotCountMap(eaterCounts),
    };
  }

  factory WeeklyMenuPlan.fromMap(String id, Map<String, dynamic> data) {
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
        WeeklyMenuPlanEntry.fromMap,
      ),
      createdAt: SerializationUtils.safeRequiredDateTime(data, 'createdAt'),
      updatedAt: SerializationUtils.safeRequiredDateTime(data, 'updatedAt'),
      schemaVersion: data['schemaVersion'] as int? ?? 1,
      presenceBySlot: parseSlotMemberMap(data['presenceBySlot']),
      awayBySlot: parseSlotMemberMap(data['awayBySlot']),
      lunchboxes: Lunchbox.parseAll(data['lunchboxes']),
      eaterCounts: parseSlotCountMap(data['eaterCounts']),
      revId: SerializationUtils.safeNullableString(data, 'revId'),
      baseRevId: SerializationUtils.safeNullableString(data, 'baseRevId'),
    );
  }
}
