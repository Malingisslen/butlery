/// Cooked food kept as boxes in the fridge or freezer (BUT-2486, part 5).
library;

import 'dart:math' as math;

import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/models/menu/box_swaps.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

enum MealBoxLocation {
  fridge,
  freezer;

  static MealBoxLocation fromName(String name) =>
      SerializationUtils.safeEnumByName(
        MealBoxLocation.values,
        name,
        MealBoxLocation.fridge,
      );
}

/// One dish in the fridge or freezer, stored at `users/{uid}/meal_boxes/{id}`
/// or, shared, `households/{hid}/household_meal_boxes/{id}`.
///
/// One box is one portion. [count] is what the user put in or corrected to;
/// [takes] holds one entry per date the week takes from it, keyed by the
/// date, so choosing, changing or removing a box sets or deletes a single
/// key and a repeated save cannot take twice.
class MealBox {
  /// Largest [count] the rules accept, and the stepper's ceiling.
  static const int maxCount = 99;

  static const int maxTakes = 60;

  static const int maxTitleLength = 200;

  final String id;
  final String? recipeId;

  /// Kept on the box: the recipe can be deleted while the food is still there.
  final String recipeTitle;
  final MealBoxLocation location;

  /// When the food was cooked or frozen.
  final DateTime storedOn;
  final int count;
  final Map<String, int> takes;

  /// What the recipe was swapped for when this was cooked ([BoxSwaps]).
  final List<EntryVariant> swaps;
  final DateTime? updatedAt;

  /// Who last wrote a household's box. Read only: the repository stamps it on
  /// each write; a box's own value is never written back.
  final String? updatedBy;

  const MealBox({
    required this.id,
    this.recipeId,
    required this.recipeTitle,
    required this.location,
    required this.storedOn,
    this.count = 0,
    this.takes = const {},
    this.swaps = const [],
    this.updatedAt,
    this.updatedBy,
  });

  /// This box with a new count, place or date. Everything else, its swaps
  /// included, comes along, so a rebuilt box is still the same food.
  MealBox copyWith({
    String? id,
    MealBoxLocation? location,
    DateTime? storedOn,
    int? count,
    Map<String, int>? takes,
    DateTime? Function()? updatedAt,
  }) => MealBox(
    id: id ?? this.id,
    recipeId: recipeId,
    recipeTitle: recipeTitle,
    location: location ?? this.location,
    storedOn: storedOn ?? this.storedOn,
    count: count ?? this.count,
    takes: takes ?? this.takes,
    swaps: swaps,
    updatedAt: updatedAt == null ? this.updatedAt : updatedAt(),
    updatedBy: updatedBy,
  );

  int get taken => takes.values.fold(0, (total, n) => total + n);

  /// Boxes not yet planned for a lunch. Never below 0 on screen, even when a
  /// correction lowered [count] under what lunches already take.
  int get remaining => math.max(0, count - taken);

  /// The take keys whose lunch date is before [today]: that food is eaten.
  Iterable<String> pastTakeKeys(DateTime today) {
    final cutoff = dateKey(today);
    return takes.keys.where((k) => k.compareTo(cutoff) < 0);
  }

  factory MealBox.fromMap(String id, Map<String, dynamic> data) {
    final rawTakes = data['takes'];
    return MealBox(
      id: id,
      recipeId: SerializationUtils.safeNullableString(data, 'recipeId'),
      recipeTitle: SerializationUtils.safeString(data, 'recipeTitle'),
      location: MealBoxLocation.fromName(
        SerializationUtils.safeString(data, 'location'),
      ),
      storedOn: SerializationUtils.safeRequiredDateTime(data, 'storedOn'),
      count: math.max(0, SerializationUtils.safeInt(data, 'count')),
      takes: {
        if (rawTakes is Map)
          for (final e in rawTakes.entries)
            if (e.key is String && e.value is int && (e.value as int) > 0)
              e.key as String: e.value as int,
      },
      swaps: BoxSwaps.fromList(data['swaps']),
      updatedAt: SerializationUtils.safeDateTime(data, 'updatedAt'),
      updatedBy: SerializationUtils.safeNullableString(data, 'updatedBy'),
    );
  }

  /// `yyyy-mm-dd`, which sorts as a date.
  static String dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static final RegExp _idPattern = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

  /// A box id read back from a week, whose lunchbox map the rules leave
  /// unchecked, is used as a document id only when it is a plain id.
  static bool isValidId(String? id) => id != null && _idPattern.hasMatch(id);

  static String clampTitle(String title) => title.length > maxTitleLength
      ? title.substring(0, maxTitleLength)
      : title;
}

/// One change to a box's [MealBox.takes]: [portions] taken on
/// [key], or the take removed when null. Carries the box's identity so the
/// write succeeds, recreating the box, even when its document is gone.
class MealBoxTake {
  final String boxId;
  final String key;
  final int? portions;
  final String? recipeId;
  final String recipeTitle;
  final MealBoxLocation location;
  final DateTime storedOn;
  final List<EntryVariant> swaps;

  const MealBoxTake({
    required this.boxId,
    required this.key,
    required this.portions,
    required this.recipeId,
    required this.recipeTitle,
    required this.location,
    required this.storedOn,
    this.swaps = const [],
  });

  /// The box takes that turn [before]'s lunchboxes into [after]'s. Empty when
  /// nothing about a box from stock changed, so an ordinary week save writes
  /// nothing extra.
  static List<MealBoxTake> between(
    WeeklyMenuPlan? before,
    WeeklyMenuPlan after,
  ) {
    final result = <MealBoxTake>[];
    for (final day in DayOfWeek.values) {
      final old = _takenOn(before, day);
      final now = _takenOn(after, day);
      if (old.isEmpty && now.isEmpty) continue;
      final key = MealBox.dateKey(
        after.weekStartDate.add(Duration(days: day.index)),
      );
      for (final id in {...old.keys, ...now.keys}) {
        final wasTaken = old[id];
        final nowTaken = now[id];
        if (wasTaken?.portions == nowTaken?.portions) continue;
        result.add(
          nowTaken == null
              ? _of(wasTaken!.box, key, null)
              : _of(nowTaken.box, key, nowTaken.portions),
        );
      }
    }
    return result;
  }

  /// The stock boxes [plan] takes from on [day], each with the portions of
  /// every meal that day added up: a date has one take per box, so a lunch
  /// and a middag from the same box share it (meny-inkop, 2026-11-30).
  static Map<String, ({Lunchbox box, int portions})> _takenOn(
    WeeklyMenuPlan? plan,
    DayOfWeek day,
  ) {
    final result = <String, ({Lunchbox box, int portions})>{};
    if (plan == null) return result;
    for (final slot in MealSlot.values) {
      final box = plan.boxAt(day, slot);
      if (box == null || !box.isFromStock) continue;
      final id = box.mealBoxId!;
      final seen = result[id];
      result[id] = (
        box: seen?.box ?? box,
        portions: (seen?.portions ?? 0) + box.portions,
      );
    }
    return result;
  }

  static MealBoxTake _of(Lunchbox box, String key, int? portions) =>
      MealBoxTake(
        boxId: box.mealBoxId!,
        key: key,
        portions: portions,
        recipeId: box.recipeId,
        recipeTitle: MealBox.clampTitle(box.recipeTitle!),
        location: box.mealBoxLocation ?? MealBoxLocation.fridge,
        storedOn: box.mealBoxStoredOn!,
        swaps: box.swaps,
      );
}
