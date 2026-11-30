/// The on-disk shape of a week's per-(day, slot) eater counts ("Vilka äter?").
library;

import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// The range the sheet's stepper and the wish parser accept. A stored value
/// outside it is dropped on read rather than clamped, so a corrupt count can
/// never scale a shopping list to an absurd amount.
const int kMinEaterCount = 1;
const int kMaxEaterCount = 20;

bool isValidEaterCount(int count) =>
    count >= kMinEaterCount && count <= kMaxEaterCount;

Map<String, dynamic> serializeSlotCountMap(
  Map<DayOfWeek, Map<MealSlot, int>> bySlot,
) => bySlot.map(
  (day, slots) => MapEntry(
    day.name,
    slots.map((slot, count) => MapEntry(slot.name, count)),
  ),
);

/// Tolerant parse: unknown day or slot names and non-integer or out-of-range
/// values are skipped, never defaulted onto another key.
Map<DayOfWeek, Map<MealSlot, int>> parseSlotCountMap(dynamic raw) {
  if (raw is! Map) return const {};
  final result = <DayOfWeek, Map<MealSlot, int>>{};
  raw.forEach((dayKey, bySlot) {
    if (dayKey is! String || bySlot is! Map) return;
    final day = DayOfWeek.values.where((d) => d.name == dayKey).firstOrNull;
    if (day == null) return;
    final slots = <MealSlot, int>{};
    bySlot.forEach((slotKey, value) {
      if (slotKey is! String || value is! num) return;
      final slot = MealSlot.values.where((s) => s.name == slotKey).firstOrNull;
      if (slot == null || !value.isFinite) return;
      if (value != value.roundToDouble()) return;
      final count = value.toInt();
      if (isValidEaterCount(count)) slots[slot] = count;
    });
    if (slots.isNotEmpty) result[day] = slots;
  });
  return result;
}

/// A copy of [bySlot] with [day]/[slot] set to [count], or removed when
/// [count] is null. A day left with no slots is dropped.
Map<DayOfWeek, Map<MealSlot, int>> withSlotCount(
  Map<DayOfWeek, Map<MealSlot, int>> bySlot,
  DayOfWeek day,
  MealSlot slot,
  int? count,
) {
  final next = {
    for (final e in bySlot.entries) e.key: Map<MealSlot, int>.of(e.value),
  };
  final slots = next.putIfAbsent(day, () => {});
  if (count == null) {
    slots.remove(slot);
  } else {
    slots[slot] = count;
  }
  if (slots.isEmpty) next.remove(day);
  return next;
}
