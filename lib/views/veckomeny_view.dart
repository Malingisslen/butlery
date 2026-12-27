/// Weekly menu planning view with filter-based generation and social sharing.
library;

import 'package:clock/clock.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_launch.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_dish_wishes.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/widgets/menu/trip_sheet.dart';
import 'package:butlery/widgets/menu/household_week_line.dart';
import 'package:butlery/widgets/menu/household_week_notices.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';
import 'package:butlery/widgets/menu/calendar/week_dish_link.dart';
import 'package:butlery/widgets/menu/calendar/week_recipe_route.dart';
import 'package:butlery/widgets/menu/veckomeny_dialogs.dart'
    show VeckomenyDialogs;
import 'package:butlery/widgets/menu/veckomeny_quick_picks.dart'
    show MenuWishFill;
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';
import 'package:butlery/widgets/menu/templates/week_template_actions.dart';
import 'package:butlery/widgets/menu/templates/week_template_save_dialog.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_cart.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_draft_flow.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_footer_row.dart';
import 'package:butlery/widgets/menu/veckomeny_snackbar_inset.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_launch_flow.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_week_summary.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_rewind_flow.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_body.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_notices.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_placement_flow.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_root_actions.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_share_image_sheet.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_shopping_flow.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_wish_flow.dart';

export 'package:butlery/views/veckomeny_view/veckomeny_notices.dart';

/// Weekly menu planning view with natural language input and social sharing.
class VeckomenyView extends StatelessWidget {
  final SharedMenu? sharedMenu;

  /// Opens the shared menu with this `realtime_resources` id live.
  final String? realtimeMenuId;

  /// A week to open on, and whether the wishes sheet follows.
  final WeeklyMenuLaunch? launch;

  const VeckomenyView({
    super.key,
    this.sharedMenu,
    this.realtimeMenuId,
    this.launch,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => MenuViewModel(
            // BUT-2362: marks listed dishes not everyone at home can eat.
            householdAllergens: MealAllergenScope.householdFromLocator,
            mealAllergenScopeOn: MealAllergenScope.isOnFromLocator,
          ),
        ),
        ChangeNotifierProvider(
          create: (_) => ServiceLocator.get<WeeklyMenuPlanViewModel>(),
        ),
        // Nullable so the calendar can ask for it where no week menu page
        // provides it (`context.read<HouseholdWeekViewModel?>()`).
        ChangeNotifierProvider<HouseholdWeekViewModel?>(
          create: (_) => createHouseholdWeekViewModel(),
        ),
      ],
      child: _VeckomenyViewContent(
        sharedMenu: sharedMenu,
        realtimeMenuId: realtimeMenuId,
        launch: launch,
      ),
    );
  }
}

class _VeckomenyViewContent extends StatefulWidget {
  final SharedMenu? sharedMenu;
  final String? realtimeMenuId;
  final WeeklyMenuLaunch? launch;

  const _VeckomenyViewContent({
    this.sharedMenu,
    this.realtimeMenuId,
    this.launch,
  });

  @override
  State<_VeckomenyViewContent> createState() => _VeckomenyViewContentState();
}

class _VeckomenyViewContentState extends State<_VeckomenyViewContent>
    with
        VeckomenyRewindFlow<_VeckomenyViewContent>,
        VeckomenyPlacementFlow<_VeckomenyViewContent>,
        VeckomenyDraftFlow<_VeckomenyViewContent>,
        VeckomenyWishFlow<_VeckomenyViewContent>,
        VeckomenyLaunchFlow<_VeckomenyViewContent>,
        VeckomenyShoppingFlow<_VeckomenyViewContent> {
  final TextEditingController _promptController = TextEditingController();
  final FocusNode _promptFocusNode = FocusNode();
  final FriendsReader _friendsService = ServiceLocator.get<FriendsReader>();

  // Kalender is the default tab (Malin 2026-11-30). A live or shared menu
  // opens in Lista: its dishes are not in the user's own week.
  late VeckomenyViewMode _viewMode =
      widget.realtimeMenuId != null || widget.sharedMenu != null
      ? VeckomenyViewMode.lista
      : VeckomenyViewMode.kalender;

  @override
  bool get isLiveMenu => widget.realtimeMenuId != null;

  @override
  WeeklyMenuLaunch? get launch => widget.launch;

  @override
  TextEditingController get promptController => _promptController;

  @override
  FocusNode get promptFocusNode => _promptFocusNode;

  @override
  void markRevealing() => setState(() => _revealing = true);

  // The dishes of the suggestion last placed in the week. Any other content
  // on screen (a swap, a regenerated section, a loaded saved menu, a shared
  // menu, a restored draft, a stop offline) is not in the week, so only a
  // placement makes the saved week its list.
  bool _revealing = false;

  String? _placedSignature;

  @override
  bool get suggestionIsPlaced =>
      _placedSignature == menuSignature(context.read<MenuViewModel>().menu);

  @override
  bool isFilledTwoWeekWish(String text) => twoWeekPair?.text == text;

  @override
  void markSuggestionPlaced(bool placed) {
    if (!mounted) return;
    final menu = context.read<MenuViewModel>().menu;
    setState(() => _placedSignature = placed ? menuSignature(menu) : null);
  }

  MenuWishFill? _activeFill;

  @override
  MenuWishFill? get activeFill => _activeFill;

  @override
  bool get remembersWishes => widget.realtimeMenuId == null;

  @override
  bool get fillPantryFocus => _activeFill?.pantryFocus ?? false;

  @override
  Set<DayOfWeek> get usualDinnerDays =>
      context.read<WeeklyMenuPlanViewModel>().fillDaysOf(wishesVm.dinnerDays);

  @override
  Set<DayOfWeek> lunchboxDaysFor(ParsedMenuRequest? parsed) =>
      wishesVm.lunchboxDaysFor(parsed);

  @override
  void initState() {
    super.initState();
    _promptController.addListener(_onPromptChanged);
    _promptFocusNode.addListener(onPromptFocus);
    _loadViewModePreference();
    initShoppingRequest();
    startLaunch();
    if (widget.realtimeMenuId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(
          context.read<MenuViewModel>().startLiveMenu(widget.realtimeMenuId!),
        );
      });
    } else if (widget.sharedMenu != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        context.read<MenuViewModel>().loadFromSharedMenu(widget.sharedMenu!);
      });
    } else {
      // BUT-2157: a kept week draft is offered only on the user's own menu.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(context.read<MenuViewModel>().checkForDraft());
      });
      // BUT-1625: generation reads who is home on the week this screen shows,
      // asked afresh on every generate, re-roll and swap.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final menuVm = context.read<MenuViewModel>();
        final calendarVm = context.read<WeeklyMenuPlanViewModel>();
        menuVm.setUnplaceableIdsSource(calendarVm.unplaceableRecipeIds);
        // BUT-2362: likewise who is away decides which dishes some meal
        // can still take when the per-meal allergen choice is on.
        menuVm.setMealScopedIdsSource(calendarVm.mealScopedRecipeIds);
      });
    }
  }

  @override
  void dispose() {
    disposeWishFlow();
    disposeShoppingRequest();
    _promptController.removeListener(_onPromptChanged);
    _promptFocusNode.removeListener(onPromptFocus);
    _promptController.dispose();
    _promptFocusNode.dispose();
    super.dispose();
  }

  // A fill holds only while the field still says exactly what it wrote, so
  // typing, a voice transcript, the clear button and a template all drop it.
  void _onPromptChanged() {
    final fill = _activeFill;
    if (fill != null && _promptController.text.trim() != fill.text) {
      _activeFill = null;
    }
    if (mounted) setState(() {});
  }

  @override
  void pickWish(MenuWishFill fill) {
    _promptController.text = fill.text;
    _promptController.selection = TextSelection.collapsed(
      offset: fill.text.length,
    );
    setState(() => _activeFill = fill);
  }

  Future<void> _openSavedWeeks() async {
    final menuVm = context.read<MenuViewModel>();
    final before = menuSignature(menuVm.menu);
    await showTemplatesAndSavedMenus(
      context,
      viewModel: menuVm,
      calendar: context.read<WeeklyMenuPlanViewModel>(),
      onTemplateSelected: (prompt) {
        _promptController.text = prompt;
        setState(() => _activeFill = null);
      },
    );
    // A loaded saved menu is a suggestion: it is drawn in Lista, where it is
    // placed from.
    if (!mounted || !menuVm.hasMenu) return;
    if (menuSignature(menuVm.menu) != before) {
      lastWeekAction = null;
      await setViewMode(VeckomenyViewMode.lista);
    }
  }

  Future<void> _loadViewModePreference() async {
    // Awaited first in every branch: this runs from initState, and loading
    // the week notifies listeners, which must not happen during the mount.
    final stored = await ServiceLocator.get<PersistenceService>()
        .getVeckomenyViewMode();
    if (!mounted) return;
    final planVm = context.read<WeeklyMenuPlanViewModel>();
    if (widget.realtimeMenuId != null || widget.sharedMenu != null) {
      // Lista needs the week for the week line.
      await planVm.loadShownWeek();
      return;
    }
    final mode = VeckomenyViewMode.values.firstWhere(
      (m) => m.name == stored,
      orElse: () => VeckomenyViewMode.kalender,
    );
    if (mode != _viewMode) setState(() => _viewMode = mode);
    // Kalender reads the week itself; Lista needs it for the week line.
    if (mode != VeckomenyViewMode.kalender) {
      await planVm.loadShownWeek();
    }
  }

  /// BUT-1241: the toggle is a pure view switch. Switches the app makes on
  /// its own (no match, offline, a restored draft, a placed suggestion) are
  /// not remembered, so they never undo the default tab.
  @override
  Future<void> setViewMode(VeckomenyViewMode mode) async {
    if (mode == _viewMode || !mounted) return;
    setState(() => _viewMode = mode);
  }

  /// The user's own tap on a tab, the one switch that is remembered.
  Future<void> _selectViewMode(VeckomenyViewMode mode) async {
    await setViewMode(mode);
    await ServiceLocator.get<PersistenceService>().setVeckomenyViewMode(
      mode.name,
    );
  }

  void _clearMenu() {
    context.read<MenuViewModel>().clearMenu();
    _promptController.clear();
  }

  DetailPaneController? _offeredTo;
  String? _offeredEntryId;

  // Re-offered when the pane appears or the dish to show changes; a pick
  // already made is never replaced by the controller.
  void _offerDish(WeeklyMenuPlanViewModel planVm) {
    final pane = DetailPaneScope.maybeOf(context);
    final entry = planVm.dishToOffer;
    final household = context.read<HouseholdWeekViewModel?>();
    if (pane == null ||
        entry == null ||
        (identical(pane, _offeredTo) && entry.id == _offeredEntryId)) {
      return;
    }
    final recipe = planVm.resolveForNavigation(entry.recipeId);
    if (recipe == null) return;
    _offeredTo = pane;
    _offeredEntryId = entry.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      pane.offerFirst(
        WeekRecipeRoute.settings(
          recipe,
          entry: entry,
          week: WeekDishLink(
            week: planVm,
            entryId: entry.id,
            household: household,
          ),
          cookedPortions: planVm.cookedPortionsOf(entry, recipe),
        ),
        key: recipe.id,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<MenuViewModel>();

    // P5-U26a: the week menu listens for "{namn} sparade veckan", and
    // BUT-2215 for its own week saved on another device.
    final planVm = context.watch<WeeklyMenuPlanViewModel>();
    _offerDish(planVm);
    final household = context.read<HouseholdWeekViewModel?>();
    final scaffold = VeckomenyConflictNotice(
      weekConflicts: planVm.weekConflicts,
      onKeepMine: planVm.keepMine,
      trayDroppedAsUnsafe: planVm.trayDroppedAsUnsafe,
      child: _buildScaffold(context, viewModel, planVm),
    );
    if (household == null) return scaffold;
    return HouseholdWeekNotices(
      merges: planVm.householdMerges,
      changes: planVm.householdChanges,
      me: () => household.currentUserId,
      roster: () => household.roster,
      child: scaffold,
    );
  }

  Widget _buildScaffold(
    BuildContext context,
    MenuViewModel viewModel,
    WeeklyMenuPlanViewModel planVm,
  ) {
    // Watched: the household learns the week is its own after this builds.
    final household = context.watch<HouseholdWeekViewModel?>();
    final teen = household?.isTeen ?? false;
    final ownWeekWithDishes =
        widget.realtimeMenuId == null &&
        planVm.hasEntries &&
        !planVm.selectionMode;
    final page = ButleryPage.rot(
      onInk: true,
      title: wishOpen ? context.l10n.menuPromptQuestion : context.l10n.menuWeek,
      secondaryLine: wishOpen ? null : weekLineFor(context, planVm),
      actions: wishOpen
          ? [wishCancelButton(context)]
          : buildVeckomenyRootActions(
              context,
              viewModel: viewModel,
              isLiveMenu: widget.realtimeMenuId != null,
              onSave: () => unawaited(
                VeckomenyDialogs.showSaveMenuDialog(
                  context,
                  viewModel: viewModel,
                  availableFriends: _friendsService.friends,
                  weekEntries: ownWeekWithDishes
                      ? weekEntriesForShare(
                          planVm.plan,
                          viewModel,
                          placedSignature: _placedSignature,
                        )
                      : const [],
                ),
              ),
              onClear: _clearMenu,
              canSaveWeek: ownWeekWithDishes && !teen,
              onSaveWeek: () => showSaveWeekTemplateDialog(context, planVm),
              canShareImage: ownWeekWithDishes,
              readOnly: teen,
              onShareImage: () =>
                  unawaited(showVeckomenyShareImageSheet(context, planVm)),
              planViewModel: planVm,
              weekEditable: widget.realtimeMenuId == null && !teen,
              onOpenTrip: planVm.tripHouseholdId != null
                  ? () => unawaited(showTripSheet(context, planVm))
                  : null,
            ),
      width: PageWidth.wide,
      body: VeckomenyBody(
        viewModel: viewModel,
        viewMode: _viewMode,
        realtimeMenuId: widget.realtimeMenuId,
        promptController: _promptController,
        promptFocusNode: _promptFocusNode,
        revealing: _revealing,
        draftCard: buildDraftCard(context, viewModel),
        onSetViewMode: _selectViewMode,
        onGenerate: ({pantryFocus}) => runWeekAction(
          _weekState(planVm) == WeekFillState.partial
              ? WeekAction.fillRest
              : WeekAction.suggest,
          pantryFocus: pantryFocus,
        ),
        weekState: _weekState(planVm),
        openDinners: openDinnersFor(planVm, wishesVm),
        onReplan: () => unawaited(runWeekAction(WeekAction.replan)),
        onCancelPlanning: cancelPlanning,
        onPromptChanged: () => setState(() {}),
        activeWishSourceId: _activeFill?.sourceId,
        onPickWish: pickWish,
        wishes: wishesVm,
        onOpenAllWishes: () => unawaited(openWishesSheet()),
        onOpenSavedWeeks: () => unawaited(_openSavedWeeks()),
        wishTopKey: wishTopKey,
        weekKey: weekKey,
        wishOpen: wishOpen,
        onWishClose: closeWish,
        weekEditKey: weekEditKey,
        readAs: wishReadAsRow(),
        onReplanInstead: () => unawaited(
          runWeekAction(
            _weekState(planVm) == WeekFillState.partial
                ? WeekAction.fillRest
                : WeekAction.replan,
          ),
        ),
        onRevealDone: () {
          if (mounted) setState(() => _revealing = false);
        },
      ),
      // BUT-2275: the footer is the Scaffold's bottom slot, so the shopping
      // button never covers "Jag placerar själv".
      bottomNavigationBar: _buildFooter(context, viewModel),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: wishOpen
          ? wishButton(context, _weekState(planVm), viewModel.isGenerating)
          : null,
    );
    // Back closes the opened box before it leaves the page.
    return PopScope(
      canPop: !wishOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) closeWish();
      },
      child: VeckomenySnackBarInset(child: page),
    );
  }

  WeekFillState _weekState(WeeklyMenuPlanViewModel planVm) =>
      widget.realtimeMenuId != null
      ? WeekFillState.unknown
      : WeekFillRest.stateOf(
          planVm.plan,
          now: clock.now(),
          dinnerDays: usualDinnerDays,
          lunchboxDays: planVm.fillDaysOf(wishesVm.lunchboxDays),
        );

  /// The cart, in the same corner on every week, with the main button beside
  /// it. A suggestion in Lista that is not in the week (stopped offline, a
  /// restored draft, a failed save, a shared menu) gets the placement choice
  /// instead, since a list only comes from the saved week.
  Widget? _buildFooter(BuildContext context, MenuViewModel viewModel) {
    // BUT-2275: the Scaffold lifts the body over the keyboard but not this
    // slot, so the buttons would sit unreachable under it.
    if (viewModel.isGenerating ||
        wishOpen ||
        MediaQuery.viewInsetsOf(context).bottom > 0) {
      return null;
    }
    final planVm = context.watch<WeeklyMenuPlanViewModel>();
    final cart = VeckomenyCart(
      planVm: planVm,
      isLiveMenu: widget.realtimeMenuId != null,
      onOpenList: () => unawaited(openShoppingMerge()),
    );
    if (widget.realtimeMenuId != null &&
        (!viewModel.hasMenu || viewModel.hasError)) {
      return null;
    }
    // An account that cannot edit the household week gets the cart alone:
    // no "Föreslå", no placement choice.
    final teen = context.watch<HouseholdWeekViewModel?>()?.isTeen ?? false;
    final state = teen ? WeekFillState.full : _weekState(planVm);
    return VeckomenyFooterRow(
      cart: cart,
      weekState: state,
      // The same path as the opened box's button, so text left in the field
      // is read as a change first here too (V-136).
      onMainAction: () => unawaited(runWishAction(state)),
      unplaced:
          !teen &&
          widget.realtimeMenuId == null &&
          _viewMode == VeckomenyViewMode.lista &&
          viewModel.hasMenu &&
          !viewModel.hasError &&
          menuSignature(viewModel.menu) != _placedSignature,
      // BUT-1987: the placement state lives on the CALENDAR viewmodel, which
      // owns the write.
      isPlacing: planVm.isPlacingGeneratedMenu,
      onPlaceAuto: () => unawaited(onPlaceAutomatically()),
      onPlaceManual: () => unawaited(placeSelf()),
      // An account that cannot edit the week can still wish for a dish.
      onWish: teen && _weekState(planVm) == WeekFillState.empty
          ? () => unawaited(VeckomenyDishWishes.openSheet(context, planVm))
          : null,
    );
  }
}
