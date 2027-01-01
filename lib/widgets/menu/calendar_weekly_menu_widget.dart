/// Calendar view for the weekly menu plan. Embedded in `VeckomenyView`
/// when the user toggles "Kalender". Renders the 7-day grid, overflow tray,
/// week-nav header, and the loading/error/empty/data states, with drag-drop
/// between cells.
///
/// BUT-542: cell rendering + drag/drop machinery extracted to
/// `lib/widgets/menu/calendar/`. This file is the orchestrator only.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/viewmodels/menu/party_week_view.dart';
import 'package:butlery/widgets/menu/party/party_week_actions.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/views/recurring_day_rules/recurring_day_rule_sheet.dart';
import 'package:butlery/widgets/common/cards/empty_notice_card.dart';
import 'package:butlery/widgets/common/loading_state_builder.dart';
import 'package:butlery/widgets/menu/calendar/leftover_evening_sheet.dart';
import 'package:butlery/widgets/menu/calendar/box_actions.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/calendar_cells.dart';
import 'package:butlery/widgets/menu/calendar/empty_cell_flow.dart';
import 'package:butlery/widgets/menu/calendar/calendar_household_cells.dart';
import 'package:butlery/widgets/menu/calendar/calendar_roster.dart';
import 'package:butlery/widgets/menu/calendar/week_dish_link.dart';
import 'package:butlery/widgets/menu/calendar/week_recipe_route.dart';
import 'package:butlery/widgets/menu/calendar/calendar_header.dart';
import 'package:butlery/widgets/menu/calendar/week_range_label.dart';
import 'package:butlery/widgets/menu/calendar/week_nav_title.dart';
import 'package:butlery/widgets/menu/calendar/lunchbox_flow.dart';
import 'package:butlery/widgets/menu/calendar/overflow_actions.dart';
import 'package:butlery/widgets/menu/calendar/ovrigt_sheet.dart';
import 'package:butlery/widgets/menu/calendar/paired_week_line.dart';
import 'package:butlery/widgets/menu/calendar/presence_overview.dart';
import 'package:butlery/widgets/menu/calendar/tray_dish_sheet.dart';
import 'package:butlery/widgets/menu/calendar/tray_place_sheet.dart';
import 'package:butlery/widgets/menu/calendar/eaters_sheet.dart';
import 'package:butlery/widgets/menu/parsed_extraction_chips.dart';
import 'package:butlery/widgets/menu/calendar/household_recipe_flow.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';
import 'package:butlery/widgets/menu/party/party_dish_status.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_list.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_row_meta.dart';

/// Embeddable calendar widget. Reads `WeeklyMenuPlanViewModel` from the
/// surrounding `MultiProvider` (set up by `VeckomenyView`).
class CalendarWeeklyMenuWidget extends StatefulWidget {
  final VoidCallback? onRefinePrompt;
  final bool asList;

  const CalendarWeeklyMenuWidget({
    super.key,
    this.onRefinePrompt,
    this.asList = false,
  });

  @override
  State<CalendarWeeklyMenuWidget> createState() =>
      _CalendarWeeklyMenuWidgetState();
}

class _CalendarWeeklyMenuWidgetState extends State<CalendarWeeklyMenuWidget> {
  bool _initialLoadStarted = false;

  // BUT-1611: household roster for the per-slot presence faces + overview.
  late final CalendarRoster _householdRoster;

  // "Min resa" is the person's own week: nobody else eats there.
  List<HouseholdRosterMember> get _roster =>
      context.read<WeeklyMenuPlanViewModel>().onTrip
      ? const []
      : _householdRoster.members;
  bool _overviewExpanded = false;

  // BUT-2490: the day marks follow the saved rules, so they are read from the
  // profile here at render time and never stored on a plan entry.
  OwnProfileReader? _userService;

  @override
  void initState() {
    super.initState();
    _userService = ServiceLocator.tryGet<OwnProfileReader>()
      ?..addListener(_onRulesChanged);
    _household = context.read<HouseholdWeekViewModel?>();
    _householdRoster = CalendarRoster(
      household: _household,
      onChanged: _onRosterChanged,
    )..start();
  }

  // Null outside the week menu's own page; set on a household week it adds
  // change lines and the teenager's view (BUT-2561 del 2c).
  HouseholdWeekViewModel? _household;

  @override
  void dispose() {
    _householdRoster.dispose();
    _household?.leave();
    _userService?.removeListener(_onRulesChanged);
    super.dispose();
  }

  void _onRulesChanged() {
    if (mounted) setState(() {});
  }

  bool get _perMealAllergens {
    final users = _userService;
    return users != null && MealAllergenScope.isOn(users);
  }

  Set<DayOfWeek> get _ruleDays => {
    for (final rule
        in _userService?.currentUserProfile?.recurringDayRules ??
            const <RecurringDayRule>[])
      if (rule.isActive) rule.day,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialLoadStarted) return;
    _initialLoadStarted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<WeeklyMenuPlanViewModel>().loadShownWeek();
    });
  }

  void _onRosterChanged(List<HouseholdRosterMember> members) {
    if (!mounted) return;
    setState(() {});
    // The trips are laid over the week against the same roster.
    context.read<WeeklyMenuPlanViewModel>().tripOverlay.setRoster([
      for (final m in members) m.memberId,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<WeeklyMenuPlanViewModel>();
    return LoadingStateBuilder<WeeklyMenuPlan>(
      isLoading: vm.isLoading,
      error: vm.error,
      data: vm.plan,
      loadingMessage: context.l10n.loadingWeeklyMenu,
      // The error state replaces the whole calendar, week navigation included,
      // so without this the message's "försök igen" names a control that is not
      // on screen (BUT-1939).
      // `currentWeekStart` answers the REQUESTED week even when its plan failed
      // to load, so this retries the week the user was on rather than today.
      onErrorRetry: () => vm.loadWeek(vm.currentWeekStart),
      builder: (context, plan) => _buildSuccessContent(context, vm, plan),
      emptyBuilder: (context) => _buildEmptyHint(context),
    );
  }

  Widget _buildEmptyHint(BuildContext context) {
    // Only a teen gets the card: everyone else has the prompt field above the
    // empty week, and a teen has none.
    final teen = context.watch<HouseholdWeekViewModel?>()?.isTeen ?? false;
    if (!teen) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppDimensions.space16),
      child: EmptyNoticeCard(
        title: context.l10n.weeklyMenuEmptyTitle,
        body: context.l10n.weeklyMenuEmptyHintTeen,
      ),
    );
  }

  Widget _buildSuccessContent(
    BuildContext context,
    WeeklyMenuPlanViewModel vm,
    WeeklyMenuPlan plan,
  ) {
    final household = context.watch<HouseholdWeekViewModel?>();
    if (household != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(household.show(plan));
      });
    }
    final readOnly = household?.isTeen ?? false;
    // V-163: an empty week draws the empty grid under the wishes. A teen can
    // add nothing, so they get the notice instead.
    if (readOnly &&
        plan.isEmpty &&
        plan.lunchboxes.isEmpty &&
        !vm.hasOverflow) {
      return _buildEmptyHint(context);
    }
    final bulk = household?.bulkNote(plan);

    // Extraction chips strip (BUT-359): show what the parser understood.
    final chipsWidget = ParsedExtractionChips(
      parsed: vm.lastParsedRequest,
      onRefinePrompt: widget.onRefinePrompt,
    );

    // Compute today's index once.
    // -1 when the visible week isn't the current ISO week.
    final now = clock.now();
    final todayIndex = plan.weekStartDate == IsoWeekUtils.weekStartOf(now)
        ? now.weekday - 1
        : -1;
    final placing = vm.hasOverflow && vm.isPlacingSelf;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // BUT-1043: while multi-select is active the nav header is replaced
        // by the selection action bar (count + move + cancel).
        if (vm.selectionMode)
          SelectionActionBar(
            selectedCount: vm.selectedCount,
            onMove: () => moveSelectionWithResult(context, vm),
            onCancel: vm.clearSelection,
          )
        else
          WeekNavHeader(
            title: weekNavTitle(context, vm.currentWeekStart, now),
            range: formatWeekRange(context, vm.currentWeekStart),
            onPrev: vm.previousWeek,
            onNext: vm.nextWeek,
            onToday: isCurrentWeek(vm.currentWeekStart, now)
                ? null
                : () => vm.loadWeek(now),
          ),
        PairedWeekLine(vm: vm),
        if (bulk != null) HouseholdBulkChangeLine(note: bulk),
        chipsWidget,
        // P5-U23: the tray counts and gives the reason; Brickan C: a tap on
        // a dish opens its sheet.
        if (vm.hasOverflow)
          OverflowTray(
            overflow: vm.overflow,
            placedCount: vm.overflowPlacedCount,
            totalCount: vm.overflowTotal,
            reason: vm.overflowReason,
            displacedTitle: vm.overflowDisplacedTitle,
            onTapDish: (recipe) =>
                showTrayDishActions(context, vm: vm, recipe: recipe),
            onDiscard: () => discardOverflowWithUndo(context, vm),
            placing: placing,
          ),
        // BUT-1611: "vem är hemma?" overview — only for a household with family,
        // and never while multi-select is active (that owns the header row).
        if (_roster.length > 1 && !vm.selectionMode)
          PresenceOverview(
            roster: _roster,
            plan: plan,
            expanded: _overviewExpanded,
            onToggleExpanded: () =>
                setState(() => _overviewExpanded = !_overviewExpanded),
          ),
        if (widget.asList)
          WeekMealList(
            vm: vm,
            plan: plan,
            onTapEmptySlot: (d, s) => _onTapEmptySlot(context, vm, d, s),
            onTapMeal: (d, s) => _onTapMeal(context, vm, d, s),
            onTapBox: (d, s) => _openLunchbox(context, vm, d, s),
            onTapOvrigt: (d) => _onTapOvrigt(context, vm, plan, d),
            roster: _roster,
            readOnly: readOnly,
            onTapRecipe: (entry) =>
                _navigateToRecipe(context, entry.recipeId, entry: entry),
            household: household,
          )
        else
          CalendarWeekTable(
            vm: vm,
            plan: plan,
            todayIndex: todayIndex,
            roster: _roster,
            onTapEmptySlot: (d, s) => _onTapEmptySlot(context, vm, d, s),
            // Only a teen's read-only household week opens a dish here.
            onTapRecipe: (entry, {presentServings}) => _navigateToRecipe(
              context,
              entry.recipeId,
              presentServings: presentServings,
              entry: entry,
            ),
            onTapOvrigt: (d) => _onTapOvrigt(context, vm, plan, d),
            onTapPresence: (d, s) => _onTapPresence(context, vm, d, s),
            onTapMeal: (d, s) => _onTapMeal(context, vm, d, s),
            onTapLunchbox: (d, slot) => _openLunchbox(context, vm, d, slot),
            onTapDay: (d) => unawaited(showRecurringDayRuleSheet(context, d)),
            ruleDays: _ruleDays,
            isLit: placing ? vm.isPlaceSelfTarget : null,
            household: household,
          ),
      ],
    );
  }

  Future<void> _onTapMeal(
    BuildContext context,
    WeeklyMenuPlanViewModel vm,
    DayOfWeek day,
    MealSlot slot,
  ) => showMealOrParty(
    context,
    vm: vm,
    day: day,
    slot: slot,
    openPresence: _roster.length > 1
        ? (d, s) => _onTapPresence(context, vm, d, s)
        : null,
    household: _household,
    openRecipe: (entry) =>
        _navigateToRecipe(context, entry.recipeId, entry: entry),
  );

  Future<void> _onTapEmptySlot(
    BuildContext context,
    WeeklyMenuPlanViewModel vm,
    DayOfWeek day,
    MealSlot slot,
  ) async {
    // "Jag placerar själv": a lit place takes a dish from the tray.
    if (vm.hasOverflow && vm.isPlaceSelfTarget(day, slot)) {
      return showPlaceFromTray(context, vm: vm, day: day, slot: slot);
    }
    await showEmptyCellFlow(
      context,
      vm: vm,
      day: day,
      slot: slot,
      place: (picked) => placePicked(context, vm, day, slot, picked),
      openLunchbox: () => _openLunchbox(context, vm, day, slot),
    );
  }

  Future<void> _openLunchbox(
    BuildContext context,
    WeeklyMenuPlanViewModel vm,
    DayOfWeek day,
    MealSlot slot,
  ) {
    if (slot == MealSlot.middag && vm.leftoverEvening(day) != null) {
      return showLeftoverEveningActions(
        context,
        vm: vm,
        day: day,
        household: _household,
        // The middag the food is cooked on, so the page opens on the whole
        // batch.
        openRecipe: (recipe) => unawaited(
          _navigateToRecipe(
            context,
            recipe.id,
            entry: vm.plan?.leftoverEvenings[day]?.middagIn(vm.plan!),
          ),
        ),
      );
    }
    Future<void> editor() async {
      await _householdRoster.forSheet();
      if (!context.mounted) return;
      return openLunchboxFlow(
        context,
        vm: vm,
        day: day,
        slot: slot,
        roster: _roster,
      );
    }

    if (vm.boxAt(day, slot) == null) return editor();
    return showBoxActions(
      context,
      vm: vm,
      day: day,
      slot: slot,
      openEditor: editor,
    );
  }

  /// A tap on an Övrigt cell lists its dishes: the cell only has room for the
  /// first, and this is where a dish is reached or another added.
  Future<void> _onTapOvrigt(
    BuildContext context,
    WeeklyMenuPlanViewModel vm,
    WeeklyMenuPlan plan,
    DayOfWeek day,
  ) async {
    final locale = Localizations.localeOf(context).toString();
    final date = plan.weekStartDate.add(Duration(days: day.index));
    final result = await showOvrigtSheet(
      context,
      dayName: DateFormat.EEEE(locale).format(date),
      entries: ovrigtShownOn(plan, day, on: partyDinnerEnabled()),
      titleOf: vm.entryTitle,
      warningOf: (entry) =>
          partyDishLine(context, vm, entry) ??
          mealAllergenLine(context, vm, entry),
      box: vm.boxAt(day, MealSlot.ovrigt) == null
          ? null
          : (
              title: weekBoxName(context.l10n, vm, day, MealSlot.ovrigt),
              warning: weekBoxLine(context, vm, (
                day: day,
                slot: MealSlot.ovrigt,
              )),
            ),
    );
    if (!context.mounted) return;
    switch (result) {
      case OvrigtPickDish(:final entry):
        await showEntryActions(
          context,
          vm: vm,
          entry: entry,
          openPresence: _roster.length > 1
              ? (d, s) => _onTapPresence(context, vm, d, s)
              : null,
          household: _household,
          openRecipe: (e) => _navigateToRecipe(context, e.recipeId, entry: e),
        );
      case OvrigtPickBox():
        await _openLunchbox(context, vm, day, MealSlot.ovrigt);
      case OvrigtAddDish():
        await _onTapEmptySlot(context, vm, day, MealSlot.ovrigt);
      case null:
        break;
    }
  }

  Future<void> _onTapPresence(
    BuildContext context,
    WeeklyMenuPlanViewModel vm,
    DayOfWeek day,
    MealSlot slot,
  ) => openEatersForMeal(
    context,
    vm: vm,
    roster: _roster,
    freshRoster: _householdRoster.forSheet(),
    day: day,
    slot: slot,
    perMealAllergens: _perMealAllergens,
    household: _household,
    openRecipe: (entry, servings) => _navigateToRecipe(
      context,
      entry.recipeId,
      presentServings: servings,
      entry: entry,
    ),
  );

  /// [entry] is the dish opened, whose chosen alternatives the recipe page
  /// reads (BUT-2483).
  Future<void> _navigateToRecipe(
    BuildContext context,
    String recipeId, {
    int? presentServings,
    WeeklyMenuPlanEntry? entry,
  }) async {
    final vm = context.read<WeeklyMenuPlanViewModel>();
    final recipe = vm.resolveForNavigation(recipeId);
    if (recipe == null) {
      return openHouseholdRecipe(
        context,
        plan: vm.plan,
        recipeId: recipeId,
        currentUserId: ServiceLocator.get<PermissionService>().currentUserId,
        roster: _roster,
        presentServings: presentServings,
        cookedPortionsOf: vm.cookedPortionsOf,
        entryId: entry?.id,
        week: vm,
        household: _household,
      );
    }
    if (context.mounted) {
      await openDetail(
        context,
        Routes.recipeDetail,
        selectionKey: recipe.id,
        // BUT-1613: carry the present count via the map form so recipe detail
        // can forward it to cooking mode.
        arguments: WeekRecipeRoute.args(
          recipe,
          entry: entry,
          presentServings: presentServings,
          week: entry == null
              ? null
              : WeekDishLink(
                  week: vm,
                  entryId: entry.id,
                  household: _household,
                ),
          cookedPortions: entry == null
              ? null
              : vm.cookedPortionsOf(entry, recipe),
        ),
      );
    }
  }
}
