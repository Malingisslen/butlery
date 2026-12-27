/// "Senast ni bjöd" on a party's page (BUT-2546, V-255): the dishes of the
/// latest party, and "Använd igen" to lay them in. What the food had to be then
/// is never known here. What it must be now is said of the dishes before they
/// are used and asked about when one breaks it.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/last_party.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/party_dish_verdict.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/menu/manual_add_confirm.dart';
import 'package:butlery/widgets/menu/party/party_dish_status.dart';
import 'package:butlery/widgets/menu/party/party_entry.dart';
import 'package:butlery/widgets/tagging/choice_text.dart';

/// Draws nothing until there is a party to show. The page builds it only while
/// the party has no dish beside its main one, so nothing is read otherwise.
class PartyLastTime extends StatefulWidget {
  const PartyLastTime({
    super.key,
    required this.vm,
    required this.day,
    required this.onUse,
  });

  final WeeklyMenuPlanViewModel vm;
  final DayOfWeek day;

  /// The page's, since this row is gone once the dishes are in.
  final Future<void> Function(LastParty last) onUse;

  @override
  State<PartyLastTime> createState() => _PartyLastTimeState();
}

class _PartyLastTimeState extends State<PartyLastTime> {
  LastParty? _last;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_find());
  }

  Future<void> _find() async {
    final last = await widget.vm.lastParty();
    if (mounted && last != null) setState(() => _last = last);
  }

  Future<void> _use(LastParty last) async {
    setState(() => _busy = true);
    try {
      await widget.onUse(last);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = _last;
    if (last == null || !_adds(last)) return const SizedBox.shrink();
    final l10n = context.l10n;
    final [first, ...others] = last.dishes;
    final names = others.map(widget.vm.entryTitle).join(', ');
    final line = [
      if (names.isNotEmpty) names,
      if (last.count case final count?) l10n.partyLastAte(count),
    ].join(' · ');
    return ButleryListSection(
      title: l10n.partyLastTitle,
      rows: [
        ButleryItemRow(
          key: const ValueKey('party-last'),
          title: widget.vm.entryTitle(first),
          subtitleWidget: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (line.isNotEmpty)
                Text(
                  line,
                  style: AppTextStyles.captionBase.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ?partyVerdictLine(context, _verdict(last)),
            ],
          ),
          stackTrailingAtLargeText: true,
          trailing: ButleryTextButton(
            key: const ValueKey('party-last-use'),
            label: l10n.partyLastUse,
            tone: ButleryTextButtonTone.link,
            dense: true,
            onPressed: _busy ? null : () => unawaited(_use(last)),
          ),
        ),
      ],
    );
  }

  /// Whether [last] has a dish the party on the page lacks and that may still
  /// be had: one in the person's library, or another member's.
  bool _adds(LastParty last) {
    final plan = widget.vm.plan;
    if (plan == null) return false;
    final main = plan.entryAt(widget.day, MealSlot.middag)?.recipeId;
    final boxed = plan.hasBoxAt(widget.day, MealSlot.middag);
    return last.dishes.any((dish) {
      if (boxed && dish.course == null) return false;
      // The recipe found can be a kept copy, with an id of its own.
      final recipe = widget.vm.resolveForNavigation(dish.recipeId);
      return (recipe?.id ?? dish.recipeId) != main &&
          (recipe != null || widget.vm.isAnotherMembers(dish));
    });
  }

  /// What the dishes are to the needs chosen for this party. One that is not
  /// read here is not checked.
  PartyDishVerdict _verdict(LastParty last) {
    final needs = guestNeedsAt(widget.vm, widget.day, MealSlot.middag);
    final states = [
      for (final dish in last.dishes)
        switch (widget.vm.resolveForNavigation(dish.recipeId)) {
          final recipe? => PartyNeedsVerdict.judge(recipe, needs: needs),
          null => {for (final need in needs) need: PartyNeedState.unchecked},
        },
    ];
    final broken = {
      for (final dish in states)
        for (final MapEntry(key: need, value: state) in dish.entries)
          if (state == PartyNeedState.contains) need,
    };
    return (
      state: broken.isNotEmpty
          ? PartyDishState.unsafe
          : states.any((s) => s.containsValue(PartyNeedState.unchecked))
          ? PartyDishState.unchecked
          : PartyDishState.fine,
      broken: broken,
    );
  }
}

/// "Använd igen": reads the recipes, asks about those that suit someone badly,
/// lays the dishes in and offers Ångra. Dishes left out are named.
Future<void> useLastParty(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  DayOfWeek day,
  LastParty last,
) async {
  final l10n = context.l10n;
  final weekId = vm.plan?.id;
  if (weekId == null) return;
  final (:found, :missing) = await vm.dishesOfLast(last, day);
  if (!context.mounted) return;
  final left = missing.isEmpty ? null : choiceList(l10n, missing);
  final main = vm.plan?.entryAt(day, MealSlot.middag)?.recipeId;
  final addsNothing = found.every(
    (dish) => dish.was.course == null && dish.recipe.id == main,
  );
  if (addsNothing) {
    if (left != null) {
      SnackBarUtils.showInfo(context, l10n.partyLastMissing(left));
    }
    return;
  }
  if (!await confirmManualAdd(
        context,
        [for (final dish in found) dish.recipe],
        guestNeeds: guestNeedsAt(vm, day, MealSlot.middag),
      ) ||
      !context.mounted) {
    return;
  }
  final rewind = await vm.usePartyAgain(found, day: day, weekId: weekId);
  if (rewind == null || !context.mounted) return;
  SnackBarUtils.showUndo(
    context,
    left == null ? l10n.partyLastUsed : l10n.partyLastUsedWithout(left),
    onUndo: () => unawaited(_undo(context, vm, rewind)),
  );
}

Future<void> _undo(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeekRewind rewind,
) async {
  if (rewind.armedOn(vm.plan)) {
    await vm.rewindWeek(rewind);
  } else if (context.mounted) {
    SnackBarUtils.showInfo(context, context.l10n.menuUndoWeekChanged);
  }
}
