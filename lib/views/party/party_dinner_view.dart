/// A party's own page (BUT-2546): how many eat, what the food must be and the
/// dishes in the order they are served. It draws and writes the week on
/// screen, so the week and this page never disagree.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/party_edits.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/party_dish_verdict.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/input/boxed_stepper.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/widgets/menu/adapt/adapt_labels.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';
import 'package:butlery/widgets/menu/calendar/move_picker.dart';
import 'package:butlery/widgets/menu/calendar/move_with_undo.dart';
import 'package:butlery/widgets/menu/party/party_day_sheet.dart';
import 'package:butlery/widgets/menu/party/party_dish_adding.dart';
import 'package:butlery/widgets/menu/party/party_dish_status.dart';
import 'package:butlery/widgets/menu/party/party_entry.dart';
import 'package:butlery/widgets/menu/party/party_labels.dart';
import 'package:butlery/widgets/menu/party/party_last_time.dart';
import 'package:butlery/widgets/menu/party/party_needs_sheet.dart';
import 'package:butlery/widgets/menu/party/party_recipe_opening.dart';

/// What the page closes with when the party was taken away, for the Ångra the
/// screen under it shows: a notice shown here would be cleared by the pop.
class PartyEnded {
  const PartyEnded(this.before, this.day);

  final WeeklyMenuPlan before;
  final DayOfWeek day;
}

/// Opens the page for the party on [day] and, when it was taken away there,
/// offers Ångra.
Future<void> openPartyPage(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required DayOfWeek day,
  required HouseholdWeekViewModel? household,
}) async {
  final ended = await Navigator.of(context).push<PartyEnded>(
    MaterialPageRoute(
      builder: (_) => PartyDinnerView(vm: vm, day: day, household: household),
    ),
  );
  if (ended == null || !context.mounted) return;
  SnackBarUtils.showUndo(
    context,
    context.l10n.partyEnded,
    onUndo: () => unawaited(
      vm.editParty(
        (now) => now.id == ended.before.id
            ? PartyEdits.restore(now, before: ended.before, day: ended.day)
            : now,
      ),
    ),
  );
}

enum _PartyAction { move, end }

class PartyDinnerView extends StatefulWidget {
  const PartyDinnerView({
    super.key,
    required this.vm,
    required this.day,
    this.household,
    this.householdSize = leftoverHouseholdSize,
  });

  final WeeklyMenuPlanViewModel vm;
  final DayOfWeek day;
  final HouseholdWeekViewModel? household;
  final int? Function(WeeklyMenuPlan week) householdSize;

  @override
  State<PartyDinnerView> createState() => _PartyDinnerViewState();
}

class _PartyDinnerViewState extends State<PartyDinnerView> {
  late DayOfWeek _day = widget.day;
  late final String? _weekId = widget.vm.plan?.id;

  WeeklyMenuPlanViewModel get _vm => widget.vm;

  /// The party's main dish, kept so the page follows it when a move, or the
  /// undo of one, puts the party on another day.
  String? _mainId;

  @override
  void initState() {
    super.initState();
    _vm.addListener(_follow);
    _follow();
  }

  @override
  void dispose() {
    _vm.removeListener(_follow);
    super.dispose();
  }

  void _follow() {
    final plan = _vm.plan;
    if (plan == null || plan.id != _weekId) return;
    // A move can trade two parties, so this day still having one says nothing.
    if (_mainId != null && plan.entryAt(_day, MealSlot.middag)?.id != _mainId) {
      for (final day in DayOfWeek.values) {
        if (plan.isPartyOn(day) &&
            plan.entryAt(day, MealSlot.middag)?.id == _mainId) {
          setState(() => _day = day);
          return;
        }
      }
    }
    if (plan.isPartyOn(_day)) {
      _mainId = plan.entryAt(_day, MealSlot.middag)?.id;
    }
  }

  /// The week this page was opened on, while it still holds the party.
  WeeklyMenuPlan? get _plan {
    final plan = _vm.plan;
    return plan != null && plan.id == _weekId && plan.isPartyOn(_day)
        ? plan
        : null;
  }

  Future<void> _edit(
    WeeklyMenuPlan Function(WeeklyMenuPlan plan) edit,
  ) => _vm.editParty((now) => now.id == _weekId ? edit(now) : now);

  @override
  Widget build(BuildContext context) {
    final household = widget.household;
    return ListenableBuilder(
      listenable: Listenable.merge([_vm, ?household]),
      builder: (context, _) {
        final l10n = context.l10n;
        final plan = _plan;
        final dated = _vm.plan;
        final title = dated == null
            ? l10n.partyRow
            : l10n.partyTitle(partyDayName(context, dated, _day));
        if (plan == null) {
          return ButleryPage.undersida(
            title: title,
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(AppDimensions.layoutMargin),
                child: Text(
                  l10n.partyGone,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodyMedium,
                ),
              ),
            ),
          );
        }
        final mayChange =
            partyAllowed(_vm, household) && !dayHasPassed(plan, _day);
        final choices = mayChange ? _choices(plan) : null;
        return ButleryPage.undersida(
          title: title,
          actions: [
            if (choices != null)
              ButleryMenu<_PartyAction>(
                key: const ValueKey('party-more'),
                semanticLabel: l10n.partyMore,
                onSelected: (action) => switch (action) {
                  _PartyAction.move => unawaited(_move()),
                  _PartyAction.end => unawaited(_end()),
                },
                choices: choices,
              ),
          ],
          body: _body(context, plan, mayChange),
        );
      },
    );
  }

  List<DayOfWeek> get _moveDays => [
    for (final day in partyDays(_vm))
      if (day != _day) day,
  ];

  List<ButleryMenuChoice<_PartyAction>> _choices(WeeklyMenuPlan plan) => [
    // A party moves with its main dish, so there has to be one.
    if (plan.entryAt(_day, MealSlot.middag) != null && _moveDays.isNotEmpty)
      ButleryMenuChoice(
        value: _PartyAction.move,
        icon: ButleryIcons.arrowRight,
        label: context.l10n.partyMove,
      ),
    ButleryMenuChoice(
      value: _PartyAction.end,
      icon: ButleryIcons.trash2,
      label: context.l10n.partyEnd,
      subtitle: context.l10n.partyEndSubtitle,
      danger: true,
    ),
  ];

  Future<void> _move() async {
    final to = await showPartyDaySheet(
      context,
      vm: _vm,
      title: context.l10n.partyMove,
      days: _moveDays,
    );
    if (to == null || !mounted) return;
    final main = _plan?.entryAt(_day, MealSlot.middag);
    if (main == null) return;
    await moveDishWithUndo(
      context,
      _vm,
      entry: main,
      title: _vm.entryTitle(main),
      toDay: to,
      toSlot: MealSlot.middag,
    );
  }

  Future<void> _end() async {
    final before = _plan;
    if (before == null) return;
    final day = _day;
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    await _edit((now) => now.withoutParty(day));
    if (!mounted || (_vm.plan?.isPartyOn(day) ?? true)) return;
    if (route?.isCurrent ?? false) {
      navigator.pop(PartyEnded(before, day));
    }
  }

  Future<void> _openNeeds(WeeklyMenuPlan plan) async {
    final day = _day;
    final stored = plan.storedNeedsOn(day);
    final picked = await showPartyNeedsSheet(
      context,
      dayName: partyDayName(context, plan, day),
      chosen: stored.intersection(PartyNeeds.keys),
    );
    if (!mounted) return;
    final before = stored.intersection(PartyNeeds.keys);
    if (picked.length == before.length && picked.containsAll(before)) return;
    await _edit((now) => PartyEdits.withNeeds(now, day: day, needs: picked));
  }

  Widget _body(BuildContext context, WeeklyMenuPlan plan, bool mayChange) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final day = _day;
    final needs = plan.needsOn(day);
    final count =
        plan.eaterCountFor(day, MealSlot.middag) ??
        partyCountFor(_vm, day, householdSize: widget.householdSize);
    final home = widget.householdSize(plan);
    void setCount(int next) =>
        unawaited(_edit((now) => PartyEdits.make(now, day: day, count: next)));
    final note = AppTextStyles.captionBase.copyWith(color: cs.onSurfaceVariant);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.layoutMargin,
        0,
        AppDimensions.layoutMargin,
        AppDimensions.space24,
      ),
      children: [
        ButleryListSection(
          rows: [
            ButleryItemRow(
              title: l10n.menuEatersCount,
              subtitle: home == null
                  ? null
                  : l10n.partyGuests(count > home ? count - home : 0),
              stackTrailingAtLargeText: true,
              trailing: BoxedStepper(
                value: Text('$count', style: AppTextStyles.bodyBold),
                fewerLabel: l10n.a11yEatersFewer,
                moreLabel: l10n.a11yEatersMore,
                fewerKey: const ValueKey('party-fewer'),
                moreKey: const ValueKey('party-more-eaters'),
                onFewer: mayChange && count > kMinEaterCount
                    ? () => setCount(count - 1)
                    : null,
                onMore: mayChange && count < kMaxEaterCount
                    ? () => setCount(count + 1)
                    : null,
              ),
            ),
            ButleryItemRow(
              key: const ValueKey('party-needs'),
              title: l10n.partyNeedsRow,
              subtitle: needs.isEmpty ? null : needsLabel(l10n, needs),
              trailing: needs.isEmpty && mayChange
                  ? Text(l10n.partyNeedsChoose, style: note)
                  : null,
              showChevron: mayChange,
              onTap: mayChange ? () => unawaited(_openNeeds(plan)) : null,
            ),
          ],
        ),
        ButleryListSection(
          title: l10n.partyDishes,
          rows: _dishRows(context, plan, mayChange),
        ),
        if (partyVerifiedFree(_vm, day))
          Padding(
            padding: const EdgeInsets.only(top: AppDimensions.space12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppDimensions.space8,
              children: [
                ButleryIcon(
                  ButleryIcons.circleCheck,
                  size: AppDimensions.iconSizeM,
                  color: context.modeColors.success,
                ),
                Expanded(
                  child: Text(
                    l10n.partyFree(needsLabel(l10n, needs)),
                    style: AppTextStyles.bodyBold.copyWith(
                      color: context.modeColors.success,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (needs.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppDimensions.space8),
            child: Text(l10n.partyReadPackage, style: note),
          ),
        if (mayChange && plan.partyExtrasOn(day).isEmpty)
          PartyLastTime(
            vm: _vm,
            day: day,
            onUse: (last) => useLastParty(context, _vm, day, last),
          ),
      ],
    );
  }

  List<Widget> _dishRows(
    BuildContext context,
    WeeklyMenuPlan plan,
    bool mayChange,
  ) {
    final l10n = context.l10n;
    final day = _day;
    final extras = plan.partyExtrasOn(day);
    final main = plan.entryAt(day, MealSlot.middag);
    final box = plan.hasBoxAt(day, MealSlot.middag);
    final full = extras.length >= kMaxPartyExtras;

    Widget? alert(PartyDishVerdict verdict) =>
        verdict.state == PartyDishState.unsafe
        ? ExcludeSemantics(
            child: ButleryIcon(
              ButleryIcons.triangleAlert,
              color: Theme.of(context).colorScheme.error,
            ),
          )
        : null;

    Widget dish(String course, WeeklyMenuPlanEntry entry) => ButleryItemRow(
      key: ValueKey('party-dish-${entry.id}'),
      overline: course,
      title: _vm.entryTitle(entry),
      subtitleWidget: partyDishStatus(context, _vm, entry),
      trailing: alert(partyDishVerdict(_vm, entry)),
      showChevron: true,
      onTap: () => unawaited(_openDish(entry)),
    );

    Widget boxRow(String label, BoxSlot at) => ButleryItemRow(
      key: ValueKey('party-box-${at.slot.name}'),
      overline: label,
      title: _vm.boxTitle(at.day, at.slot) ?? l10n.lunchboxNoDish,
      subtitleWidget: partyBoxLine(context, _vm, at),
      trailing: plan.needsOn(day).isEmpty
          ? null
          : alert(partyBoxVerdict(_vm, at)),
    );

    Widget add(String course, String key, Future<void> Function() onTap) =>
        ButleryItemRow(
          key: ValueKey('party-add-$key'),
          leadingIcon: ButleryIcons.plus,
          title: course,
          semanticLabel: l10n.partyAddCourse(course.toLowerCase()),
          onTap: () => unawaited(onTap()),
        );

    final rows = <Widget>[];
    for (final course in [
      PartyCourse.starter,
      null,
      ...PartyCourse.values.skip(1),
    ]) {
      if (course == null) {
        final label = l10n.partyCourseMain;
        if (main != null) {
          rows.add(dish(label, main));
        } else if (box) {
          rows.add(boxRow(label, (day: day, slot: MealSlot.middag)));
        } else if (mayChange) {
          rows.add(add(label, 'main', () => addPartyMain(context, _vm, day)));
        }
        continue;
      }
      final label = courseLabel(l10n, course);
      final here = extras.where((e) => e.course == course).toList();
      rows.addAll([for (final e in here) dish(label, e)]);
      if (mayChange && !full && (course == PartyCourse.side || here.isEmpty)) {
        rows.add(
          add(
            label,
            course.name,
            () => addPartyCourseDish(context, _vm, day, course),
          ),
        );
      }
    }
    if (plan.needsOn(day).isNotEmpty) {
      // A lunch that suits the guests is no part of the party.
      for (final e in otherDishesOn(plan, day)) {
        if (partyDishVerdict(_vm, e).state == PartyDishState.fine) continue;
        rows.add(dish(capitalised(mealName(context, e.meal)), e));
      }
      for (final at in boxesOn(plan, day)) {
        if (at.slot == MealSlot.middag ||
            partyBoxVerdict(_vm, at).state == PartyDishState.fine) {
          continue;
        }
        final meal = capitalised(mealName(context, at.slot));
        rows.add(boxRow('$meal · ${l10n.lunchboxMark}', at));
      }
    }
    return rows;
  }

  Future<void> _openDish(WeeklyMenuPlanEntry entry) async {
    void open(WeeklyMenuPlanEntry e) => unawaited(
      openPartyRecipe(context, vm: _vm, entry: e, household: widget.household),
    );
    // A teen on the household's week opens no dish sheet, as in the week.
    if (widget.household?.isTeen ?? false) return open(entry);
    await showEntryActions(
      context,
      vm: _vm,
      entry: entry,
      openRecipe: open,
      household: widget.household,
      offerParty: false,
    );
  }
}
