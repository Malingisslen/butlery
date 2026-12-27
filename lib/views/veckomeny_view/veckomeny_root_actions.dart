import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/views/recurring_day_rules/recurring_day_rules_view.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_dish_wishes.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';
import 'package:butlery/widgets/menu/calendar/week_copy.dart';
import 'package:butlery/widgets/menu/party/party_entry.dart';
import 'package:butlery/widgets/menu/group_menu_entry_button.dart';

enum _RootAction {
  party,
  dishWishes,
  trip,
  fixedDays,
  select,
  copyWeek,
  saveWeek,
  shareImage,
  save,
  discard,
  clearWeek,
}

/// The week menu's root-bar actions: the group week keeps its icon (it is
/// reached from here and from the group chat, BUT-1971); what is done seldom
/// shares one overflow menu, so the title always has room.
List<Widget> buildVeckomenyRootActions(
  BuildContext context, {
  required MenuViewModel viewModel,
  required bool isLiveMenu,
  required VoidCallback onSave,
  required VoidCallback onClear,
  required bool canSaveWeek,
  required VoidCallback onSaveWeek,
  required bool canShareImage,
  bool readOnly = false,
  required VoidCallback onShareImage,
  required WeeklyMenuPlanViewModel planViewModel,

  /// False for a live menu and for a teen, who cannot change the week.
  required bool weekEditable,
  VoidCallback? onOpenTrip,
  bool Function() partyEnabled = partyDinnerEnabled,
}) {
  final planVm = planViewModel;
  // "Planera en bjudning" (BUT-2546): a week with a day left to have it on.
  VoidCallback? onPlanParty;
  if (!isLiveMenu && !readOnly && partyEnabled()) {
    final household = context.read<HouseholdWeekViewModel?>();
    if (partyAllowed(planVm, household) && partyDays(planVm).isNotEmpty) {
      onPlanParty = () => unawaited(
        planParty(context, vm: planVm, household: household),
      );
    }
  }
  final onOpenDishWishes = VeckomenyDishWishes.offered(context, planVm)
      ? () => VeckomenyDishWishes.openPage(context, planVm)
      : null;
  final onSelectMode =
      weekEditable && planVm.hasEntries && planVm.wholeWeekToolsOn
      ? planVm.beginSelection
      : null;
  final onCopyWeek =
      weekEditable && planVm.hasEntries && planVm.wholeWeekToolsOn
      ? () => copyWeekToNextWithResult(context, planVm)
      : null;
  final onClearWeek = weekEditable && (planVm.hasEntries || planVm.hasOverflow)
      ? () => clearWeekWithUndo(context, planVm)
      : null;
  return [
    const GroupMenuEntryButton(),
    ButleryMenu<_RootAction>(
      key: const ValueKey('veckomeny-root-more'),
      semanticLabel: context.l10n.rootBarMoreActions,
      onSelected: (action) {
        switch (action) {
          case _RootAction.party:
            onPlanParty?.call();
          case _RootAction.dishWishes:
            onOpenDishWishes?.call();
          case _RootAction.trip:
            onOpenTrip?.call();
          case _RootAction.fixedDays:
            Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const RecurringDayRulesView()),
            );
          case _RootAction.saveWeek:
            onSaveWeek();
          case _RootAction.shareImage:
            onShareImage();
          case _RootAction.save:
            onSave();
          case _RootAction.select:
            onSelectMode?.call();
          case _RootAction.copyWeek:
            onCopyWeek?.call();
          case _RootAction.discard:
            onClear();
          case _RootAction.clearWeek:
            onClearWeek?.call();
        }
      },
      choices: [
        if (onPlanParty != null)
          ButleryMenuChoice<_RootAction>(
            value: _RootAction.party,
            icon: ButleryIcons.usersPlus,
            label: context.l10n.partyPlanRow,
            subtitle: context.l10n.partyMakeSubtitle,
          ),
        // The household's wishes: only on a household week (hushållet 6b).
        if (!isLiveMenu && onOpenDishWishes != null)
          ButleryMenuChoice<_RootAction>(
            value: _RootAction.dishWishes,
            icon: ButleryIcons.heart,
            label: context.l10n.dishWishesTitle,
          ),
        // Every member's own trip, a teen's too, so never behind readOnly;
        // the caller offers it on a household week only (hushållet 5b).
        if (!isLiveMenu && onOpenTrip != null)
          ButleryMenuChoice<_RootAction>(
            value: _RootAction.trip,
            icon: ButleryIcons.calendar,
            label: context.l10n.tripMenuRow,
            subtitle: context.l10n.tripMenuRowSubtitle,
          ),
        // Rules shape the user's own week, never the shared one on screen.
        // A teen's household week is read-only: the rules refuse both.
        if (!isLiveMenu && !readOnly)
          ButleryMenuChoice<_RootAction>(
            value: _RootAction.fixedDays,
            icon: ButleryIcons.refreshCw,
            label: context.l10n.recurringRulesTitle,
          ),
        if (onSelectMode != null)
          ButleryMenuChoice<_RootAction>(
            value: _RootAction.select,
            icon: ButleryIcons.listCheck,
            label: context.l10n.weeklyMenuSelectAction,
          ),
        if (onCopyWeek != null)
          ButleryMenuChoice<_RootAction>(
            value: _RootAction.copyWeek,
            icon: ButleryIcons.copy,
            label: context.l10n.weeklyMenuCopyToNextAction,
          ),
        // The week itself, not the suggestion on screen.
        if (canSaveWeek)
          ButleryMenuChoice<_RootAction>(
            value: _RootAction.saveWeek,
            icon: ButleryIcons.save,
            label: context.l10n.weekTemplateSaveWeekButton,
          ),
        if (viewModel.hasMenu)
          ButleryMenuChoice<_RootAction>(
            value: _RootAction.save,
            icon: ButleryIcons.save,
            label: context.l10n.menuSave,
            subtitle: context.l10n.menuShareWithFriendsHint,
          ),
        if (canShareImage)
          ButleryMenuChoice<_RootAction>(
            value: _RootAction.shareImage,
            icon: ButleryIcons.image,
            label: context.l10n.menuShareAsImage,
            subtitle: context.l10n.menuShareAsImageHint,
          ),
        // A discard would empty the menu for everyone it is shared with.
        if (viewModel.hasMenu && !isLiveMenu && !readOnly)
          ButleryMenuChoice<_RootAction>(
            value: _RootAction.discard,
            icon: ButleryIcons.x,
            label: context.l10n.menuDiscardSuggestion,
            dividerBefore: true,
          ),
        // The saved week, with an undo; the suggestion above is separate.
        if (onClearWeek != null)
          ButleryMenuChoice<_RootAction>(
            value: _RootAction.clearWeek,
            icon: ButleryIcons.trash2,
            label: context.l10n.weeklyMenuClearWeekAction,
            danger: true,
          ),
      ],
    ),
  ];
}

/// Which dishes a menu holds, section by section, to tell whether the menu on
/// screen is the one placed in the week.
String menuSignature(Map<String, List<Recipe>> menu) => [
  for (final section in menu.entries)
    '${section.key}:${section.value.map((r) => r.id).join(',')}',
].join('|');

/// The days a shared week carries; empty for a live menu, an empty week, or
/// when the menu on screen is not the one placed in the week (a loaded saved
/// or shared menu, an unplaced suggestion): its dishes may share recipe ids
/// with the week, which would hand it that week's days.
List<WeekTemplateEntry> weekEntriesForShare(
  WeeklyMenuPlan? plan,
  MenuViewModel viewModel, {
  required String? placedSignature,
}) {
  if (plan == null || placedSignature != menuSignature(viewModel.menu)) {
    return const [];
  }
  return WeekTemplateEntry.placementsFor(plan, {
    for (final dishes in viewModel.menuWithoutSwapped.values)
      for (final dish in dishes) dish.id,
  });
}
