/// The week table: a header row naming the meals, then one row per day with
/// lunch, middag and övrigt as cells.
///
/// Extracted from `calendar_weekly_menu_widget.dart` (BUT-542). The cells
/// themselves are in `calendar_slot_cells.dart` and their marks in
/// `calendar_markers.dart`; every callback is injected.
/// Week-nav header + overflow tray live in `calendar_header.dart`.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/week_entry_choices.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';
import 'package:butlery/widgets/menu/adapt/entry_swaps.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/leftover_evening_labels.dart';
import 'package:butlery/widgets/menu/calendar/calendar_choice_note.dart';
import 'package:butlery/widgets/menu/calendar/calendar_drag.dart';
import 'package:butlery/widgets/menu/calendar/calendar_household_cells.dart';
import 'package:butlery/widgets/menu/calendar/calendar_markers.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';
import 'package:butlery/widgets/menu/calendar/calendar_week_grid.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_row_meta.dart';

export 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart'
    show PresenceTapCallback, RecipeNavCallback, SlotTapCallback;

class CalendarWeekTable extends StatelessWidget {
  const CalendarWeekTable({
    super.key,
    required this.vm,
    required this.plan,
    required this.todayIndex,
    required this.roster,
    required this.onTapEmptySlot,
    required this.onTapRecipe,
    required this.onTapOvrigt,
    required this.onTapPresence,
    this.onTapMeal,
    required this.onTapLunchbox,
    this.onTapDay,
    this.ruleDays = const {},
    this.isLit,
    this.household,
  });

  final WeeklyMenuPlanViewModel vm;
  final WeeklyMenuPlan plan;

  /// "Jag placerar själv": whether a free place is lit because a tray dish
  /// fits there. Null lights nothing.
  final bool Function(DayOfWeek day, MealSlot slot)? isLit;

  /// Set on a household week: change lines and the view an account that
  /// cannot edit gets. Null leaves every cell as a personal week draws it.
  final HouseholdWeekViewModel? household;

  /// Opens the day's rule sheet (BUT-2490); null leaves the day names inert.
  final void Function(DayOfWeek day)? onTapDay;

  /// Days an active saved rule governs, computed by the caller at render.
  final Set<DayOfWeek> ruleDays;

  /// -1 when the visible week is not the current one.
  final int todayIndex;

  /// Empty for a solo account, which hides all presence UI.
  final List<HouseholdRosterMember> roster;
  final SlotTapCallback onTapEmptySlot;
  final RecipeNavCallback onTapRecipe;
  final void Function(DayOfWeek day) onTapOvrigt;
  final PresenceTapCallback onTapPresence;

  /// A tap on a planned dish. Null keeps the older direct behaviour.
  final SlotTapCallback? onTapMeal;

  /// A tap on a meal that is a lunchbox (BUT-2486).
  final void Function(DayOfWeek day, MealSlot slot) onTapLunchbox;

  bool get _family => roster.length > 1;

  @override
  Widget build(BuildContext context) {
    final entries = plan.entries;
    final boxVerdicts = {
      for (final at in plan.lunchboxes.keys) vm.boxVerdict(at.day, at.slot),
    }.whereType<LunchboxVerdict>().toSet();
    return CalendarWeekGrid(
      weekStart: plan.weekStartDate,
      todayIndex: todayIndex,
      onTapDay: vm.selectionMode ? null : onTapDay,
      markedDays: ruleDays,
      days: vm.shownDays,
      cellBuilder: (context, day, slot) => _DayCells(
        vm: vm,
        plan: plan,
        day: day,
        family: _family,
        roster: roster,
        onTapEmptySlot: onTapEmptySlot,
        onTapRecipe: onTapRecipe,
        onTapOvrigt: onTapOvrigt,
        onTapPresence: onTapPresence,
        onTapMeal: onTapMeal,
        onTapLunchbox: onTapLunchbox,
        isLit: isLit,
        household: household,
      ).cell(context, slot),
      footer: CalendarLegend(
        showNew:
            entries.any((e) => vm.isRecentlyPlaced(e.id)) ||
            plan.lunchboxes.keys.any(
              (at) =>
                  at.slot == MealSlot.lunch &&
                  vm.isLunchboxRecentlyPlaced(at.day),
            ),
        showAllergen:
            entries.any((e) => vm.isAllergenUnsafe(e.id)) ||
            boxVerdicts.contains(LunchboxVerdict.unsafe),
        // The eater line in each cell says it now, so the corner mark and its
        // legend entry stay off.
        showPresence: false,
        showChanged: entries.any(
          (e) => household?.noteFor(plan, e) != null,
        ),
        showLunchbox: plan.lunchboxes.keys.any(
          (at) =>
              !_isLeftovers(plan, at.day, at.slot) &&
              vm.boxVerdict(at.day, at.slot) != null,
        ),
        showLeftovers: plan.leftoverEvenings.isNotEmpty,
        showFixedDay: entries.any((e) => vm.isFixedDayBroken(e.id)),
        showSwapped: entries.any((e) => previousTitleOf(vm, e) != null),
        showDishSwap: entries.any((e) => entryHasSwap(vm, e)),
        showUnjudged:
            entries.any((e) => vm.isAllergenUnchecked(e.id)) ||
            boxVerdicts.contains(LunchboxVerdict.unjudged),
      ),
    );
  }
}

bool _isLeftovers(WeeklyMenuPlan plan, DayOfWeek day, MealSlot slot) =>
    slot == MealSlot.middag && plan.leftoverEvenings.containsKey(day);

/// The cells of one day, built from the plan and the view model.
class _DayCells {
  const _DayCells({
    required this.vm,
    required this.plan,
    required this.day,
    required this.family,
    required this.roster,
    required this.onTapEmptySlot,
    required this.onTapRecipe,
    required this.onTapOvrigt,
    required this.onTapPresence,
    this.onTapMeal,
    required this.onTapLunchbox,
    this.isLit,
    this.household,
  });

  final HouseholdWeekViewModel? household;

  bool get _readOnly => household?.isTeen ?? false;

  /// Marks the dish's change as seen when it is opened, then runs [open].
  VoidCallback _seenThen(WeeklyMenuPlanEntry entry, VoidCallback open) {
    return () {
      household?.markEntrySeen(entry);
      open();
    };
  }

  String? _cookName(WeeklyMenuPlanEntry entry) =>
      household?.active == true ? household!.nameOf(entry.cookId) : null;

  String? _noteFor(BuildContext context, WeeklyMenuPlanEntry entry) {
    final note = household?.noteFor(plan, entry);
    return note == null ? null : changedByText(context.l10n, note);
  }

  final WeeklyMenuPlanViewModel vm;
  final WeeklyMenuPlan plan;
  final DayOfWeek day;
  final bool Function(DayOfWeek day, MealSlot slot)? isLit;
  final bool family;
  final List<HouseholdRosterMember> roster;
  final SlotTapCallback onTapEmptySlot;
  final RecipeNavCallback onTapRecipe;
  final void Function(DayOfWeek day) onTapOvrigt;
  final PresenceTapCallback onTapPresence;

  /// A tap on a planned dish. Null keeps the older direct behaviour.
  final SlotTapCallback? onTapMeal;

  /// A tap on a meal that is a lunchbox (BUT-2486).
  final void Function(DayOfWeek day, MealSlot slot) onTapLunchbox;

  Widget cell(BuildContext context, MealSlot slot) =>
      slot == MealSlot.ovrigt ? _ovrigtCell(context) : _mealCell(context, slot);

  /// How many eat this meal: the "Vilka äter?" count, else the members home,
  /// else the whole household, less the other members known to be on a trip.
  /// Null for a solo account, which hides it.
  int? _eaters(MealSlot slot) {
    if (!family) return null;
    final ids = [for (final m in roster) m.memberId];
    return vm.tripOverlay.eatersWithoutOtherTravellers(
      plan,
      day,
      slot,
      plan.eaterCountFor(day, slot) ??
          plan.presentMemberIdsFor(day, slot)?.where(ids.contains).length ??
          ids.length,
      ids,
    );
  }

  bool _eatersDeviate(MealSlot slot) =>
      _whileAway(slot) != null || _eaters(slot) != roster.length;

  /// Hushållet del 5b: the count without the signed-in person, on a meal
  /// their own trip covers; null otherwise.
  int? _whileAway(MealSlot slot) {
    final eaters = _eaters(slot);
    if (eaters == null || plan.householdId == null) return null;
    final ids = [for (final m in roster) m.memberId];
    return vm.tripOverlay.eatersWithoutOwnTrip(plan, day, slot, eaters, ids);
  }

  /// The lunchbox portions this day's middag makes. An evening of leftovers
  /// is no box.
  int _boxesMadeHere() => plan.lunchboxes.values
      .where((b) => b.followsMiddag && b.fromDay == day && b.dinner == null)
      .fold(0, (sum, b) => sum + b.portions);

  /// Whether anything, a box or an evening, is made from this day's middag.
  bool get _feedsLater =>
      plan.lunchboxes.values.any((b) => b.followsMiddag && b.fromDay == day);

  String? _eatersMeta(AppLocalizations l10n, MealSlot slot) {
    final away = _whileAway(slot);
    final eaters = away ?? _eaters(slot);
    final boxes = slot == MealSlot.middag ? _boxesMadeHere() : 0;
    if (boxes > 0) {
      if (eaters == null) return l10n.weeklyMenuCellBoxesOnly(boxes);
      return away != null
          ? l10n.weeklyMenuCellEatersBoxesTraveller(eaters, boxes)
          : l10n.weeklyMenuCellEatersAndBoxes(eaters, boxes);
    }
    if (eaters == null) return null;
    return away != null
        ? l10n.weeklyMenuCellEatersTraveller(away)
        : l10n.weeklyMenuCellEaters(eaters);
  }

  String _boxMeta(AppLocalizations l10n, Lunchbox box) {
    if (box.dinner != null && box.fromDay != null) {
      return leftoverFromLabel(l10n, box.fromDay!);
    }
    if (box.followsMiddag) {
      return l10n.weeklyMenuCellBoxFrom(
        box.portions,
        box.fromDay!.displayLabel,
      );
    }
    final place = box.mealBoxLocation == MealBoxLocation.freezer
        ? l10n.weeklyMenuBoxPlaceFreezer
        : l10n.weeklyMenuBoxPlaceFridge;
    return l10n.weeklyMenuCellBoxStock(box.portions, place);
  }

  /// Grey for a box out of the fridge or freezer; for leftovers the colour of
  /// the middag they come from, in the order those middagar fall in the week.
  Color _boxEdge(BuildContext context, Lunchbox box) {
    final cs = Theme.of(context).colorScheme;
    final from = box.followsMiddag ? box.fromDay : null;
    if (from == null) return cs.outline;
    return _middagColor(cs, from);
  }

  Color _middagColor(ColorScheme cs, DayOfWeek from) {
    final sources = {
      for (final b in plan.lunchboxes.values)
        if (b.followsMiddag) b.fromDay!,
    }.toList()..sort((a, b) => a.index.compareTo(b.index));
    // Not primary: that is ink in both modes and vanishes on a dark cell.
    final palette = [cs.onSurface, cs.secondary, cs.tertiary];
    return palette[sources.indexOf(from) % palette.length];
  }

  Future<void> _switchBack(
    BuildContext context,
    String entryId,
    EntryChoiceNote choice,
  ) async {
    final undo = UndoSnackBar.capture(context);
    final message = context.l10n.weeklyMenuChoiceSwitchedBack(choice.original);
    final done = await vm.useOriginalLine(
      entryId,
      choice.variant.ingredientIndex,
    );
    if (!done) return;
    undo.show(
      message,
      onUndo: () => vm.restoreChoice(entryId, choice.variant),
    );
  }

  Widget _mealCell(BuildContext context, MealSlot slot) {
    if (plan.boxAt(day, slot) != null) return _boxCell(context, slot);
    final entry = plan.entryAt(day, slot);
    if (entry == null) {
      if (_readOnly) return const CalendarReadOnlyEmptyCell();
      return wrapAsDropTarget(
        context: context,
        vm: vm,
        day: day,
        slot: slot,
        child: CalendarEmptyCell(
          day: day,
          slot: slot,
          onTap: onTapEmptySlot,
          lit: isLit?.call(day, slot) ?? false,
          // Presence can be set before a dish exists, but a tap on the plus
          // adds a dish, so who is home is a long press here.
          onLongPress: family && !vm.selectionMode
              ? () => onTapPresence(day, slot)
              : null,
        ),
      );
    }
    final order = vm.placementOrderOf(entry.id);
    final selecting = vm.selectionMode;
    final l10n = context.l10n;
    final choice = vm.choiceNoteFor(entry);
    return wrapAsDropTarget(
      context: context,
      vm: vm,
      day: day,
      slot: slot,
      child: CalendarDishCell(
        title: vm.entryTitle(entry),
        meta: _eatersMeta(l10n, slot),
        metaBold: family && _eatersDeviate(slot),
        choiceNote: choice == null ? null : calendarChoiceNote(l10n, choice),
        moreChoices: choice?.more ?? 0,
        choiceSemanticsLabel: choice == null
            ? null
            : choiceSwitchBackLabel(l10n, choice),
        onChoiceTap: choice == null || _readOnly
            ? null
            : () => _switchBack(context, entry.id, choice),
        edgeColor: slot == MealSlot.middag && _feedsLater
            ? _middagColor(Theme.of(context).colorScheme, day)
            : null,
        marks: CalendarCellMarks(
          isNew: vm.isRecentlyPlaced(entry.id),
          allergenUnsafe: vm.isAllergenUnsafe(entry.id),
          fixedDayBroken: vm.isFixedDayBroken(entry.id),
          unjudged: vm.isAllergenUnchecked(entry.id),
          placementOrder: order,
          swappedFrom: previousTitleOf(vm, entry),
          dishSwap: entryHasSwap(vm, entry),
          cookName: _cookName(entry),
          changeNote: _noteFor(context, entry),
        ),
        semanticsLabel: selecting
            ? l10n.a11yWeeklyMenuSelectEntry
            : onTapMeal != null
            ? l10n.a11yMealActions(slot.displayLabel, day.displayLabel)
            : family
            ? l10n.a11yMenuSlotPresence(slot.displayLabel, day.displayLabel)
            : l10n.a11yMenuPlanRecipeOpen,
        semanticsValue: order == null
            ? null
            : l10n.a11yWeeklyMenuPlacementOrder(order),
        selectionMode: selecting,
        selected: vm.isSelected(entry.id),
        onTap: _seenThen(entry, () {
          if (_readOnly) {
            // A recipe this device can already read opens, and so may one
            // whose owner shared it with the household.
            if (vm.resolveForNavigation(entry.recipeId) != null ||
                (entry.recipeOwnerId?.isNotEmpty ?? false)) {
              onTapRecipe(entry);
            }
          } else if (selecting) {
            vm.toggleSelection(entry.id);
          } else if (onTapMeal != null) {
            onTapMeal!(day, slot);
          } else if (family) {
            onTapPresence(day, slot);
          } else {
            onTapRecipe(entry);
          }
        }),
        dragPayload: _readOnly
            ? null
            : MovePayload(entry, title: vm.entryTitle(entry)),
      ),
    );
  }

  /// A meal that is a lunchbox. Not a drop target and not draggable: a dish
  /// dropped here would sit unseen under the box. In selection mode it is
  /// inert, as a box is not an entry that can be moved.
  Widget _boxCell(BuildContext context, MealSlot slot) {
    final verdict = vm.boxVerdict(day, slot);
    final l10n = context.l10n;
    final lunch = slot == MealSlot.lunch;
    final box = plan.boxAt(day, slot);
    final leftovers = _isLeftovers(plan, day, slot);
    return CalendarDishCell(
      title: vm.boxTitle(day, slot) ?? l10n.lunchboxNoDish,
      meta: box == null ? null : _boxMeta(l10n, box),
      edgeColor: box == null ? null : _boxEdge(context, box),
      marks: CalendarCellMarks(
        isNew: lunch && vm.isLunchboxRecentlyPlaced(day),
        lunchbox: !leftovers,
        leftovers: leftovers,
        allergenUnsafe: verdict == LunchboxVerdict.unsafe,
        unjudged: verdict == LunchboxVerdict.unjudged,
      ),
      semanticsLabel: leftovers
          ? l10n.a11yLeftoverEveningOpen(leftoverDayName(l10n, day))
          : lunch
          ? l10n.a11yLunchboxOpen(day.displayLabel)
          : l10n.a11yBoxOpenAt(slot.displayLabel, day.displayLabel),
      onTap: () {
        if (!vm.selectionMode && !_readOnly) onTapLunchbox(day, slot);
      },
    );
  }

  /// Övrigt: a box there sits beside the dishes, drawn above them.
  Widget _ovrigtCell(BuildContext context) {
    final dishes = _ovrigtDishesCell(context);
    if (plan.boxAt(day, MealSlot.ovrigt) == null) return dishes;
    final box = _boxCell(context, MealSlot.ovrigt);
    if (plan.entriesAt(day, MealSlot.ovrigt).isEmpty) return box;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        box,
        Expanded(child: dishes),
      ],
    );
  }

  Widget _ovrigtDishesCell(BuildContext context) {
    final entries = plan.entriesAt(day, MealSlot.ovrigt);
    if (entries.isEmpty) {
      if (_readOnly) return const CalendarReadOnlyEmptyCell();
      return wrapAsDropTarget(
        context: context,
        vm: vm,
        day: day,
        slot: MealSlot.ovrigt,
        child: CalendarEmptyCell(
          day: day,
          slot: MealSlot.ovrigt,
          onTap: onTapEmptySlot,
          lit: isLit?.call(day, MealSlot.ovrigt) ?? false,
        ),
      );
    }
    final selecting = vm.selectionMode;
    final allSelected = entries.every((e) => vm.isSelected(e.id));
    final order = entries
        .map((e) => vm.placementOrderOf(e.id))
        .whereType<int>()
        .firstOrNull;
    final l10n = context.l10n;
    final first = entries.first;
    final choice = vm.choiceNoteFor(first);
    return wrapAsDropTarget(
      context: context,
      vm: vm,
      day: day,
      slot: MealSlot.ovrigt,
      child: CalendarDishCell(
        title: vm.entryTitle(first),
        extraCount: entries.length - 1,
        choiceNote: choice == null ? null : calendarChoiceNote(l10n, choice),
        moreChoices: choice?.more ?? 0,
        choiceSemanticsLabel: choice == null
            ? null
            : choiceSwitchBackLabel(l10n, choice),
        onChoiceTap: choice == null || _readOnly
            ? null
            : () => _switchBack(context, first.id, choice),
        marks: CalendarCellMarks(
          isNew: entries.any((e) => vm.isRecentlyPlaced(e.id)),
          allergenUnsafe: entries.any((e) => vm.isAllergenUnsafe(e.id)),
          fixedDayBroken: entries.any((e) => vm.isFixedDayBroken(e.id)),
          unjudged: entries.any((e) => vm.isAllergenUnchecked(e.id)),
          placementOrder: order,
          cookName: entries.length == 1 ? _cookName(entries.first) : null,
          changeNote: _noteFor(context, entries.first),
          swappedFrom: entries
              .map((e) => previousTitleOf(vm, e))
              .nonNulls
              .firstOrNull,
          dishSwap: entries.any((e) => entryHasSwap(vm, e)),
        ),
        semanticsLabel: selecting
            ? l10n.a11yWeeklyMenuSelectEntry
            : l10n.a11yWeeklyMenuOpenOvrigt(day.displayLabel),
        semanticsValue: order == null
            ? null
            : l10n.a11yWeeklyMenuPlacementOrder(order),
        selectionMode: selecting,
        selected: allSelected,
        onTap: () {
          for (final e in entries) {
            household?.markEntrySeen(e);
          }
          if (_readOnly) return;
          if (!selecting) return onTapOvrigt(day);
          // One tap chooses or clears every dish in the place.
          for (final e in entries) {
            if (vm.isSelected(e.id) == allSelected) vm.toggleSelection(e.id);
          }
        },
        dragPayload: entries.length == 1 && !_readOnly
            ? MovePayload(entries.first, title: vm.entryTitle(entries.first))
            : null,
      ),
    );
  }
}
