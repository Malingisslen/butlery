/// Brickan C (Malin 2026-12-07): a tap on a dish in the overflow tray opens
/// this sheet for that dish: replace a dish already in the week with it, put
/// it in next week, or discard it, each with its receipt or Ångra.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/menu/manual_add_check.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';
import 'package:butlery/widgets/menu/calendar/move_picker.dart';
import 'package:butlery/widgets/menu/manual_add_confirm.dart';

/// What the sheet closes with.
sealed class TrayDishChoice {
  const TrayDishChoice();
}

class TrayDishReplace extends TrayDishChoice {
  const TrayDishReplace(this.entry);

  final WeeklyMenuPlanEntry entry;
}

class TrayDishNextWeek extends TrayDishChoice {
  const TrayDishNextWeek();
}

class TrayDishDiscard extends TrayDishChoice {
  const TrayDishDiscard();
}

/// The week dishes [recipe] may replace: those in [plan] at the meal it was
/// suggested for ([slot]), on a day that has not passed, in day order.
List<WeeklyMenuPlanEntry> replaceableEntries(
  WeeklyMenuPlan? plan,
  MealSlot slot,
  DateTime now,
) {
  if (plan == null) return const [];
  final today = DateTime(now.year, now.month, now.day);
  final entries = [
    for (final entry in plan.entries)
      if (entry.slot == slot &&
          !plan.weekStartDate
              .add(Duration(days: entry.day.index))
              .isBefore(today))
        entry,
  ];
  entries.sort((a, b) => a.day.index.compareTo(b.day.index));
  return entries;
}

class TrayDishSheet extends StatelessWidget {
  const TrayDishSheet({
    super.key,
    required this.title,
    required this.slot,
    required this.replaceable,
    required this.titleOf,
    this.nextWeek,
  });

  final String title;
  final MealSlot slot;

  final List<WeeklyMenuPlanEntry> replaceable;
  final String Function(WeeklyMenuPlanEntry entry) titleOf;

  /// The week "Lägg i vecka N" names; null hides the row.
  final int? nextWeek;

  /// Key of the row that replaces the week dish [entryId].
  static Key replaceKey(String entryId) =>
      ValueKey('tray-dish-replace-$entryId');

  static const Key nextWeekKey = ValueKey('tray-dish-next-week');
  static const Key discardKey = ValueKey('tray-dish-discard');

  /// The weekday as the calendar abbreviates it ("tor"), capitalised to
  /// start the row.
  static String _weekday(DayOfWeek day) {
    final name = day.displayLabel;
    return name[0].toUpperCase() + name.substring(1);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final week = nextWeek;
    void close(TrayDishChoice choice) => Navigator.of(context).pop(choice);
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ButlerySheetHeader(title: title, subtitle: mealName(context, slot)),
            if (replaceable.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppDimensions.layoutMargin,
                  AppDimensions.space16,
                  AppDimensions.layoutMargin,
                  0,
                ),
                child: SectionHeading(l10n.weeklyMenuTraySheetReplaceHeading),
              ),
              ButlerySheetCard(
                rows: [
                  for (final entry in replaceable)
                    ButleryItemRow(
                      key: replaceKey(entry.id),
                      title: l10n.weeklyMenuTraySheetReplaceRow(
                        _weekday(entry.day),
                        titleOf(entry),
                      ),
                      onTap: () => close(TrayDishReplace(entry)),
                    ),
                ],
              ),
            ],
            ButlerySheetCard(
              rows: [
                if (week != null)
                  ButleryItemRow(
                    key: nextWeekKey,
                    leading: ButleryIcon(
                      ButleryIcons.arrowRight,
                      color: cs.secondary,
                    ),
                    title: l10n.weeklyMenuOverflowNextWeekAction(week),
                    onTap: () => close(const TrayDishNextWeek()),
                  ),
                ButleryItemRow(
                  key: discardKey,
                  leadingIcon: ButleryIcons.trash2,
                  title: l10n.weeklyMenuTraySheetDrop,
                  danger: true,
                  onTap: () => close(const TrayDishDiscard()),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the sheet for [recipe] and carries out the choice. Replacing goes
/// through the same manual-add allergen confirmation as "Byt rätt": the tray
/// passed the allergen filter when it was generated, but the place it now
/// goes to may have other people eating.
Future<void> showTrayDishActions(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required Recipe recipe,
  @visibleForTesting
  Future<List<ManualAddFinding>> Function(List<Recipe>)? findingsFor,
}) async {
  final plan = vm.plan;
  final slot = vm.overflowSlotOf(recipe);
  final nextWeekStart = vm.overflowReason?.nextWeekStart;
  final choice = await showButlerySheet<TrayDishChoice>(
    context: context,
    builder: (_) => TrayDishSheet(
      title: recipe.title,
      slot: slot,
      replaceable: replaceableEntries(plan, slot, clock.now()),
      titleOf: vm.entryTitle,
      nextWeek: vm.canPlaceOverflowInNextWeek && nextWeekStart != null
          ? IsoWeekUtils.isoWeekNumber(nextWeekStart)
          : null,
    ),
  );
  if (!context.mounted || choice == null) return;
  switch (choice) {
    case TrayDishReplace(:final entry):
      await _replace(context, vm, recipe, entry, findingsFor);
    case TrayDishNextWeek():
      await _nextWeek(context, vm, recipe);
    case TrayDishDiscard():
      final dropped = vm.dropTrayDish(recipe.id);
      if (dropped == null) return;
      SnackBarUtils.showUndo(
        context,
        context.l10n.weeklyMenuTrayDishDropped(recipe.title),
        onUndo: () => vm.undoDropTrayDish(dropped),
      );
  }
}

Future<void> _replace(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  Recipe recipe,
  WeeklyMenuPlanEntry entry,
  Future<List<ManualAddFinding>> Function(List<Recipe>)? findingsFor,
) async {
  final ok = await confirmManualAdd(context, [
    recipe,
  ], findingsFor: findingsFor);
  if (!ok || !context.mounted) return;
  final oldTitle = vm.entryTitle(entry);
  final replaced = await vm.replaceWithTrayDish(entry: entry, recipe: recipe);
  if (replaced == null || !context.mounted) return;
  SnackBarUtils.showUndo(
    context,
    context.l10n.weeklyMealReplacedUndo(oldTitle, recipe.title),
    onUndo: () => unawaited(vm.undoReplaceWithTrayDish(replaced)),
  );
}

/// A refusal is already on screen as the calendar's error state, so only a
/// placement and "no place there" get a snackbar.
Future<void> _nextWeek(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  Recipe recipe,
) async {
  final weekStart = vm.overflowReason?.nextWeekStart;
  final moved = await vm.placeOverflowInNextWeek(recipeId: recipe.id);
  if (!context.mounted || moved == null || weekStart == null) return;
  final week = IsoWeekUtils.isoWeekNumber(weekStart);
  if (moved == 0) {
    SnackBarUtils.showInfo(
      context,
      context.l10n.weeklyMenuTrayDishNoRoom(recipe.title, week),
    );
    return;
  }
  SnackBarUtils.showSuccess(
    context,
    context.l10n.weeklyMenuTrayDishMovedToNextWeek(recipe.title, week),
  );
}
