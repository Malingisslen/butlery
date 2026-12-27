/// Who eats a week's lunches and middagar according to the usual week that
/// applied when the meals were placed (BUT-2539): roster member ids, or for a
/// household with no family entered how many.
library;

import 'package:collection/collection.dart';

import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/models/menu/slot_member_map.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

class MealEaters {
  MealEaters.members(List<String> this.memberIds)
    : assert(memberIds.isNotEmpty),
      count = null;
  const MealEaters.count(int this.count) : memberIds = null;

  final List<String>? memberIds;
  final int? count;

  @override
  bool operator ==(Object other) =>
      other is MealEaters &&
      other.count == count &&
      const ListEquality<String>().equals(other.memberIds, memberIds);

  @override
  int get hashCode =>
      Object.hash(count, const ListEquality<String>().hash(memberIds));
}

typedef UsualEaters = Map<DayOfWeek, Map<MealSlot, MealEaters>>;

Map<String, dynamic> usualEatersToFirestore(UsualEaters usual) => {
  for (final MapEntry(key: day, value: slots) in usual.entries)
    day.name: {
      for (final MapEntry(key: slot, value: eaters) in slots.entries)
        slot.name: eaters.memberIds ?? eaters.count,
    },
};

/// An empty list is skipped: nobody chose that no one eats, so the meal has
/// no usual eaters, as if the slot were missing. So is övrigt, which has none.
UsualEaters usualEatersFromFirestore(Object? raw) {
  final members = parseSlotMemberMap(raw);
  final counts = parseSlotCountMap(raw);
  return {
    for (final day in DayOfWeek.values)
      if ({
            for (final slot in kPresenceSlots)
              if (members[day]?[slot] case final ids? when ids.isNotEmpty)
                slot: MealEaters.members(ids)
              else if (counts[day]?[slot] case final count?)
                slot: MealEaters.count(count),
          }
          case final slots when slots.isNotEmpty)
        day: slots,
  };
}
