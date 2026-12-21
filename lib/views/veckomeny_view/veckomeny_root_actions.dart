import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/views/recurring_day_rules/recurring_day_rules_view.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/widgets/menu/group_menu_entry_button.dart';

enum _RootAction {
  dishWishes,
  trip,
  fixedDays,
  saveWeek,
  shareImage,
  save,
  clear,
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
  VoidCallback? onOpenDishWishes,
  VoidCallback? onOpenTrip,
}) {
  return [
    const GroupMenuEntryButton(),
    ButleryMenu<_RootAction>(
      key: const ValueKey('veckomeny-root-more'),
      semanticLabel: context.l10n.rootBarMoreActions,
      onSelected: (action) {
        switch (action) {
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
          case _RootAction.clear:
            onClear();
        }
      },
      choices: [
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
        // A clear would empty the menu for everyone it is shared with.
        if (viewModel.hasMenu && !isLiveMenu && !readOnly)
          ButleryMenuChoice<_RootAction>(
            value: _RootAction.clear,
            icon: ButleryIcons.x,
            label: context.l10n.menuClear,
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
    for (final dishes in viewModel.menu.values)
      for (final dish in dishes) dish.id,
  });
}
