// lib/services/menu/lunchbox_follow.dart

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show mapEquals;

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';

/// What an edit of the week's middagar did to the lunchboxes made from them
/// (meny-inkop step 3c). Each map is keyed by the box's meal.
class LunchboxFollowResult {
  const LunchboxFollowResult({
    required this.plan,
    this.followed = const {},
    this.newSource = const {},
    this.removed = const {},
    this.opened = const {},
  });

  final WeeklyMenuPlan plan;

  /// Boxes whose middag moved to another day before the lunch: the new day.
  final Map<BoxSlot, DayOfWeek> followed;

  /// Boxes whose middag no longer comes before the lunch and that were given
  /// another middag of the week: the day of that middag.
  final Map<BoxSlot, DayOfWeek> newSource;

  /// Boxes with no middag before them, taken out of the week.
  final Set<BoxSlot> removed;

  /// Leftover evenings (BUT-2540) taken out because their middag is gone or
  /// comes later than they do, with the box they had.
  final Map<DayOfWeek, Lunchbox> opened;

  bool get isEmpty => followed.isEmpty && newSource.isEmpty && removed.isEmpty;
}

/// Keeps same-week leftovers on the middag they are cooked from. Pure: the
/// boxes live in the week's own document, so the rewrite rides on the save
/// of the edit that caused it.
class LunchboxFollow {
  LunchboxFollow._();

  /// How far before the lunch a new source may be cooked (Malin 2026-11-28).
  /// A box that already has a source keeps it however far back it moved.
  static const int maxDaysBefore = 3;

  /// The middag a box on [day] is best made from in [plan]: the nearest one
  /// at most [maxDaysBefore] days before whose recipe suits a lunchbox, else
  /// the middag the day before. None before [earliest] is taken. Null when
  /// neither exists. Where guests need something (BUT-2546) a middag not known
  /// to be free of it is passed over, and without [recipeFor] none is known.
  static DayOfWeek? sourceFor(
    WeeklyMenuPlan plan,
    DayOfWeek day, {
    required bool Function(String recipeId) suitsLunchbox,
    Recipe? Function(String recipeId)? recipeFor,
    DayOfWeek earliest = DayOfWeek.mon,
  }) {
    bool forGuests(DayOfWeek from) =>
        PartyNeedsVerdict.worst(
          PartyNeedsVerdict.ofBox(
            plan,
            BoxSlots.lunch(day),
            Lunchbox(source: LunchboxSource.leftovers, fromDay: from),
            recipeFor ?? (_) => null,
          ),
        ) ==
        PartyNeedState.free;
    final floor = day.index - maxDaysBefore;
    for (var i = day.index - 1; i >= floor && i >= earliest.index; i--) {
      final middag = plan.entryAt(DayOfWeek.values[i], MealSlot.middag);
      if (middag != null &&
          suitsLunchbox(middag.recipeId) &&
          forGuests(DayOfWeek.values[i])) {
        return DayOfWeek.values[i];
      }
    }
    if (day.index == 0 || day.index - 1 < earliest.index) return null;
    final before = DayOfWeek.values[day.index - 1];
    return plan.entryAt(before, MealSlot.middag) == null || !forGuests(before)
        ? null
        : before;
  }

  /// [after]'s boxes rewritten for the middag edit that turned [before] into
  /// [after]. A box follows its middag by the middag's entry id; a new entry
  /// on the same day ("Byt rätt") keeps the day, so the box holds the new
  /// dish. A box whose middag no longer comes before the lunch gets a new
  /// source by [sourceFor], or is removed when there is none. Returns
  /// [after] itself when no box changed, so no extra write is made.
  static LunchboxFollowResult apply({
    required WeeklyMenuPlan before,
    required WeeklyMenuPlan after,
    required bool Function(String recipeId) suitsLunchbox,
    Recipe? Function(String recipeId)? recipeFor,
  }) {
    if (after.lunchboxes.isEmpty) return LunchboxFollowResult(plan: after);
    final boxes = <BoxSlot, Lunchbox>{};
    final followed = <BoxSlot, DayOfWeek>{};
    final newSource = <BoxSlot, DayOfWeek>{};
    final removed = <BoxSlot>{};
    final opened = <DayOfWeek, Lunchbox>{};
    for (final MapEntry(key: at, value: box) in after.lunchboxes.entries) {
      if (!box.followsMiddag) {
        boxes[at] = box;
        continue;
      }
      final from = box.fromDay!;
      final kept = _keptSource(before, after, from, at.day);
      if (kept == from) {
        boxes[at] = box;
        continue;
      }
      if (kept != null) {
        boxes[at] = box.withLeftovers(fromDay: kept);
        if (box.dinner == null) followed[at] = kept;
        continue;
      }
      if (at.slot == MealSlot.middag && box.dinner != null) {
        opened[at.day] = box;
        continue;
      }
      final other = sourceFor(
        after,
        at.day,
        suitsLunchbox: suitsLunchbox,
        recipeFor: recipeFor,
      );
      if (other == null) {
        removed.add(at);
      } else {
        boxes[at] = box.withLeftovers(fromDay: other);
        newSource[at] = other;
      }
    }
    if (mapEquals(boxes, after.lunchboxes)) {
      return LunchboxFollowResult(plan: after);
    }
    return LunchboxFollowResult(
      plan: after.copyWith(lunchboxes: boxes),
      followed: followed,
      newSource: newSource,
      removed: removed,
      opened: opened,
    );
  }

  /// [plan] with the boxes made from the middag on [fromDay] put back as
  /// [boxes] had them, where the place is free or holds the same box with
  /// only its middag changed. Returns [plan] itself when nothing went back.
  static WeeklyMenuPlan restore(
    WeeklyMenuPlan plan, {
    required DayOfWeek fromDay,
    required Map<BoxSlot, Lunchbox> boxes,
  }) {
    final restored = {...plan.lunchboxes};
    var changed = false;
    for (final MapEntry(key: at, value: box) in boxes.entries) {
      // Anything else was never made from this middag, and a box on or
      // before its day would stand where the middag is not cooked yet.
      if (!box.followsMiddag || box.fromDay != fromDay || !box.fitsOn(at.day)) {
        continue;
      }
      final now = restored[at];
      final free = now == null
          ? at.slot.isMulti ||
                (plan.entryAt(at.day, at.slot) == null &&
                    !(at.slot == MealSlot.middag && plan.isPartyOn(at.day)))
          : _sameBoxResourced(now, box);
      if (free) {
        restored[at] = box;
        changed = true;
      }
    }
    return changed ? plan.copyWith(lunchboxes: restored) : plan;
  }

  /// Whether [now] is [before] as [apply] re-sourced it: only the middag
  /// differs, so nobody has changed the box since.
  static bool _sameBoxResourced(Lunchbox now, Lunchbox before) =>
      now.followsMiddag &&
      now.fromDay != before.fromDay &&
      now.source == before.source &&
      now.portions == before.portions &&
      const ListEquality<String>().equals(now.takerIds, before.takerIds);

  /// The day the middag a box on [day] was made from is on in [after], when
  /// it is still a middag before [day]; null when the box needs a new source.
  static DayOfWeek? _keptSource(
    WeeklyMenuPlan before,
    WeeklyMenuPlan after,
    DayOfWeek from,
    DayOfWeek day,
  ) {
    final sourceId = before.entryAt(from, MealSlot.middag)?.id;
    if (sourceId != null) {
      final moved = after.entries.where((e) => e.id == sourceId).firstOrNull;
      if (moved != null) {
        return moved.slot == MealSlot.middag && moved.day.index < day.index
            ? moved.day
            : null;
      }
    }
    // Removed or replaced: a middag still on that day is the new dish.
    final now = after.entryAt(from, MealSlot.middag);
    return now != null && from.index < day.index ? from : null;
  }
}
