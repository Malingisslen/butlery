import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/week_entry_choices.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/app_icon_button.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/menu/adapt/adapt_labels.dart';
import 'package:butlery/widgets/menu/adapt/entry_swaps.dart';
import 'package:butlery/widgets/menu/calendar/calendar_choice_note.dart';
import 'package:butlery/widgets/menu/calendar/calendar_household_cells.dart';
import 'package:butlery/widgets/menu/party/party_dish_status.dart';

/// The line under a dish in the list: what needs a second look first (an
/// allergen the household cannot eat, or one nobody has checked), then the
/// quiet facts. Null when there is nothing to say, so the row stays one line.
Widget? weekMealRowMeta(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required WeeklyMenuPlan plan,
  required WeeklyMenuPlanEntry entry,
  required List<HouseholdRosterMember> roster,
  HouseholdWeekViewModel? household,

  /// The dish is a party's main one (BUT-2546): the party's own lines say how
  /// many eat and whether a dish does not fit.
  bool party = false,
}) {
  final l10n = context.l10n;
  final cs = Theme.of(context).colorScheme;
  final quiet = AppTextStyles.labelSmall.copyWith(color: cs.onSurfaceVariant);
  final allergen = party
      ? null
      : partyDishLine(context, vm, entry) ??
            mealAllergenLine(context, vm, entry);
  final swappedFrom = previousTitleOf(vm, entry);
  // A warning that someone cannot eat the dish stands alone.
  final unsafe = vm.isAllergenUnsafe(entry.id);
  final swaps = unsafe ? const <ShownSwap>[] : entrySwaps(vm, entry);
  // A recipe not read here cannot say what was swapped, as in the calendar.
  final swapLine =
      swapsLine(l10n, swaps) ??
      (!unsafe && entryHasSwap(vm, entry) ? l10n.calendarLegendDishSwap : null);
  final choice = unsafe ? null : vm.choiceNoteFor(entry);
  final facts = <String>[
    if (swappedFrom != null) l10n.weeklyMenuSwappedFrom(swappedFrom),
    if (vm.isRecentlyPlaced(entry.id)) l10n.weeklyMenuNewMark,
    ?_eatersAndBoxes(l10n, vm, plan, entry, roster, party: party),
  ];
  // Who cooks and who changed it, always in words (V-162).
  final cook = household?.active == true
      ? household!.nameOf(entry.cookId)
      : null;
  final note = household?.noteFor(plan, entry);
  final people = [
    if (cook != null) l10n.weeklyMenuRowCook(cook),
    if (note != null) changedByText(l10n, note),
  ];
  if (allergen == null &&
      swapLine == null &&
      choice == null &&
      facts.isEmpty &&
      people.isEmpty) {
    return null;
  }
  return Wrap(
    spacing: AppDimensions.space8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      ?allergen,
      if (swapLine != null) Text(swapLine, style: quiet),
      if (choice != null) Text(_choiceLine(l10n, choice), style: quiet),
      if (facts.isNotEmpty) Text('· ${facts.first}', style: quiet),
      if (facts.length > 1)
        Text(
          '· ${l10n.weeklyMenuRowMoreFacts(facts.length - 1)}',
          style: quiet,
        ),
      for (final line in people) Text('· $line', style: quiet),
    ],
  );
}

/// "Margarin i stället för smör · +1", as a dish with more than one swap.
String _choiceLine(AppLocalizations l10n, EntryChoiceNote choice) {
  final first = capitalised(calendarChoiceNote(l10n, choice));
  return choice.more == 0 ? first : l10n.adaptListMore(first, choice.more);
}

/// What the household's allergens say about [entry]: "contains" or "not
/// checked", never both; null when there is nothing to say. The list row and
/// the dish sheet share it, so the two never word it differently.
Widget? mealAllergenLine(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
) {
  if (vm.isAllergenUnsafe(entry.id)) {
    return const MealAllergenLine(unsafe: true);
  }
  if (vm.isAllergenUnchecked(entry.id)) {
    return const MealAllergenLine(unsafe: false);
  }
  return null;
}

/// What the box at [at] is to those who eat it, guests included; null when
/// it is fine. One the week has not judged yet is "not checked".
Widget? weekBoxLine(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  BoxSlot at,
) =>
    partyBoxLine(context, vm, at) ??
    switch (vm.boxVerdict(at.day, at.slot)) {
      LunchboxVerdict.unsafe => const MealAllergenLine(unsafe: true),
      LunchboxVerdict.unjudged => const MealAllergenLine(unsafe: false),
      LunchboxVerdict.safe || null => null,
    };

/// What the food in the Övrigt place at [day] is, one line each: a box, then
/// every dish after the first, which the row itself names (BUT-2761). A dish
/// that is not drawn must not hide its warning.
class WeekOvrigtRest extends StatelessWidget {
  const WeekOvrigtRest({
    super.key,
    required this.vm,
    required this.day,
    required this.hasBox,
    required this.dishes,
  });

  final WeeklyMenuPlanViewModel vm;
  final DayOfWeek day;
  final bool hasBox;
  final List<WeeklyMenuPlanEntry> dishes;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final quiet = AppTextStyles.labelSmall.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    Widget line(String name, Widget? warning) => Padding(
      padding: const EdgeInsets.only(top: AppDimensions.space4),
      child: Wrap(
        spacing: AppDimensions.space8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(name, style: quiet),
          ?warning,
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasBox)
          line(
            weekBoxName(l10n, vm, day, MealSlot.ovrigt),
            weekBoxLine(context, vm, (day: day, slot: MealSlot.ovrigt)),
          ),
        for (final dish in dishes)
          line(
            vm.entryTitle(dish),
            partyDishLine(context, vm, dish) ??
                mealAllergenLine(context, vm, dish),
          ),
      ],
    );
  }
}

/// "Matlåda: Linsgryta", for a box named beside the dishes of its place.
String weekBoxName(
  AppLocalizations l10n,
  WeeklyMenuPlanViewModel vm,
  DayOfWeek day,
  MealSlot slot,
) => '${l10n.lunchboxMark}: ${vm.boxTitle(day, slot) ?? l10n.lunchboxNoDish}';

/// The dish [entry] replaced with "Byt rätt", by its current name when the
/// recipe is loaded, as the dish itself is named; null when it replaced none.
String? previousTitleOf(WeeklyMenuPlanViewModel vm, WeeklyMenuPlanEntry entry) {
  final id = entry.previousRecipeId;
  final stored = entry.previousRecipeTitle;
  if (id == null || stored == null) return null;
  final title = vm.resolveForNavigation(id)?.title;
  return title == null || title.trim().isEmpty ? stored : title;
}

/// "Byt tillbaka": the 48 px button that puts back the dish [entry] replaced,
/// or null when it replaced none or that recipe is not loaded, since the
/// swap back goes through the allergen confirmation and that needs it.
Widget? weekMealRowSwapBack(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required WeeklyMenuPlanEntry entry,
  required VoidCallback onPressed,
}) {
  final title = previousTitleOf(vm, entry);
  if (title == null ||
      vm.resolveForNavigation(entry.previousRecipeId!) == null) {
    return null;
  }
  return AppIconButton(
    key: ValueKey('week-list-swap-back-${entry.id}'),
    icon: ButleryIcons.swapHorizontal,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
    semanticLabel: context.l10n.a11yWeeklyMenuSwapBack(title),
    onPressed: onPressed,
  );
}

String? _eatersAndBoxes(
  AppLocalizations l10n,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlan plan,
  WeeklyMenuPlanEntry entry,
  List<HouseholdRosterMember> roster, {
  required bool party,
}) {
  int? eaters;
  int? whileAway;
  if (roster.length > 1) {
    final ids = [for (final m in roster) m.memberId];
    final trips = vm.tripOverlay;
    eaters = trips.eatersWithoutOtherTravellers(
      plan,
      entry.day,
      entry.meal,
      plan.eaterCountFor(entry.day, entry.meal) ??
          plan
              .presentMemberIdsFor(entry.day, entry.meal)
              ?.where(ids.contains)
              .length ??
          ids.length,
      ids,
    );
    whileAway = plan.householdId == null
        ? null
        : trips.eatersWithoutOwnTrip(plan, entry.day, entry.meal, eaters, ids);
  }
  final boxes = entry.meal == MealSlot.middag
      ? plan.lunchboxes.values
            .where(
              (b) =>
                  b.followsMiddag && b.fromDay == entry.day && b.dinner == null,
            )
            .fold(0, (sum, b) => sum + b.portions)
      : 0;
  if (party && boxes == 0) return null;
  if (boxes > 0) {
    return eaters == null
        ? l10n.weeklyMenuCellBoxesOnly(boxes)
        : whileAway != null
        ? l10n.weeklyMenuCellEatersBoxesTraveller(whileAway, boxes)
        : l10n.weeklyMenuCellEatersAndBoxes(eaters, boxes);
  }
  if (whileAway != null) return l10n.weeklyMenuCellEatersTraveller(whileAway);
  return eaters == null ? null : l10n.weeklyMenuCellEaters(eaters);
}

/// The warning as a week row draws it: [unsafe] is "contains", with its icon;
/// otherwise "not checked".
class MealAllergenLine extends StatelessWidget {
  const MealAllergenLine({super.key, required this.unsafe});

  final bool unsafe;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = unsafe ? cs.error : cs.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: AppDimensions.space4,
      children: [
        if (unsafe)
          ButleryIcon(
            ButleryIcons.triangleAlert,
            size: AppDimensions.iconSize14,
            color: color,
          ),
        Flexible(
          child: Text(
            unsafe
                ? context.l10n.menuAllergenUnsafeAtMeal
                : context.l10n.lunchboxUnjudgedMark,
            style: AppTextStyles.labelSmallBold.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}
