/// Personal recipe management view with filtering, social integration, and offline support.
/// Displays user's recipe collection with search/filter capabilities, friend notifications,
/// and offline synchronization. Uses multi-provider architecture for state management.
/// **Key Features:**
/// - Recipe browsing with search, filtering, and sorting
/// - Social notifications (friend requests, shared content)
/// - Offline-first design with sync status
/// - Multi-provider integration (RecipeListViewModel, FriendsViewModel, SharedContentCoordinatorViewModel)
///
/// HEM-HERO (package 6): this view is the Hem tab. The greeting and the
/// week's plan for tonight stand above the library
/// in `lib/views/hem/`; an empty library is Hem's empty state.
///
/// Q6-16 = B (produktbeslut 2026-09-27b): Hem has no top bar.
///
/// BUT-441: facade pattern. Per-recipe rendering, empty/onboarding states,
/// discovery shelves, selection-mode AppBar, and filter-chip helpers live
/// in `lib/views/mina_recept/`. It carries a rationale row in
/// `docs/architecture/ACCEPTED_LARGE_FILES.md`, which is where its measured
/// length lives. Future slice candidates if the 500-line code-style cap
/// becomes binding: `_safeLoadSocialData` +
/// `_safeLoadRecipeData`.

// lib/views/main_views/mina_recept_view.dart

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/widgets/common/search_note_row.dart';
import 'package:butlery/widgets/common/search_unclear_text.dart';
import 'package:butlery/core/responsive/breakpoints.dart';
import 'package:butlery/core/keyboard/app_actions.dart'
    show mainTabSwitchRequest;
import 'package:butlery/models/tagging/personal_tag.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/viewmodels/cookbook_viewmodel.dart';
import 'package:butlery/views/cookbooks/cookbook_shelf.dart';
import 'package:butlery/views/mina_recept/library_switch.dart';
import 'package:butlery/widgets/common/state/hem_empty_state.dart';
import 'package:butlery/views/hem/hem_library_scroll.dart';
import 'package:butlery/views/hem/hem_section.dart';
import 'package:butlery/widgets/common/layout/dim_while_selecting.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/layout_scaffolds.dart'
    show LayoutScaffolds;

// ViewModel integration for comprehensive state management
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/viewmodels/recipe/recipe_query_viewmodel.dart';
import 'package:butlery/viewmodels/friends_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_invitations_viewmodel.dart';
import 'package:butlery/views/mina_recept/invited_recipe_actions.dart';
import 'package:butlery/views/social/recipe_invitations_host.dart';
import 'package:butlery/viewmodels/shared_content/shared_content_coordinator_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';

// Models
import 'package:butlery/models/recipe_unified.dart';

// Constants and theming
import 'package:butlery/core/extensions/localization_extension.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';

// Widget components for modern UI architecture
import 'package:butlery/widgets/common/state/butlery_section_state.dart';
import 'package:butlery/widgets/common/layout_components.dart';
import 'package:butlery/widgets/common/content_sized_grid.dart';
import 'package:butlery/widgets/common/responsive/sliver_responsive_list_grid.dart';
import 'package:butlery/views/mina_recept/library_filter_sheet.dart';
import 'package:butlery/widgets/common/search_filter_widget.dart';
import 'package:butlery/widgets/common/swipe_hint_banner.dart';
import 'package:butlery/widgets/common/search_filter/quick_filter_chips.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';

// Service integration for functionality and data management
import 'package:butlery/services/offline_service.dart' as offline_service;
import 'package:butlery/services/user_service.dart';

// Theme system integration
import 'package:butlery/theme/app_dimensions.dart';

// Core services and utilities
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/seasonal/seasonal_month.dart';
import 'package:butlery/services/seasonal/seasonal_hero_service.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/cooking_mode_view.dart' show CookingModeExit;
import 'package:butlery/views/recipe_detail/handlers/cooked_finish_flow.dart';

// BUT-441 facade extractions
import 'package:butlery/views/mina_recept/discovery_shelves_widget.dart';
import 'package:butlery/views/mina_recept/empty_state_widgets.dart';
import 'package:butlery/views/mina_recept/filter_chip_helpers.dart';
import 'package:butlery/views/mina_recept/library_header_row.dart';
import 'package:butlery/views/mina_recept/recipe_card_widget.dart';
import 'package:butlery/views/mina_recept/selection_box.dart';

/// BUT-403 identifier scheme for this view (browser a11y tree hooks):
///  - `btn-add-recipe`     → empty state "Lägg till recept"
///  - `recipe-card-{recipeId}` → each recipe card in the list/grid
///
/// Personal recipe management view with multi-provider architecture.
class MinaReceptView extends StatefulWidget {
  const MinaReceptView({super.key});

  @override
  State<MinaReceptView> createState() => _MinaReceptViewState();
}

class _MinaReceptViewState extends State<MinaReceptView> {
  late final RecipeListViewModel _recipeListViewModel;
  late final RecipeQueryViewModel _queryViewModel;
  late final FriendsViewModel _friendsViewModel;
  late final HemViewModel _hemViewModel;

  /// Null while recipe invitations are off (BUT-2660).
  final RecipeInvitationsViewModel? _invitations = recipeInvitationsOn()
      ? RecipeInvitationsViewModel.fromServices()
      : null;

  @override
  void initState() {
    super.initState();
    _recipeListViewModel = ServiceLocator.get<RecipeListViewModel>();
    _queryViewModel = RecipeQueryViewModel();
    _friendsViewModel = ServiceLocator.get<FriendsViewModel>();
    _hemViewModel = HemViewModel.fromServices();
    // HEM-HERO: the week is often read before the library has loaded; the
    // hero picks up its recipe (Börja laga, minutes, pantry) when it lands.
    _recipeListViewModel.addListener(_hemViewModel.resolveRecipe);
  }

  @override
  void dispose() {
    _recipeListViewModel.removeListener(_hemViewModel.resolveRecipe);
    _recipeListViewModel.dispose();
    _queryViewModel.dispose();
    _friendsViewModel.dispose();
    _hemViewModel.dispose();
    _invitations?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        // Recipe collection state management
        ChangeNotifierProvider<RecipeListViewModel>.value(
          value: _recipeListViewModel,
        ),
        // User profile and authentication service
        ChangeNotifierProvider.value(value: ServiceLocator.get<UserService>()),
        // Social relationship and friend management
        ChangeNotifierProvider<FriendsViewModel>.value(
          value: _friendsViewModel,
        ),
        // Shared content and notification management (modular coordinator)
        ChangeNotifierProvider.value(
          value: ServiceLocator.get<SharedContentCoordinatorViewModel>(),
        ),
        // Offline functionality and synchronization service
        ChangeNotifierProvider.value(
          value: ServiceLocator.get<offline_service.OfflineService>(),
        ),
        // Personal tags for filtering (singleton from DI)
        ChangeNotifierProvider<PersonalTagViewModel>.value(
          value: ServiceLocator.get<PersonalTagViewModel>(),
        ),
        ChangeNotifierProvider<RecipeQueryViewModel>.value(
          value: _queryViewModel,
        ),
        ChangeNotifierProvider<HemViewModel>.value(value: _hemViewModel),
      ],
      child: _MinaReceptViewContent(invitations: _invitations),
    );
  }
}

/// Stateful content widget for recipe view with filter and social data management.
class _MinaReceptViewContent extends StatefulWidget {
  const _MinaReceptViewContent({this.invitations});

  final RecipeInvitationsViewModel? invitations;

  @override
  State<_MinaReceptViewContent> createState() => _MinaReceptViewContentState();
}

class _MinaReceptViewContentState extends State<_MinaReceptViewContent> {
  DetailPaneController? _offeredTo;
  String? _offeredId;

  /// BUT-1325: the library shows the cookbook shelf instead of the recipes.
  bool _showCookbooks = false;

  /// A user-scoped singleton the DI container disposes, fetched on first use
  /// so Hem costs no extra reads for someone who never opens the shelf.
  CookbookViewModel? _cookbooks;

  void _setShowCookbooks(bool show) {
    if (show) {
      _cookbooks ??= ServiceLocator.get<CookbookViewModel>();
      _cookbooks!.start();
    }
    setState(() => _showCookbooks = show);
  }

  /// BUT-409: cached seasonal month future. Resolved once in initState so the
  /// hero header's FutureBuilder doesn't rebuild a new future each frame.
  late final Future<SeasonalMonth?> _seasonalMonthFuture;
  late final SeasonalHeroService _seasonalHeroService;

  /// BUT-1028: scroll-offset persistence for the recipe list. The offset is
  /// read from the library's scroll notifications and restored through the
  /// NestedScrollView's inner controller.
  final GlobalKey<NestedScrollViewState> _nestedScrollKey =
      GlobalKey<NestedScrollViewState>();
  late final PersistenceService _persistence;

  /// The library's last scroll offset, for the flush on teardown.
  double? _lastLibraryOffset;

  /// 300ms debounce mirroring BUT-1018's filter-write debounce, so rapid
  /// scrolling doesn't burn a prefs write per frame.
  Timer? _scrollPersistTimer;

  /// Pending offset to restore once the list has laid out enough extent. Held
  /// across post-frame retries because recipe data loads asynchronously after
  /// first paint, so the scroll extent is 0 on the earliest frames.
  double? _pendingRestoreOffset;
  int _restoreAttempts = 0;

  @override
  void dispose() {
    _scrollPersistTimer?.cancel();
    // Best-effort flush of the final offset on teardown (route change / pop),
    // so we don't lose the last scroll. The timer is cancelled first so no
    // later debounce can overwrite this write.
    final last = _lastLibraryOffset;
    if (last != null) _persistence.setRecipeListScrollOffset(last);
    super.dispose();
  }

  /// Hem's own cooking mode: "Klart" runs the same finish flow as the recipe
  /// page. Its view model lives until Ångra can no longer be used.
  Future<void> _startCooking(BuildContext context, Recipe recipe) async {
    final exit = await Navigator.of(
      context,
    ).pushNamed<Object?>(Routes.cookingMode, arguments: recipe);
    if (exit != CookingModeExit.finished || !context.mounted) return;
    final cook = RecipeDetailViewModel(recipe: recipe, logView: false);
    try {
      final end = await CookedFinishFlow.run(context, cook, null);
      await end.undoWindowClosed;
    } finally {
      cook.dispose();
    }
  }

  void _onLibraryScrolled(double offset) {
    // The shelf scrolls in the same body; its offset is not the recipe list's.
    if (_showCookbooks) return;
    _lastLibraryOffset = offset;
    _scrollPersistTimer?.cancel();
    _scrollPersistTimer = Timer(
      const Duration(milliseconds: 300),
      () => _persistence.setRecipeListScrollOffset(offset),
    );
  }

  Future<void> _restoreScrollOffset() async {
    final saved = await _persistence.getRecipeListScrollOffset();
    if (!mounted || saved <= 0) return;
    _pendingRestoreOffset = saved;
    _applyPendingRestore();
  }

  /// Jumps to the saved offset once the list reports a non-zero max extent.
  /// Retries across frames (data loads async) up to a bounded cap, then gives
  /// up — restore is best-effort ("within a few hundred px"), never blocking.
  void _applyPendingRestore() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pendingRestoreOffset == null) return;
      final inner = _nestedScrollKey.currentState?.innerController;
      final notReady =
          inner == null ||
          inner.positions.length != 1 ||
          inner.position.maxScrollExtent <= 0;
      if (notReady) {
        if (_restoreAttempts++ < 30) _applyPendingRestore();
        return;
      }
      final max = inner.position.maxScrollExtent;
      // The inner position's jumpTo goes through the NestedScrollView, which
      // scrolls the Hem header out first.
      inner.jumpTo(_pendingRestoreOffset!.clamp(0.0, max));
      _pendingRestoreOffset = null;
    });
  }

  /// Initialize state and load social/recipe data after widget mount.
  @override
  void initState() {
    super.initState();

    // BUT-409: seasonal data loads once from bundled asset.
    _seasonalHeroService = ServiceLocator.get<SeasonalHeroService>();
    _seasonalMonthFuture = _seasonalHeroService.getCurrentMonth();

    // BUT-1028: scroll-offset persistence.
    _persistence = ServiceLocator.get<PersistenceService>();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _safeLoadSocialData();
        _safeLoadRecipeData();
        // Initialize personal tags now that user is authenticated
        context.read<PersonalTagViewModel>().initialize();
        // Load search history for recent search chips
        context.read<RecipeListViewModel>().loadSearchHistory();
        // HEM-HERO: the week's plan for the hero card.
        context.read<HemViewModel>().load();
        // BUT-1028: restore the previous scroll position (best-effort).
        _restoreScrollOffset();
      }
    });
  }

  /// Load social data with delayed refresh and mount safety checks.
  void _safeLoadSocialData() {
    try {
      // 🚀 PERFORMANCE FIX: Only refresh if content hasn't been loaded yet
      // SocialRecipeService handles initial loading automatically via auth listener
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (!mounted) return;

        try {
          final friendsViewModel = context.read<FriendsViewModel>();

          // Only refresh friends - SharedContentCoordinatorViewModel loads automatically via service
          AppLogger.info(
            '🔄 Refreshing friends data for MinaReceptView (delayed)...',
          );
          friendsViewModel.refresh();

          AppLogger.success(
            '✅ Friends data refreshed for MinaReceptView (delayed)',
          );
        } catch (e) {
          AppLogger.error(
            '❌ Error during delayed friends data refresh in MinaReceptView',
            e,
          );
        }
      });
    } catch (e) {
      AppLogger.error(
        '❌ Error setting up delayed friends refresh in MinaReceptView',
        e,
      );
    }
  }

  /// Load recipe data through RecipeListViewModel with mount safety checks.
  void _safeLoadRecipeData() {
    try {
      if (mounted) {
        AppLogger.info('🔄 Loading recipe data for MinaReceptView...');

        // RecipeListViewModel loads data automatically from RecipeService
        // No explicit refresh needed here - provider handles this

        AppLogger.success('✅ Recipe data ready for MinaReceptView');
      }
    } catch (e) {
      AppLogger.error('❌ Error loading recipe data in MinaReceptView', e);
    }
  }

  // Sync with online
  Future<void> _syncWithOnline() async {
    final offlineService = context.read<offline_service.OfflineService>();
    final viewModel = context.read<RecipeListViewModel>();

    if (offlineService.isOnline) {
      try {
        final result = await offlineService.syncNow();
        await viewModel.refresh();

        if (mounted) {
          if (result.success && !(result.isRetry)) {
            SnackBarUtils.showSuccess(context, context.l10n.syncComplete);
          } else if (result.success && result.isRetry) {
            SnackBarUtils.showInfo(context, result.message);
          } else {
            SnackBarUtils.showFailure(context, what: result.message);
          }
        }
      } catch (e) {
        if (mounted) {
          SnackBarUtils.showFailure(
            context,
            what: context.l10n.syncFailed(
              SnackBarUtils.userFriendlyMessage(context, e),
            ),
          );
        }
      }
    }
  }

  /// Build recipe interface with filtering, search, sorting, and social integration.
  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<RecipeListViewModel>();
    final isOnline = context.select<offline_service.OfflineService, bool>(
      (svc) => svc.isOnline,
    );
    final tagViewModel = context.watch<PersonalTagViewModel>();
    final personalTags = tagViewModel.tags;
    final libraryEmpty =
        !viewModel.isLoading &&
        !viewModel.hasError &&
        viewModel.recipes.isEmpty &&
        viewModel.searchQuery.isEmpty &&
        !viewModel.hasActiveFilters;
    final firstName = context.select<UserService, String?>(
      (svc) => hemFirstName(svc.currentUserProfile?.displayName),
    );

    // Q6-16 = B (produktbeslut 2026-09-27b, after the prototype): no top
    // bar. The profile avatar it carried stays on Mer (MoreView), and the
    // offline icon's news is the offline banner, which stays at the top
    // (P3).
    final scaffold = Scaffold(
      bottomNavigationBar: viewModel.isSelectionMode
          ? MinaReceptSelectionBox(viewModel: viewModel)
          : null,
      body: FocusTraversalGroup(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // The offline banner, with its count of waiting changes, is the
              // one offline signal on Hem (
              // package-3 answers A-03 and A-09). The separate sync icon went
              // in package 7.
              LayoutComponents.offlineIndicator(),
              Expanded(
                // HEM-HERO: the greeting and tonight scroll away above the
                // library, so a large text size never squeezes the list out.
                child: HemLibraryScroll(
                  nestedKey: _nestedScrollKey,
                  onLibraryScrolled: _onLibraryScrolled,
                  header: DimWhileSelecting(
                    selecting: viewModel.isSelectionMode,
                    child: HemSection(
                      viewModel: context.read<HemViewModel>(),
                      now: clock.now(),
                      firstName: firstName,
                      libraryEmpty: libraryEmpty,
                      isOnline: isOnline,
                      onStartCooking: (recipe) =>
                          _startCooking(context, recipe),
                      onOpenMenu: () =>
                          mainTabSwitchRequest.value = LayoutScaffolds.menuTab,
                    ),
                  ),
                  pinned: _buildLibrary(
                    context,
                    viewModel: viewModel,
                    personalTags: personalTags,
                    personalTagsLoading: tagViewModel.isLoading,
                    libraryEmpty: libraryEmpty,
                  ),
                  // Same condition as the switch in _buildLibrary, so the
                  // shelf is never shown without the switch back.
                  body:
                      _showCookbooks &&
                          !viewModel.isSelectionMode &&
                          !libraryEmpty
                      ? ChangeNotifierProvider<CookbookViewModel>.value(
                          value: _cookbooks!,
                          child: const CookbookShelf(),
                        )
                      : _buildContent(viewModel, isOnline),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return PopScope(
      canPop: !viewModel.isSelectionMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) viewModel.clearSelection();
      },
      child: scaffold,
    );
  }

  /// The pinned part of the library under the Hem section: the switch and
  /// the search row (HM-21).
  Widget _buildLibrary(
    BuildContext context, {
    required RecipeListViewModel viewModel,
    required List<PersonalTag> personalTags,
    required bool personalTagsLoading,
    required bool libraryEmpty,
  }) {
    final showSwitch = !viewModel.isSelectionMode && !libraryEmpty;
    final librarySwitch = showSwitch
        ? LibrarySwitch(
            showCookbooks: _showCookbooks,
            onChanged: _setShowCookbooks,
          )
        : null;
    if (_showCookbooks && librarySwitch != null) {
      return Column(mainAxisSize: MainAxisSize.min, children: [librarySwitch]);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ?librarySwitch,
        if (!libraryEmpty) ...[
          SearchFilterWidget(
            searchQuery: viewModel.searchQuery,
            onSearchChanged: viewModel.updateSearch,
            searchHint: context.l10n.recipeSearchHint,
            // Spoken search query lands as if typed (voice plan Phase 2a).
            enableVoiceInput: true,
            activeTimeFilters: viewModel.activeTimeFilters,
            activeMealTypeFilters: viewModel.activeMealTypeFilters,
            activeRatingFilters: viewModel.activeRatingFilters,
            activeAllergenFilters: viewModel.activeAllergenFilters,
            activeDietaryFilters: viewModel.activeDietaryFilters,
            onTimeFilterToggle: viewModel.toggleTimeFilter,
            onMealTypeFilterToggle: viewModel.toggleMealTypeFilter,
            onRatingFilterToggle: viewModel.toggleRatingFilter,
            onAllergenFilterToggle: viewModel.toggleAllergenFilter,
            onDietaryFilterToggle: viewModel.toggleDietaryFilter,
            personalTagIds: personalTags,
            activePersonalTagFilters: viewModel.activePersonalTagFilters,
            excludedPersonalTagFilters: viewModel.excludedPersonalTagFilters,
            onPersonalTagFilterToggle: viewModel.togglePersonalTagFilter,
            onExcludedPersonalTagFilterToggle:
                viewModel.toggleExcludedPersonalTagFilter,
            personalTagsLoading: personalTagsLoading,
            onManagePersonalTags: () {
              Navigator.pushNamed(context, Routes.settingsPersonalTags);
            },
            // BUT-987: deep-link to allergen/dietary prefs from the filter
            // panel — the prefs drive the allergen/dietary filters above.
            onManageFoodPreferences: () =>
                Navigator.of(context).pushNamed(Routes.settingsAllergens),
            besideField: AppIconButton(
              tintedSquare: true,
              icon: viewModel.isGridView
                  ? ButleryIcons.list
                  : ButleryIcons.grid,
              semanticLabel: viewModel.isGridView
                  ? context.l10n.viewModeList
                  : context.l10n.viewModeGrid,
              onPressed: viewModel.toggleViewMode,
            ),
            searchHistory: viewModel.searchHistory,
            onHistoryTap: (query) => viewModel.updateSearch(query),
            onHistoryRemove: viewModel.removeFromSearchHistory,
            showFilters: false,
            hasActiveFilters: viewModel.hasActiveFilters,
            onClearAllFilters: viewModel.clearAllFilters,
            resultCount: viewModel.matchingCount,
            showStats: false,
            // The filters open as a sheet from the Filter chip.
            showFilterPanel: false,
          ),
        ],
      ],
    );
  }

  /// The quick chips scroll with the cards;
  /// only the switch and the search row stay pinned, so the pinned part cannot
  /// grow past the screen at large text sizes.
  List<Widget> _libraryExtras(RecipeListViewModel viewModel) {
    return [
      ?_invitationCards(),
      SliverToBoxAdapter(
        child: Selector<UserService, Set<String>>(
          selector: (_, svc) => svc.allergenPreferences.trackedAllergens,
          builder: (context, trackedAllergens, _) => QuickFilterChips(
            options: [
              ...QuickFilterChips.getDefaultRecipeFilters(context),
              ...QuickFilterChips.getAllergenFilters(trackedAllergens),
            ],
            selectedIds: getMinaReceptQuickFilterIds(viewModel),
            onFilterToggle: (filterId) => handleMinaReceptQuickFilterToggle(
              context,
              viewModel,
              filterId,
            ),
            leading: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                MinaReceptFilterChip(
                  count: minaReceptPanelFilterCount(viewModel),
                  onTap: () =>
                      unawaited(showMinaReceptFilterSheet(context, viewModel)),
                ),
                const SizedBox(width: AppDimensions.space8),
                MinaReceptSortChip(viewModel: viewModel),
              ],
            ),
          ),
        ),
      ),
    ];
  }

  /// The waiting recipe invitations, on top of the library (BUT-2660).
  Widget? _invitationCards() {
    final invitations = widget.invitations;
    if (invitations == null) return null;
    return SliverToBoxAdapter(
      child: RecipeInvitationsHost(
        viewModel: invitations,
        builder: (context, cards) => Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.layoutMargin,
          ),
          child: Column(children: cards),
        ),
      ),
    );
  }

  // While selecting it stays in view, so "Klar" is never scrolled away.
  Widget _libraryHeading(RecipeListViewModel viewModel) =>
      viewModel.isSelectionMode
      ? PinnedHeaderSliver(
          child: ColoredBox(
            color: Theme.of(context).colorScheme.surface,
            child: MinaReceptLibraryHeader(viewModel: viewModel),
          ),
        )
      : SliverToBoxAdapter(
          child: MinaReceptLibraryHeader(viewModel: viewModel),
        );

  void _handleDeleteWithUndo(RecipeListViewModel viewModel, Recipe recipe) {
    if (!mounted) return;
    final id = recipe.id;
    viewModel.deleteRecipe(id);
    // The delete commits when the snackbar closes, so Ångra is gone from the
    // screen before the commit lands.
    SnackBarUtils.showUndoDeferred(
      context,
      context.l10n.recipeDeleted,
      onUndo: () => viewModel.undoDeleteById(id),
      onCommit: () => viewModel.commitDeletes([id]),
    );
  }

  /// The grid toggle on Mina recept.
  ///
  /// [SliverContentSizedGrid] rather than a `GridView`, and
  /// [ContentSizedGrid]'s doc carries the measurements behind that
  /// (BUT-1911).
  Widget _buildRecipeGrid(
    BuildContext context, {
    required RecipeListViewModel viewModel,
    required List<Recipe> recipes,
  }) {
    return SliverPadding(
      padding: AppDimensions.responsiveContentPadding(context),
      sliver: SliverContentSizedGrid(
        spacing: AppDimensions.responsiveGridSpacing(context),
        columns: AppDimensions.recipeGridColumns(context),
        itemCount: recipes.length,
        itemBuilder: (context, index) => MinaReceptRecipeCard(
          viewModel: viewModel,
          recipe: recipes[index],
          onDelete: (recipe) => _handleDeleteWithUndo(viewModel, recipe),
          index: index,
        ),
      ),
    );
  }

  // Re-offered when the pane appears or the first
  // recipe changes; a pick already made is never replaced by the controller.
  void _offerFirstRecipe(Recipe first) {
    final pane = DetailPaneScope.maybeOf(context);
    if (pane == null ||
        (identical(pane, _offeredTo) && first.id == _offeredId)) {
      return;
    }
    _offeredTo = pane;
    _offeredId = first.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      pane.offerFirst(
        RouteSettings(name: Routes.recipeDetail, arguments: first),
        key: first.id,
      );
    });
  }

  Widget _buildContent(
    RecipeListViewModel viewModel,
    bool isOnline,
  ) {
    if (viewModel.isLoading && viewModel.recipes.isEmpty) {
      return HemLibraryScroll.boxBody(
        StateWidget.skeletonRecipeList(itemCount: 5),
        scrolls: true,
      );
    }

    final recipes = viewModel.recipes;

    // With recipes already fetched, the library stays
    // and the error is a box above it; only a view with nothing to show gets
    // the full-view error.
    if (minaReceptErrorEmptiesView(
      hasError: viewModel.hasError,
      hasRecipes: recipes.isNotEmpty,
    )) {
      return HemLibraryScroll.boxBody(
        StateWidget.error(
          message: viewModel.error!,
          onAction: () {
            viewModel.clearError();
            viewModel.refresh();
          },
          actionLabel: context.l10n.commonRetry,
        ),
      );
    }

    if (recipes.isEmpty) {
      final libraryIsEmpty =
          viewModel.searchQuery.isEmpty && !viewModel.hasActiveFilters;
      return HemLibraryScroll.boxBody(
        leading: libraryIsEmpty
            // An invitation is also seen by someone with no recipes yet.
            ? [?_invitationCards()]
            : [
                ..._libraryExtras(viewModel),
                if (viewModel.isSelectionMode) _libraryHeading(viewModel),
              ],
        libraryIsEmpty
            ? const HemEmptyState()
            : StateWidget.noSearchResults(
                subtitle: searchUnclearText(context, viewModel.searchQuery),
                onAction: viewModel.searchQuery.isNotEmpty
                    ? () => viewModel.updateSearch('')
                    : viewModel.clearAllFilters,
                actionLabel: viewModel.searchQuery.isNotEmpty
                    ? context.l10n.searchClearSearch
                    : context.l10n.searchClearFilters,
              ),
      );
    }

    _offerFirstRecipe(recipes.first);

    return RefreshIndicator(
      onRefresh: () async {
        unawaited(context.read<HemViewModel>().load());
        if (isOnline) {
          await _syncWithOnline();
        } else {
          await viewModel.refresh();
          if (mounted) {
            SnackBarUtils.showWarning(
              context,
              context.l10n.offlineShowingLocal,
            );
          }
        }
      },
      // BUT-2254: everything under the search field scrolls with the cards.
      // In a Column above an Expanded grid it pushed the cards off a phone
      // screen, and at 200 % text the grid got no height.
      // HEM-HERO / BUT-1028: one primary scrollable with no controller of its
      // own, attached to the PrimaryScrollController of Hem's
      // NestedScrollView, which links it to the Hem header; the offset is
      // persisted from its notifications (HemLibraryScroll).
      child: HemLibraryScroll.sliverBody(
        key: ValueKey(
          viewModel.isGridView
              ? 'recipe-grid-scrollable'
              : 'recipe-list-scrollable',
        ),
        slivers: [
          ..._libraryExtras(viewModel),
          // BUT-982: first-use hint teaching the swipe-to-edit / -delete card
          // gesture; self-dismisses once per device.
          if (!viewModel.isSelectionMode && !viewModel.isGridView)
            const SliverToBoxAdapter(child: SwipeHintBanner()),
          if (viewModel.hasError)
            SliverToBoxAdapter(
              child: Padding(
                padding: AppDimensions.responsiveContentPadding(context),
                child: minaReceptSectionError(
                  context,
                  onRetry: () {
                    viewModel.clearError();
                    viewModel.refresh();
                  },
                ),
              ),
            ),
          if (viewModel.showOnboardingBanner)
            SliverToBoxAdapter(
              child: MinaReceptOnboardingBanner(viewModel: viewModel),
            ),
          if (viewModel.showWelcomeBanner)
            SliverToBoxAdapter(
              child: MinaReceptWelcomeBanner(viewModel: viewModel),
            ),
          if (viewModel.searchQuery.isEmpty && !viewModel.hasActiveFilters)
            SliverToBoxAdapter(
              child: MinaReceptDiscoveryShelves(
                queryVm: context.read<RecipeQueryViewModel>(),
                seasonalMonthFuture: _seasonalMonthFuture,
                seasonalHeroService: _seasonalHeroService,
              ),
            ),
          SliverToBoxAdapter(child: SearchNoteRow(viewModel.searchQuery)),
          _libraryHeading(viewModel),
          if (viewModel.isGridView)
            _buildRecipeGrid(
              context,
              viewModel: viewModel,
              recipes: recipes,
            )
          else if (Breakpoints.isMobile(context))
            SliverResponsiveListGrid<Recipe>(
              items: recipes,
              spacing: AppDimensions.space8,
              padding: AppDimensions.responsiveContentPadding(context),
              animate: true,
              itemBuilder: (context, recipe) => MinaReceptRecipeCard(
                viewModel: viewModel,
                recipe: recipe,
                onDelete: (r) => _handleDeleteWithUndo(viewModel, r),
                index: recipes.indexOf(recipe),
              ),
            )
          else
            // A row is as tall as its content, so a wide layout columns them
            // without a fixed aspect ratio.
            SliverPadding(
              padding: AppDimensions.responsiveContentPadding(context),
              sliver: SliverContentSizedGrid(
                spacing: AppDimensions.responsiveGridSpacing(context),
                columns: Breakpoints.isDesktop(context) ? 3 : 2,
                itemCount: recipes.length,
                itemBuilder: (context, index) => MinaReceptRecipeCard(
                  viewModel: viewModel,
                  recipe: recipes[index],
                  onDelete: (r) => _handleDeleteWithUndo(viewModel, r),
                  index: index,
                ),
              ),
            ),
          if (viewModel.canLoadMore)
            SliverToBoxAdapter(
              child: Padding(
                padding: AppDimensions.responsiveContentPadding(context),
                child: ActionButtons.primaryButton(
                  context,
                  label: context.l10n.recipeShowMore,
                  onPressed: () => viewModel.loadMore(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Whether an error takes the whole view. "Fel i en sektion tömmer aldrig
/// hela vyn": only a view with nothing fetched to
/// show gets the full-view error; with recipes the library stays and the
/// section error box sits above it.
@visibleForTesting
bool minaReceptErrorEmptiesView({
  required bool hasError,
  required bool hasRecipes,
}) => hasError && !hasRecipes;

/// P5-U05 (hem ERROR): the recipe section's error box: what happened, what
/// was kept, and Försök igen (content-style-guide.md).
@visibleForTesting
Widget minaReceptSectionError(
  BuildContext context, {
  required VoidCallback onRetry,
}) => ButlerySectionState.error(
  message: context.l10n.minaReceptRefreshFailed,
  preserved: context.l10n.minaReceptRefreshPreserved,
  actionLabel: context.l10n.commonRetry,
  onAction: onRetry,
);
