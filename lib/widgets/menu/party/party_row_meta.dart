/// Under a party's main dish in the week list (BUT-2546): how many eat, the
/// other dishes, and whether one of them does not fit.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/party_dish_verdict.dart';
import 'package:butlery/viewmodels/menu/party_week_view.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/party/party_labels.dart';

class PartyRowMeta extends StatelessWidget {
  const PartyRowMeta({
    super.key,
    required this.vm,
    required this.plan,
    required this.day,
    this.rest,
  });

  final WeeklyMenuPlanViewModel vm;
  final WeeklyMenuPlan plan;
  final DayOfWeek day;

  /// The main dish's own line: who cooks, what was swapped, boxes.
  final Widget? rest;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final quiet = AppTextStyles.labelSmall.copyWith(color: cs.onSurfaceVariant);
    final count = plan.eaterCountFor(day, MealSlot.middag);
    final state = partyState(vm, day);
    // Without a main dish the row's title already says "Bjudning".
    final hasMain = plan.entryAt(day, MealSlot.middag) != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasMain)
          Text(
            count == null ? l10n.partyRow : l10n.partyListLine(count),
            style: quiet,
          )
        else if (count != null)
          Text(l10n.weeklyMenuCellEaters(count), style: quiet),
        for (final e in plan.partyExtrasOn(day))
          Text(
            l10n.partyCourseLine(
              courseLabel(l10n, e.course!),
              vm.entryTitle(e),
            ),
            style: quiet,
          ),
        if (state != PartyDishState.fine) PartyStateLine(state),
        ?rest,
      ],
    );
  }
}

/// That one of a party's dishes does not fit or is not checked; nothing for
/// [PartyDishState.fine].
class PartyStateLine extends StatelessWidget {
  const PartyStateLine(this.state, {super.key});

  final PartyDishState state;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return switch (state) {
      PartyDishState.fine => const SizedBox.shrink(),
      PartyDishState.unchecked => Text(
        l10n.partyListUnchecked,
        style: AppTextStyles.labelSmall.copyWith(color: cs.onSurfaceVariant),
      ),
      PartyDishState.unsafe => Text(
        l10n.partyListUnsafe,
        style: AppTextStyles.labelSmallBold.copyWith(color: cs.error),
      ),
    };
  }
}
