/// Lunchboxes on the personal weekly menu (BUT-2486).
library;

import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/models/menu/box_swaps.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';

/// One meal of the week: the place a box can stand (meny-inkop, 2026-11-30).
typedef BoxSlot = ({DayOfWeek day, MealSlot slot});

/// The codec between a [BoxSlot] and its key in the week's `lunchboxes`
/// map: the bare weekday for lunch and `<day>_<slot>` for middag and övrigt.
/// `firestore.rules` lists exactly these keys.
abstract final class BoxSlots {
  static BoxSlot lunch(DayOfWeek day) => (day: day, slot: MealSlot.lunch);

  /// Every meal of the week, day by day, in the order boxes are written.
  static final List<BoxSlot> all = List.unmodifiable([
    for (final day in DayOfWeek.values)
      for (final slot in MealSlot.values) (day: day, slot: slot),
  ]);

  static String keyOf(BoxSlot at) => at.slot == MealSlot.lunch
      ? at.day.name
      : '${at.day.name}_${at.slot.name}';

  /// The meal [key] names, or null for any other string.
  static BoxSlot? parse(String key) {
    for (final at in all) {
      if (keyOf(at) == key) return at;
    }
    return null;
  }
}

/// Where a day's lunchbox comes from.
enum LunchboxSource {
  /// Leftovers from a middag ("Rester").
  leftovers,

  /// Cooked ahead on a prep day ("Lagardag").
  prepDay,

  /// A dish the app suggested for the box.
  suggestion;

  /// An unknown name parses as [suggestion], whose recipe is stored on the
  /// box, so a box written by a newer app still names its dish.
  static LunchboxSource fromName(String name) =>
      SerializationUtils.safeEnumByName(
        LunchboxSource.values,
        name,
        LunchboxSource.suggestion,
      );
}

/// Why a middag is leftovers from an earlier middag of the week (BUT-2540).
enum LeftoverDinner {
  /// The app put it there: the first middag's recipe is enough for both.
  suggested,

  /// The wish asked for it, so a bigger batch is cooked when it has to be.
  asked,
}

/// The dish, how many boxes and who takes one.
class Lunchbox {
  final LunchboxSource source;

  /// The dish, stored for every box except same-week leftovers. Those follow
  /// the middag on [fromDay] live, so a changed middag never leaves a box
  /// pointing at a dish nobody cooked.
  final String? recipeId;
  final String? recipeTitle;

  /// The middag the leftovers come from. Only for [LunchboxSource.leftovers].
  final DayOfWeek? fromDay;

  /// Leftovers from the previous week's middag (Sunday → Monday's lunch).
  /// That week is another document, which is never read for this, so the
  /// dish is stored on the box instead.
  final bool fromPreviousWeek;

  /// Number of boxes, at least 1.
  final int portions;

  /// Roster member ids (accounts and diner profiles, the same key space as
  /// the week's presence) of the people who take a box. Empty = not said,
  /// which the allergen check reads as the whole household.
  final List<String> takerIds;

  /// The fridge or freezer box this is taken from (part 5), with the
  /// box's place and date copied so the take can recreate a deleted box.
  /// Stored as previous-week leftovers with a dish, the one shape an app from
  /// parts 1-4 neither buys nor drops; such an app saving the week loses
  /// these three fields and keeps a plain leftover.
  final String? mealBoxId;
  final MealBoxLocation? mealBoxLocation;
  final DateTime? mealBoxStoredOn;

  /// What [recipeId] was swapped for when the food was cooked (BUT-2488).
  /// Empty for a box that follows a middag, whose own swaps count
  /// ([variantsIn]).
  final List<EntryVariant> swaps;

  /// Set on a leftover evening the app placed; see
  /// [WeeklyMenuPlanLunchboxes.leftoverEvenings]. A box put on a middag by
  /// hand has none and is never judged again or filled. An app from before
  /// BUT-2540 drops it on save.
  final LeftoverDinner? dinner;

  const Lunchbox({
    required this.source,
    this.recipeId,
    this.recipeTitle,
    this.fromDay,
    this.fromPreviousWeek = false,
    this.portions = 1,
    this.takerIds = const [],
    this.mealBoxId,
    this.mealBoxLocation,
    this.mealBoxStoredOn,
    this.swaps = const [],
    this.dinner,
  });

  Lunchbox withSwaps(List<EntryVariant> swaps) => Lunchbox(
    source: source,
    recipeId: recipeId,
    recipeTitle: recipeTitle,
    fromDay: fromDay,
    fromPreviousWeek: fromPreviousWeek,
    portions: portions,
    takerIds: takerIds,
    mealBoxId: mealBoxId,
    mealBoxLocation: mealBoxLocation,
    mealBoxStoredOn: mealBoxStoredOn,
    swaps: swaps,
    dinner: dinner,
  );

  Lunchbox withTakers(List<String> takerIds, {required int portions}) =>
      Lunchbox(
        source: source,
        recipeId: recipeId,
        recipeTitle: recipeTitle,
        fromDay: fromDay,
        fromPreviousWeek: fromPreviousWeek,
        portions: portions,
        takerIds: takerIds,
        mealBoxId: mealBoxId,
        mealBoxLocation: mealBoxLocation,
        mealBoxStoredOn: mealBoxStoredOn,
        swaps: swaps,
        dinner: dinner,
      );

  /// A lunch from a box in the fridge or freezer.
  factory Lunchbox.fromStock(
    MealBox box, {
    int portions = 1,
    List<String> takerIds = const [],
  }) => Lunchbox(
    source: LunchboxSource.leftovers,
    fromPreviousWeek: true,
    recipeId: box.recipeId,
    recipeTitle: box.recipeTitle,
    portions: portions,
    takerIds: takerIds,
    mealBoxId: box.id,
    mealBoxLocation: box.location,
    mealBoxStoredOn: box.storedOn,
    swaps: box.swaps,
  );

  bool get isFromStock =>
      MealBox.isValidId(mealBoxId) &&
      mealBoxStoredOn != null &&
      (recipeTitle?.isNotEmpty ?? false);

  /// Whether the dish is the middag on [fromDay] of the same week.
  bool get followsMiddag =>
      source == LunchboxSource.leftovers &&
      !fromPreviousWeek &&
      fromDay != null;

  /// Whether the box can stand on [day], at any meal: a box made from a
  /// middag only on a later day than that middag's.
  bool fitsOn(DayOfWeek day) => !followsMiddag || fromDay!.index < day.index;

  /// The recipe this box holds in [plan], or null when it cannot be told:
  /// same-week leftovers from a day without a middag, or a box with no dish.
  String? recipeIdIn(WeeklyMenuPlan plan) {
    if (followsMiddag) return middagIn(plan)?.recipeId;
    final id = recipeId;
    return id == null || id.isEmpty ? null : id;
  }

  /// The middag of [plan] this box is leftovers of; null for a box that does
  /// not follow one.
  WeeklyMenuPlanEntry? middagIn(WeeklyMenuPlan plan) =>
      followsMiddag ? plan.entryAt(fromDay!, MealSlot.middag) : null;

  /// What the dish in this box was chosen or swapped to in [plan].
  List<EntryVariant> variantsIn(WeeklyMenuPlan plan) =>
      followsMiddag ? middagIn(plan)?.variants ?? const [] : swaps;

  /// These leftovers with another middag or another number of portions.
  Lunchbox withLeftovers({DayOfWeek? fromDay, int? portions}) => Lunchbox(
    source: source,
    fromDay: fromDay ?? this.fromDay,
    portions: portions ?? this.portions,
    takerIds: takerIds,
    dinner: dinner,
  );

  Map<String, dynamic> toMap() => {
    'source': source.name,
    if (!followsMiddag && recipeId != null) 'recipeId': recipeId,
    if (!followsMiddag && recipeTitle != null) 'recipeTitle': recipeTitle,
    if (fromDay != null) 'fromDay': fromDay!.name,
    if (fromPreviousWeek) 'fromPreviousWeek': true,
    'portions': portions,
    'takerIds': takerIds,
    if (mealBoxId != null) 'mealBoxId': mealBoxId,
    if (mealBoxLocation != null) 'mealBoxLocation': mealBoxLocation!.name,
    if (mealBoxStoredOn != null)
      'mealBoxStoredOn': MealBox.dateKey(mealBoxStoredOn!),
    if (!followsMiddag && swaps.isNotEmpty) 'swaps': BoxSwaps.toList(swaps),
    if (dinner != null) 'dinner': dinner!.name,
  };

  factory Lunchbox.fromMap(Map<String, dynamic> data) {
    final source = LunchboxSource.fromName(
      SerializationUtils.safeString(data, 'source'),
    );
    final fromDayName = SerializationUtils.safeNullableString(data, 'fromDay');
    final fromDay = fromDayName == null
        ? null
        : DayOfWeek.values.where((d) => d.name == fromDayName).firstOrNull;
    final portions = SerializationUtils.safeInt(
      data,
      'portions',
      defaultValue: 1,
    );
    return Lunchbox(
      source: source,
      recipeId: SerializationUtils.safeNullableString(data, 'recipeId'),
      recipeTitle: SerializationUtils.safeNullableString(data, 'recipeTitle'),
      fromDay: fromDay,
      fromPreviousWeek: data['fromPreviousWeek'] == true,
      portions: portions < 1 ? 1 : portions,
      takerIds: SerializationUtils.safeStringList(data, 'takerIds'),
      mealBoxId: SerializationUtils.safeNullableString(data, 'mealBoxId'),
      mealBoxLocation: switch (SerializationUtils.safeNullableString(
        data,
        'mealBoxLocation',
      )) {
        null => null,
        final name => MealBoxLocation.fromName(name),
      },
      mealBoxStoredOn: SerializationUtils.safeDateTime(
        data,
        'mealBoxStoredOn',
      ),
      swaps: BoxSwaps.fromList(data['swaps']),
      dinner: LeftoverDinner.values
          .where((d) => d.name == data['dinner'])
          .firstOrNull,
    );
  }

  /// Tolerant parse of the week's `lunchboxes` map. An unknown key or a
  /// malformed box is skipped rather than moved onto another meal.
  static Map<BoxSlot, Lunchbox> parseAll(dynamic raw) {
    if (raw is! Map) return const {};
    final result = <BoxSlot, Lunchbox>{};
    raw.forEach((key, value) {
      if (key is! String || value is! Map) return;
      final at = BoxSlots.parse(key);
      if (at == null) return;
      result[at] = Lunchbox.fromMap(Map<String, dynamic>.from(value));
    });
    return result;
  }

  static Map<String, dynamic> serializeAll(Map<BoxSlot, Lunchbox> boxes) => {
    for (final at in BoxSlots.all)
      if (boxes[at] case final box?) BoxSlots.keyOf(at): box.toMap(),
  };
}

/// Editing a week's boxes.
extension WeeklyMenuPlanLunchboxes on WeeklyMenuPlan {
  /// This week with [box] at [at]. A box at a lunch or middag IS that meal,
  /// so a dish already in `entries` there is removed: the same meal must not
  /// be planned, shopped for or checked twice. At övrigt the box sits beside
  /// the dishes. The week itself when [at] is a party's middag (BUT-2546):
  /// food for the guests is cooked, not taken out of a box.
  WeeklyMenuPlan withBox(BoxSlot at, Lunchbox box) => _isPartyMiddag(at)
      ? this
      : copyWith(
          entries: [
            for (final e in entries)
              if (at.slot.isMulti || !(e.day == at.day && e.slot == at.slot)) e,
          ],
          lunchboxes: {...lunchboxes, at: box},
        );

  bool _isPartyMiddag(BoxSlot at) =>
      at.slot == MealSlot.middag && isPartyOn(at.day);

  /// The leftover evenings the app placed (BUT-2540), by day.
  Map<DayOfWeek, Lunchbox> get leftoverEvenings => {
    for (final MapEntry(key: at, value: box) in lunchboxes.entries)
      if (at.slot == MealSlot.middag && box.dinner != null && box.followsMiddag)
        at.day: box,
  };

  /// The dish [day]'s leftover evening holds, as a middag of that day; null
  /// without an evening or without its middag. A stand-in for what reads a
  /// day's dish: it is in no `entries`, so it must never be saved or edited.
  WeeklyMenuPlanEntry? leftoverDishAt(DayOfWeek day) {
    final source = leftoverEvenings[day]?.middagIn(this);
    if (source == null) return null;
    return WeeklyMenuPlanEntry(
      id: 'leftovers-${day.name}',
      day: day,
      slot: MealSlot.middag,
      recipeId: source.recipeId,
      recipeTitle: source.recipeTitle,
      recipeImageUrl: source.recipeImageUrl,
      recipeOwnerId: source.recipeOwnerId,
      variants: source.variants,
    );
  }

  /// What stands on each day and meal: the week's own dishes and, for a
  /// leftover evening, its [leftoverDishAt]. For reading only.
  List<WeeklyMenuPlanEntry> get dishesWithEvenings => [
    ...entries,
    for (final day in leftoverEvenings.keys) ?leftoverDishAt(day),
  ];

  /// This week without the leftover evenings whose middag is gone.
  WeeklyMenuPlan get withoutOrphanEvenings {
    final orphans = [
      for (final MapEntry(key: day, value: box) in leftoverEvenings.entries)
        if (entryAt(box.fromDay!, MealSlot.middag) == null) day,
    ];
    if (orphans.isEmpty) return this;
    return copyWith(
      lunchboxes: {...lunchboxes}
        ..removeWhere(
          (at, _) => at.slot == MealSlot.middag && orphans.contains(at.day),
        ),
    );
  }

  /// This week with [evenings] back where their middag is and the evening is
  /// still free.
  WeeklyMenuPlan withEveningsBack(Map<DayOfWeek, Lunchbox> evenings) {
    var week = this;
    for (final MapEntry(key: day, value: box) in evenings.entries) {
      if (isOccupied(day, MealSlot.middag) ||
          entryAt(box.fromDay!, MealSlot.middag) == null) {
        continue;
      }
      week = week.withBox((day: day, slot: MealSlot.middag), box);
    }
    return week;
  }

  WeeklyMenuPlan withLunchbox(DayOfWeek day, Lunchbox box) =>
      withBox(BoxSlots.lunch(day), box);

  WeeklyMenuPlan withoutBox(BoxSlot at) =>
      copyWith(lunchboxes: {...lunchboxes}..remove(at));

  WeeklyMenuPlan withoutLunchbox(DayOfWeek day) =>
      withoutBox(BoxSlots.lunch(day));

  /// This week with the box at [from] moved to [to] (meny-inkop): whatever
  /// stands at [to] trades places with it. Another box there swaps with it;
  /// at a lunch or middag a dish there takes [from]'s place; at övrigt the
  /// dishes stay and the box joins them. The week itself when there is no
  /// box, or when a box made from a middag would land on or before that
  /// middag's day, where it is not cooked yet. Nor is a party sent to a day
  /// that is over ([WeeklyMenuPlanParties.tradeEndsNeeds]), except by Ångra
  /// ([takingBack]).
  WeeklyMenuPlan withBoxMoved(
    BoxSlot from,
    BoxSlot to, {
    bool takingBack = false,
  }) {
    final box = lunchboxes[from];
    if (box == null || from == to) return this;
    final betweenMiddagar =
        from.slot == MealSlot.middag && to.slot == MealSlot.middag;
    if (_isPartyMiddag(to) &&
        (!betweenMiddagar || entryAt(to.day, MealSlot.middag) == null)) {
      return this;
    }
    if (!takingBack && betweenMiddagar && tradeEndsNeeds(from.day, to.day)) {
      return this;
    }
    final other = lunchboxes[to];
    if (!box.fitsOn(to.day)) return this;
    if (other != null && !other.fitsOn(from.day)) return this;
    final boxes = {...lunchboxes}..remove(from);
    boxes[to] = box;
    if (other != null) boxes[from] = other;
    final dishMoves = other == null && !to.slot.isMulti;
    final moved = copyWith(
      entries: [
        for (final e in entries)
          if (dishMoves && e.day == to.day && e.slot == to.slot)
            e.copyWith(day: from.day, slot: from.slot)
          else
            e,
      ],
      lunchboxes: boxes,
    );
    return betweenMiddagar ? moved.withPartiesTraded(from.day, to.day) : moved;
  }

  /// Whether [withBoxMoved] would change the week.
  bool canMoveBox(BoxSlot from, BoxSlot to) =>
      !identical(withBoxMoved(from, to), this);

  /// This week without the boxes whose STORED dish is [recipeId]. Same-week
  /// leftovers follow their middag, which the entry scrub already removes.
  /// A box from the fridge or freezer stays: the food is still there, and
  /// its name is kept on the box. A leftover evening without its middag goes.
  WeeklyMenuPlan withoutLunchboxesOf(String recipeId) => copyWith(
    lunchboxes: {
      for (final e in lunchboxes.entries)
        if (e.value.followsMiddag ||
            e.value.isFromStock ||
            e.value.recipeId != recipeId)
          e.key: e.value,
    },
  ).withoutOrphanEvenings;
}
