import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu/leftover_evening_view.dart';
import 'package:butlery/viewmodels/menu/party_week_view.dart';
import 'package:butlery/widgets/menu/party/party_row_meta.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';
import 'package:butlery/widgets/menu/calendar/calendar_markers.dart';
import 'package:butlery/widgets/menu/calendar/leftover_evening_labels.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';
import 'package:butlery/widgets/menu/calendar/move_picker.dart';
import 'package:butlery/widgets/menu/calendar/move_with_undo.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_row_meta.dart';

/// "En måltid i taget": one meal type at a time, always seven day rows. A row
/// is moved by its handle only, so scrolling the list never starts a move.
class WeekMealList extends StatefulWidget {
  const WeekMealList({
    super.key,
    required this.vm,
    required this.plan,
    required this.onTapEmptySlot,
    required this.onTapMeal,
    required this.onTapOvrigt,
    this.onTapBox,
    this.roster = const [],
    this.readOnly = false,
    this.onTapRecipe,
    this.household,
    this.partyEnabled = partyDinnerEnabled,
  });

  final bool Function() partyEnabled;

  final WeeklyMenuPlanViewModel vm;
  final WeeklyMenuPlan plan;
  final SlotTapCallback onTapEmptySlot;
  final SlotTapCallback onTapMeal;
  final void Function(DayOfWeek day) onTapOvrigt;
  final SlotTapCallback? onTapBox;

  /// Who lives here; one person hides the "N äter" line.
  final List<HouseholdRosterMember> roster;

  /// A teen's household week: no move, no add, no actions; a dish opens its
  /// recipe through [onTapRecipe] when this device can read it.
  final bool readOnly;
  final ValueChanged<WeeklyMenuPlanEntry>? onTapRecipe;

  /// Set on a household week: who cooks and who changed a dish.
  final HouseholdWeekViewModel? household;

  @override
  State<WeekMealList> createState() => _WeekMealListState();
}

class _WeekMealListState extends State<WeekMealList> {
  MealSlot _slot = MealSlot.middag;

  static const _order = [MealSlot.middag, MealSlot.lunch, MealSlot.ovrigt];

  String _addLabel(BuildContext context, MealSlot slot) => switch (slot) {
    MealSlot.lunch => context.l10n.weeklyMenuListAddLunch,
    MealSlot.middag => context.l10n.weeklyMenuListAddMiddag,
    MealSlot.ovrigt => context.l10n.weeklyMenuListAddOvrigt,
  };

  // "Min resa" draws only the trip's days (hushållet del 5b).
  List<DayOfWeek> get _days => [
    for (final day in DayOfWeek.values)
      if (widget.vm.shownDays?.contains(day) ?? true) day,
  ];

  bool get _partyOn => widget.partyEnabled();

  /// What the rows show: the dishes, and the boxes that stand among them.
  int _count(MealSlot slot) {
    final days = _days;
    final dishes = widget.plan.entries.where(
      (e) =>
          e.slot == slot &&
          days.contains(e.day) &&
          !shownAsCourse(widget.plan, e, on: _partyOn),
    );
    final boxes = days.where((day) => widget.vm.boxAt(day, slot) != null);
    return dishes.length + boxes.length;
  }

  List<WeeklyMenuPlanEntry> _entriesAt(DayOfWeek day) => [
    for (final e in widget.vm.entriesAt(day, _slot))
      if (!shownAsCourse(widget.plan, e, on: _partyOn)) e,
  ];

  WeeklyMenuPlanEntry? _entryAt(DayOfWeek day) => _entriesAt(day).firstOrNull;

  void _onReorder(int from, int to) {
    final days = _days;
    final entry = _entryAt(days[from]);
    if (widget.readOnly || entry == null || to == from) return;
    // The party's guests are asked about first, or the move refused with a
    // reason, as for a drag in the calendar.
    if (widget.plan.makesPartyMain(entry, days[to], _slot) ||
        widget.plan.moveEndsNeeds(entry, days[to], _slot) ||
        widget.vm
            .guestDishesOfMove(entry, toDay: days[to], toSlot: _slot)
            .isNotEmpty) {
      unawaited(
        moveDishWithUndo(
          context,
          widget.vm,
          entry: entry,
          title: widget.vm.entryTitle(entry),
          toDay: days[to],
          toSlot: _slot,
        ),
      );
      return;
    }
    widget.vm.moveEntry(
      entryId: entry.id,
      toDay: days[to],
      toSlot: _slot,
    );
  }

  Widget? _meta(
    BuildContext context,
    DayOfWeek day,
    WeeklyMenuPlanEntry? entry, {
    required bool party,
  }) {
    final line = entry == null
        ? null
        : weekMealRowMeta(
            context,
            vm: widget.vm,
            plan: widget.plan,
            entry: entry,
            roster: widget.roster,
            household: widget.household,
            party: party,
          );
    return party
        ? PartyRowMeta(vm: widget.vm, plan: widget.plan, day: day, rest: line)
        : line;
  }

  Widget? _withRest(
    Widget? meta,
    DayOfWeek day, {
    required bool hasBox,
    required List<WeeklyMenuPlanEntry> rest,
  }) => !hasBox && rest.isEmpty
      ? meta
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            ?meta,
            WeekOvrigtRest(
              vm: widget.vm,
              day: day,
              hasBox: hasBox,
              dishes: rest,
            ),
          ],
        );

  static String _cap(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final now = clock.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = _days;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // At large text the chip fills its tap area and would touch the line.
        if (isLargeText(context)) const SizedBox(height: AppDimensions.space8),
        Wrap(
          spacing: AppDimensions.space8,
          runSpacing: AppDimensions.space8,
          children: [
            for (final slot in _order)
              ButleryChoiceChip(
                label: context.l10n.weeklyMenuListMealCount(
                  mealName(context, slot),
                  _count(slot),
                ),
                selected: slot == _slot,
                onSelected: (_) => setState(() => _slot = slot),
              ),
          ],
        ),
        const SizedBox(height: AppDimensions.space8),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: days.length,
          onReorderItem: _onReorder,
          itemBuilder: (context, i) {
            final day = days[i];
            final entries = _entriesAt(day);
            final entry = entries.firstOrNull;
            // Only Övrigt holds a box and dishes at once; the dish then names
            // the row and the box has a line under it.
            final boxHere = widget.vm.boxAt(day, _slot);
            final box = entry == null ? boxHere : null;
            final evening = box != null && _slot == MealSlot.middag
                ? widget.vm.leftoverEvening(day)
                : null;
            // A party stands without a main dish too, while one is chosen.
            final party =
                _slot == MealSlot.middag &&
                partyShownOn(widget.plan, day, on: _partyOn);
            final title = entry != null
                ? widget.vm.entryTitle(entry)
                : box != null
                ? widget.vm.boxTitle(day, _slot) ?? context.l10n.lunchboxNoDish
                : party
                ? context.l10n.partyRow
                : null;
            final date = widget.plan.weekStartDate.add(
              Duration(days: day.index),
            );
            final isToday = date == today;
            final isPast = date.isBefore(today);
            return KeyedSubtree(
              key: ValueKey('week-list-${day.name}'),
              child: ButleryItemRow(
                leading: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: AppDimensions.weekListGutterMinWidth,
                  ),
                  // The gutter keeps its width, so a large text size must not
                  // squeeze the dish title into breaking mid-word. The
                  // label's width follows the date digits.
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.1,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${_cap(day.displayLabel)} ${date.day}',
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(
                                color: isPast ? cs.onSurfaceVariant : null,
                              ),
                        ),
                        if (isToday)
                          Text(
                            context.l10n.weeklyMenuTodayBadge.toUpperCase(),
                            style: AppTextStyles.labelSmallBold.copyWith(
                              color: cs.onSecondaryContainer,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                subtitleWidget: evening != null
                    ? _LeftoverMeta(evening: evening)
                    : box != null
                    ? weekBoxLine(context, widget.vm, (day: day, slot: _slot))
                    : _withRest(
                        _meta(context, day, entry, party: party),
                        day,
                        hasBox: boxHere != null && _slot == MealSlot.ovrigt,
                        rest: entries.skip(1).toList(),
                      ),
                title:
                    title ??
                    (widget.readOnly
                        ? context.l10n.weeklyMenuTeenEmptySlot
                        : _addLabel(context, _slot)),
                emphasised: entry != null || evening != null || party,
                hairline: true,
                trailing: entry == null || widget.readOnly
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ?weekMealRowSwapBack(
                            context,
                            vm: widget.vm,
                            entry: entry,
                            onPressed: () =>
                                swapBackWithUndo(context, widget.vm, entry),
                          ),
                          ReorderableDragStartListener(
                            index: i,
                            child: Semantics(
                              label: context.l10n.weeklyMenuListDragHandle(
                                title!,
                              ),
                              child: SizedBox(
                                width: AppDimensions.minTouchTarget,
                                height: AppDimensions.minTouchTarget,
                                child: Center(
                                  child: ButleryIcon(
                                    ButleryIcons.drag,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                // A read-only empty meal is no button.
                onTap: widget.readOnly && entry == null && !party
                    ? null
                    : () {
                        if (entry != null) {
                          widget.household?.markEntrySeen(entry);
                        }
                        if (widget.readOnly && party) {
                          widget.onTapMeal(day, _slot);
                        } else if (widget.readOnly) {
                          // As the read-only calendar: a recipe this device
                          // can read, or one whose owner shared it, and
                          // nothing else.
                          if (widget.vm.resolveForNavigation(entry!.recipeId) !=
                                  null ||
                              (entry.recipeOwnerId?.isNotEmpty ?? false)) {
                            widget.onTapRecipe?.call(entry);
                          }
                        } else if (_slot == MealSlot.ovrigt) {
                          widget.onTapOvrigt(day);
                        } else if (party &&
                            entry == null &&
                            widget.vm.isPlaceSelfTarget(day, _slot)) {
                          // "Jag placerar själv", a party without a main
                          // dish included.
                          widget.onTapEmptySlot(day, _slot);
                        } else if (entry != null || party) {
                          widget.onTapMeal(day, _slot);
                        } else if (box != null) {
                          widget.onTapBox?.call(day, _slot);
                        } else {
                          widget.onTapEmptySlot(day, _slot);
                        }
                      },
              ),
            );
          },
        ),
      ],
    );
  }
}

/// "Rester från måndag" under the dish, with what the evening's allergy check
/// says when it did not pass.
class _LeftoverMeta extends StatelessWidget {
  const _LeftoverMeta({required this.evening});

  final LeftoverEveningView evening;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          spacing: AppDimensions.space4,
          children: [
            const LeftoverMark(),
            Flexible(
              child: Text(
                leftoverFromLabel(l10n, evening.fromDay),
                style: AppTextStyles.bodySmall.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        if (evening.verdict != LunchboxVerdict.safe)
          MealAllergenLine(
            key: const ValueKey('week-list-leftover-allergen'),
            unsafe: evening.verdict == LunchboxVerdict.unsafe,
          ),
      ],
    );
  }
}
