// lib/views/recipe_detail_view.dart

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/buttons/butlery_close_button.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:flutter/semantics.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/views/recipe_detail/recipe_source_artefact_sheet.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:butlery/core/utils/firebase_url_utils.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:provider/provider.dart';
import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/core/router/recipe_detail_route_args.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/views/recipe_detail/cook_snap_visibility.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/recipe_detail/fork_placement.dart';
import 'package:butlery/views/recipe_detail/recipe_menu_role.dart';
import 'package:butlery/views/recipe_detail/recipe_profile_visibility.dart';
import 'package:butlery/views/cooking_mode_view.dart' show CookingModeExit;
import 'package:butlery/views/recipe_detail/handlers/cooked_finish_flow.dart';
import 'package:butlery/views/recipe_detail/recipe_action_bar.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_actions.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_hero_buttons.dart';
import 'package:butlery/widgets/cookbooks/cookbook_note_banner.dart';
import 'package:butlery/widgets/menu/household_recipe_notice.dart';
import 'package:butlery/widgets/recipe/recipe_image_states.dart';
import 'package:butlery/widgets/recipe/recipe_step_timer.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/widgets/recipe/recipe_hero_photo_flow.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_comments.dart';
import 'package:butlery/core/utils/common_dialog_actions.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_sharing_status.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_shared_widgets.dart';
import 'package:butlery/widgets/recipe/recipe_about_section.dart';
import 'package:butlery/views/recipe_detail/borrowed_image_frame.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_tablet_content.dart';
import 'package:butlery/core/responsive/breakpoints.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/widgets/recipe/recipe_share_sheet.dart';
import 'package:butlery/widgets/common/layout_components.dart';
import 'package:butlery/widgets/realtime/conflict_banner.dart';
import 'package:butlery/widgets/realtime/recipe_suggestion_notice.dart';
import 'package:butlery/widgets/recipe/recipe_waiting_row_host.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/image/image_config.dart';
import 'package:butlery/widgets/tagging/tagging_widgets.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/widgets/common/navigation/adaptive_navigation.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';
import 'package:butlery/widgets/social/report_content_dialog.dart';
import 'package:butlery/widgets/recipe/cook_snap_gallery.dart';
import 'package:butlery/widgets/recipe/recipe_fold_section.dart';
import 'package:butlery/widgets/recipe/heirloom_section.dart';
import 'package:butlery/viewmodels/cook_snap_viewmodel.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/keyboard/app_actions.dart';
import 'package:butlery/models/social/content_type.dart';
import 'package:butlery/models/social_request.dart';
import 'package:butlery/services/recipe_print_service.dart' as print_service;
import 'package:butlery/services/social/modules/recipe_share_request_module.dart';
import 'package:butlery/widgets/image/image_picker_dialogs.dart';
import 'package:butlery/core/utils/external_link.dart';
import 'package:butlery/models/realtime/realtime_resource.dart';
import 'package:butlery/widgets/realtime/restore_overwritten_version.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/shopping/recipe_pantry_check.dart';
import 'package:butlery/widgets/guest/guest_account_sheet.dart';
import 'package:butlery/widgets/guest/guest_gate.dart';

/// BUT-403 identifier scheme for this view (browser a11y tree hooks):
///  - `btn-edit-recipe`     → overflow menu → Edit
///  - `btn-delete-recipe`   → overflow menu → Delete
///  - `btn-start-cooking`   → hero bar start cooking-mode
///  - `btn-mark-cooked`     → "Lagat idag" chip in metadata (handled in
///     recipe_detail_metadata.dart)
///
/// Menu actions for the recipe detail overflow menu.
enum _MenuAction {
  edit,
  suggestChange,
  fork,
  addToMenu,
  generateShoppingList,
  share,
  reTag,
  editTags,
  profileVisibility,
  delete,
  toggleCollaboration,
  source,
  viewSourceArtefact,
  printRecipe,
  restoreVersion,
  report,
}

/// Recipe Detail View - Complete recipe display with metadata, actions, and social features
/// This view provides comprehensive recipe details including:
/// - Recipe content (description, images, instructions)
/// - Recipe metadata (portions, time, rating, tags)
/// - Social features (comments, sharing, ratings)
/// - User actions (edit, delete, share, fork)
/// - Portion scaling functionality
/// - Fullscreen image viewing
class RecipeDetailView extends StatefulWidget {
  final Recipe recipe;
  final bool scrollToComments;

  // When true, owner actions (favorite, edit, edit-tags, delete) are hidden.
  // Non-owner actions (save-a-copy, comments, ratings) remain visible.
  // Use this when showing a friend's recipe that the current user cannot edit.
  final bool readOnly;

  // A server-written public profile copy of someone else's recipe. Implies
  // readOnly, and additionally hides everything that reads or writes the
  // original's social data, because the copy carries none of it.
  final bool publicCopy;

  // When non-null, the owner is viewing their own recipe via a share-request
  // notification. A banner is shown prompting them to share the recipe with
  // the requester.
  final SocialRequest? shareRequest;

  /// BUT-1613: present count carried from a planned weekly-menu meal, forwarded
  /// to cooking mode so it opens pre-scaled to who's home. Null for every other
  /// entry point into recipe detail.
  final int? presentServings;

  /// The name of the view the back button returns to.
  /// Null keeps "Tillbaka".
  final String? backTo;

  /// BUT-1325: set when opened from a cookbook that keeps a note for this
  /// recipe; the note is shown at the top and is not part of the recipe.
  final String? cookbookName;
  final String? cookbookNote;

  /// A household member's recipe opened from the household week; see
  /// [RecipeDetailRouteArgs.householdRecipe].
  final bool householdRecipe;
  final String? householdOwnerName;

  /// See [RecipeDetailRouteArgs.weekVariants].
  final List<EntryVariant>? weekVariants;

  const RecipeDetailView({
    super.key,
    required this.recipe,
    this.scrollToComments = false,
    this.readOnly = false,
    this.publicCopy = false,
    this.shareRequest,
    this.presentServings,
    this.backTo,
    this.cookbookName,
    this.cookbookNote,
    this.householdRecipe = false,
    this.householdOwnerName,
    this.weekVariants,
  });

  /// The page `Routes.recipeDetail` opens for [args], which must carry a
  /// recipe.
  factory RecipeDetailView.fromRouteArgs(RecipeDetailRouteArgs args) =>
      RecipeDetailView(
        recipe: args.recipe!,
        scrollToComments: args.scrollToComments,
        readOnly: args.readOnly,
        publicCopy: args.publicCopy,
        shareRequest: args.shareRequest,
        presentServings: args.presentServings,
        cookbookName: args.cookbookName,
        cookbookNote: args.cookbookNote,
        householdRecipe: args.householdRecipe,
        householdOwnerName: args.householdOwnerName,
        weekVariants: args.weekVariants,
      );

  @override
  State<RecipeDetailView> createState() => _RecipeDetailViewState();
}

class _RecipeDetailViewState extends State<RecipeDetailView> {
  late final SocialRecipeViewModel _socialRecipeViewModel;

  @override
  void initState() {
    super.initState();
    _socialRecipeViewModel = ServiceLocator.get<SocialRecipeViewModel>();
  }

  @override
  void dispose() {
    _socialRecipeViewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => RecipeDetailViewModel(
            recipe: widget.recipe,
            weekVariants: widget.weekVariants,
          ),
        ),
        ChangeNotifierProvider<SocialRecipeViewModel>.value(
          value: _socialRecipeViewModel,
        ),
        ChangeNotifierProvider.value(
          value: ServiceLocator.get<UserService>(),
        ),
      ],
      child: _RecipeDetailViewContent(
        recipe: widget.recipe,
        scrollToComments: widget.scrollToComments,
        readOnly: widget.readOnly || widget.publicCopy,
        // The household grant opens only the recipe document, so the owner's
        // social data is hidden as for a public copy.
        publicCopy: widget.publicCopy || widget.householdRecipe,
        shareRequest: widget.shareRequest,
        presentServings: widget.presentServings,
        backTo: widget.backTo,
        cookbookName: widget.cookbookName,
        cookbookNote: widget.cookbookNote,
        householdRecipe: widget.householdRecipe,
        householdOwnerName: widget.householdOwnerName,
      ),
    );
  }
}

class _RecipeDetailViewContent extends StatefulWidget {
  final Recipe recipe;
  final bool scrollToComments;
  final bool readOnly;
  final bool publicCopy;
  final SocialRequest? shareRequest;

  /// BUT-1613: present count forwarded to cooking mode (see RecipeDetailView).
  final int? presentServings;
  final String? backTo;
  final String? cookbookName;
  final String? cookbookNote;
  final bool householdRecipe;
  final String? householdOwnerName;

  const _RecipeDetailViewContent({
    required this.recipe,
    this.scrollToComments = false,
    this.readOnly = false,
    this.publicCopy = false,
    this.shareRequest,
    this.presentServings,
    this.backTo,
    this.cookbookName,
    this.cookbookNote,
    this.householdRecipe = false,
    this.householdOwnerName,
  });

  @override
  State<_RecipeDetailViewContent> createState() =>
      _RecipeDetailViewContentState();
}

class _RecipeDetailViewContentState extends State<_RecipeDetailViewContent> {
  late RecipeDetailActions _actions;
  StepTimerService? _timerService;
  UserService? _userService;

  // P5-U26b: this recipe's versions of the owner's that another person's save
  // overwrote, kept 30 days behind "Återställ". Keyed
  // by the recipe's id, as the ConflictBanner below is.
  RestorableVersionsWatcher? _restorable;

  // Q4-03: the pantry the add-to-shopping-list button counts against.
  late final RecipePantryWatcher _pantry;

  // Where the waiting row scrolls to, and whether the share request is still
  // unanswered.
  final _shareRequestKey = GlobalKey();
  final _commentsKey = GlobalKey();
  final _shareRequestOpen = ValueNotifier<bool>(true);

  @override
  void initState() {
    super.initState();
    _timerService = ServiceLocator.tryGet<StepTimerService>();
    _actions = RecipeDetailActions();
    _pantry = RecipePantryWatcher(
      pantryService: ServiceLocator.tryGet<PantryService>(),
      userId: ServiceLocator.tryGet<AuthRepository>()?.currentUserId,
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
    // A public copy is someone else's data: nothing about it is watched.
    if (!widget.publicCopy) {
      _restorable = RestorableVersionsWatcher(
        entity: ConflictEntity.recipeOwn,
        resourceId: widget.recipe.id,
        onChanged: () {
          if (mounted) setState(() {});
        },
      );
    }

    // BUT-1322: portion state initialized synchronously (household-size
    // default, recipe portions as scaling base) so the first frame already
    // renders the right amounts and the PortionScaler mounts with the right
    // initial value. Replaces the old post-frame onPortionChanged bootstrap.
    _actions.initializeScaling(widget.recipe);

    // BUT-1515: on a cold deep-link into a recipe the user profile can still be
    // loading when initializeScaling runs above, so the household-size default
    // falls back to the recipe's own portions. Re-apply it once the profile
    // finishes loading (UserService notifies), unless the user has meanwhile
    // scaled by hand.
    _userService = ServiceLocator.get<UserService>();
    _userService!.addListener(_onUserServiceChanged);
  }

  /// Q4-03 = A (produktbeslut 2026-09-24; content-style-guide.md:76,
  /// "Lägg 2 varor i inköpslistan"): the button names how many items it
  /// adds, counting only what the pantry does not already cover. While the
  /// pantry is loading or cannot be read it says "Lägg i inköpslistan".
  /// Q6-09 = C (produktbeslut 2026-09-27b): when the pantry covers
  /// everything there is no button; the action bar says "Allt finns
  /// hemma".
  String _addToListLabel(BuildContext context, Recipe recipe) {
    if (_actions.pantryCoversAll(recipe, _pantry.pantry)) {
      return context.l10n.recipeAllAtHome;
    }
    final count = _actions.countToBuy(recipe, _pantry.pantry);
    return count == null
        ? context.l10n.recipeAddToShoppingList
        : context.l10n.recipeAddCountToShoppingList(count);
  }

  void _onUserServiceChanged() {
    if (!mounted) return;
    if (_actions.refreshHouseholdDefault(widget.recipe)) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _restorable?.dispose();
    _pantry.dispose();
    _shareRequestOpen.dispose();
    _userService?.removeListener(_onUserServiceChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Consumer<RecipeDetailViewModel>(
      builder: (context, viewModel, child) {
        // Loading state (if deleting)
        // The loading line says what is happening: "Raderar receptet …"
        // (enhet-0 recipeDeleting; content-style-guide.md:63, :84). The bar
        // keeps the recipe's name so the user still knows where they are.
        if (viewModel.isDeleting) {
          return ButleryPage.undersida(
            title: viewModel.recipe.title,
            backTo: widget.backTo,
            body: StateWidget.loading(message: context.l10n.recipeDeleting),
          );
        }

        final recipe = viewModel.recipe;
        final bottomPadding = MediaQuery.of(context).padding.bottom;
        final isOthersRecipe = showForkInAppBar(
          recipe.createdBy,
          ServiceLocator.get<PermissionService>().currentUserId,
        );
        // Q6-08 = A: the menu follows who the user is to the recipe
        final menuRole = recipeMenuRole(
          recipe,
          ServiceLocator.get<PermissionService>().currentUserId,
        );
        final ownsMenu = !widget.readOnly && menuRole == RecipeMenuRole.owner;
        // Q4-03: "Lägg {n} varor i inköpslistan", counted against the
        // pantry. Q6-09 = C: "Allt finns hemma" when it covers everything.
        final addToListLabel = _addToListLabel(context, recipe);
        final allAtHome = _actions.pantryCoversAll(recipe, _pantry.pantry);
        Future<void> startCooking() async {
          // Cooking mode is always full screen, so inside the detail pane it
          // goes on the root navigator and returns to the same pane state.
          final exit =
              await Navigator.of(
                context,
                rootNavigator: DetailPane.isInside(context),
              ).pushNamed<Object?>(
                Routes.cookingMode,
                // BUT-1613: forward the present count (map form) when this detail
                // view was opened from a planned meal, so cooking mode opens
                // pre-scaled; without it the key is left out.
                // Q6-05 = C: on a recipe that is not the user's to edit, the
                // empty state offers "Spara min kopia" instead of "Skriv
                // stegen".
                arguments: {
                  'recipe': recipe,
                  'presentServings': ?widget.presentServings,
                  'copyInsteadOfEdit': widget.readOnly || isOthersRecipe,
                },
              );
          if (!context.mounted) return;
          switch (exit) {
            // "Klart": who ate, record the cook, pantry, then a snackbar with
            // Ångra. The per-day debounce stays in the flow.
            case CookingModeExit.finished:
              if (!widget.publicCopy) {
                await CookedFinishFlow.run(
                  context,
                  viewModel,
                  _actions.currentPortions,
                );
              }
            // Q6-05 = C: "Spara min kopia" does exactly that, through the
            // same copy path as "Spara till mitt kök".
            case CookingModeExit.saveCopy:
              await _handleMenuAction(
                context,
                _MenuAction.fork,
                viewModel,
                recipe,
              );
            // A recipe without steps: "Skriv stegen" opens the editor, or
            // the copy path when the recipe is not the user's to edit.
            case CookingModeExit.editRecipe:
              if (widget.readOnly || isOthersRecipe) {
                await _handleMenuAction(
                  context,
                  _MenuAction.fork,
                  viewModel,
                  recipe,
                );
              } else {
                await _actions.editRecipe(context);
              }
            case CookingModeExit.toShoppingList:
              await _actions.showAddToCartConfirmation(
                context,
                pantry: _pantry.pantry,
              );
            default:
              break;
          }
        }

        final navItems = ButleryAdaptiveNavigation.getNavigationItems(context);
        void openDestination(int index) => navItems[index].route == Routes.home
            ? AppActions.returnToHome(
                Navigator.of(context, rootNavigator: true),
              )
            : Navigator.pushNamed(context, navItems[index].route);
        // The same rule as the shell, so the recipe
        // does not drop back to the bottom row on a width where Hem, Meny,
        // Inköp and Mer draw the rail.
        final inPane = DetailPane.isInside(context);
        final paneController = DetailPaneScope.maybeOf(context);
        final paneExpanded = paneController?.expanded ?? false;
        // The pane's host already draws the rail, so the recipe adds none.
        final railNavigation =
            !inPane && useNavigationRail(MediaQuery.sizeOf(context));
        final paneLeading =
            inPane && paneController != null && !Navigator.of(context).canPop();

        return Scaffold(
          backgroundColor: cs.surface,
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RecipeActionBar(
                isOthersRecipe: isOthersRecipe,
                onStartCooking: startCooking,
                onAddToShoppingList: () => _actions.showAddToCartConfirmation(
                  context,
                  pantry: _pantry.pantry,
                ),
                addToShoppingListLabel: addToListLabel,
                allAtHome: allAtHome,
                hasSteps: recipe.instructions.isNotEmpty,
                onWriteSteps: widget.readOnly
                    ? null
                    : () => _actions.editRecipe(context),
              ),
              if (!railNavigation && !inPane)
                ButleryBottomNavigation(
                  currentIndex: 0,
                  items: navItems,
                  onTap: openDestination,
                ),
            ],
          ),
          body: _withTimerClock(
            recipe.id,
            _withRail(
              show: railNavigation,
              items: navItems,
              onTap: openDestination,
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: LayoutComponents.offlineIndicator(),
                  ),
                  // A conflict on this recipe opens the drawn banner and, from  claim-lint:ok reindented only
                  // it, the two-column choice (own  claim-lint:ok reindented only
                  // recipe, both versions shown, the choice is the decision),
                  // mounted as edit_recipe_view does. Scoped by the recipe's id,
                  // never by position. On a shared recipe whose edit was kept as a
                  // suggestion the banner says so and opens it (P5-U27b); without
                  // a stored suggestion it keeps the choice (PQ-02 = A).
                  SliverToBoxAdapter(
                    child: ConflictBanner(filterDocId: recipe.id),
                  ),
                  // P5-U27b: suggestions to this recipe, for their 7 days.  claim-lint:ok reindented only
                  // The owner is found from the  claim-lint:ok reindented only
                  // recipe's owner id, never from what the page shows. Collapses
                  // when nothing is kept.
                  if (!widget.publicCopy)
                    SliverToBoxAdapter(
                      child: RecipeSuggestionNotice(
                        recipeId: recipe.id,
                        isOwner:
                            recipe.ownerUid != null &&
                            recipe.ownerUid ==
                                ServiceLocator.get<PermissionService>()
                                    .currentUserId,
                      ),
                    ),
                  if (!widget.publicCopy &&
                      recipe.ownerUid != null &&
                      recipe.ownerUid ==
                          ServiceLocator.get<PermissionService>().currentUserId)
                    SliverToBoxAdapter(
                      child: ValueListenableBuilder<bool>(
                        valueListenable: _shareRequestOpen,
                        builder: (_, open, _) => RecipeWaitingRowHost(
                          recipeId: recipe.id,
                          shareRequestPending:
                              open &&
                              widget.shareRequest != null &&
                              recipe.createdBy ==
                                  ServiceLocator.get<PermissionService>()
                                      .currentUserId,
                          shareRequestKey: _shareRequestKey,
                          commentsKey: _commentsKey,
                        ),
                      ),
                    ),
                  // App bar with recipe title and actions
                  // BUT-706: a SliverAppBar, because the hero image collapses
                  // into the bar. One bar on both platforms (B-45).
                  SliverAppBar(
                    expandedHeight: recipe.imageUrls.isEmpty
                        ? null
                        : Breakpoints.isMobile(context)
                        ? 200.0
                        : MediaQuery.of(context).size.height * 0.3,
                    floating: false,
                    pinned: true,
                    backgroundColor: cs.surface,
                    foregroundColor: cs.onSurface,
                    // UI Redesign: Custom leading widget (back button)
                    // BUT-2194: the leading slot is 56 dp, so 4 dp padding leaves
                    // the button its full 48 dp tap target.
                    leadingWidth: paneLeading
                        ? _PaneLeadingButton.widthFor(context)
                        : null,
                    leading: paneLeading
                        ? _PaneLeadingButton(controller: paneController)
                        : Padding(
                            padding: const EdgeInsets.all(AppDimensions.space4),
                            child: RecipeHeroButton(
                              ringVisible: recipe.imageUrls.isNotEmpty,
                              icon: ButleryIcons.arrowLeft,
                              onPressed: () => Navigator.pop(context),
                              tooltip: widget.backTo == null
                                  ? context.l10n.accessibilityBackButton
                                  : context.l10n.commonBackTo(widget.backTo!),
                            ),
                          ),
                    // Mönster 3 · Mediehero: the title
                    // stands under the hero, never on top of the food.
                    title: const SizedBox.shrink(),
                    flexibleSpace: recipe.imageUrls.isEmpty
                        ? null
                        : FlexibleSpaceBar(
                            background: Stack(
                              fit: StackFit.expand,
                              children: [
                                Hero(
                                  tag: ImageConfig.recipeHeroTag(recipe.id),
                                  child: BorrowedImageFrame(
                                    imageUrl: recipe.imageUrls.first,
                                    sourceUrl: recipe.sourceUrl,
                                    child: Semantics(
                                      label: context
                                          .l10n
                                          .a11yRecipeImageFullscreen,
                                      button: true,
                                      child: GestureDetector(
                                        onTap: () =>
                                            RecipeDetailSharedWidgets.showFullscreenImage(
                                              context,
                                              recipe.imageUrls,
                                              0,
                                            ),
                                        child: CachedNetworkImage(
                                          imageUrl: recipe.imageUrls.first,
                                          cacheKey:
                                              FirebaseUrlUtils.stableCacheKey(
                                                recipe.imageUrls.first,
                                              ),
                                          fit: BoxFit.cover,
                                          memCacheWidth:
                                              (600 *
                                                      MediaQuery.of(
                                                        context,
                                                      ).devicePixelRatio)
                                                  .round(),
                                          // A still plate while the photo loads,
                                          // never a spinner (U05 test plan).
                                          placeholder: (context, url) =>
                                              ColoredBox(
                                                color:
                                                    cs.surfaceContainerHighest,
                                              ),
                                          errorWidget: (context, url, error) =>
                                              const RecipeImageFailedPlate(),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                if (_canAddPhoto(recipe))
                                  PositionedDirectional(
                                    end: AppDimensions.space8,
                                    bottom: AppDimensions.space8,
                                    child: RecipeHeroButton(
                                      icon: ButleryIcons.camera,
                                      tooltip: context.l10n.recipeAddPhoto,
                                      onPressed: () =>
                                          RecipeHeroPhotoFlow.run(context),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                    // UI Redesign: Hero action buttons with cream background.
                    // BUT-2194: 4 dp above and below in the 56 dp bar leaves each
                    // button its full 48 dp tap target.
                    actions: [
                      // Someone else's recipe: a small dark "Spara" where the
                      // heart sits (a copy is what you can favourite).
                      if (isOthersRecipe)
                        Padding(
                          padding: AppDimensions.paddingVertical4,
                          child: Semantics(
                            identifier: 'btn-save-copy',
                            button: true,
                            child: FormButton(
                              key: const ValueKey(
                                'test-recipe-detail-save-copy',
                              ),
                              label: context.l10n.commonSave,
                              semanticLabel: context.l10n.recipeSaveToMyKitchen,
                              minimumSize: const Size(0, 40),
                              onPressed: () => _handleMenuAction(
                                context,
                                _MenuAction.fork,
                                viewModel,
                                recipe,
                              ),
                            ),
                          ),
                        )
                      // Favorite toggle — owner-only (hidden for a friend's recipe)
                      else if (!widget.readOnly)
                        Padding(
                          key: const ValueKey('test-recipe-detail-favorite'),
                          padding: AppDimensions.paddingVertical4,
                          child: Semantics(
                            identifier: 'btn-favorite-recipe',
                            button: true,
                            child: RecipeHeroButton(
                              ringVisible: recipe.imageUrls.isNotEmpty,
                              icon: recipe.isFavorite
                                  ? ButleryIcons.favourite
                                  : ButleryIcons.favouriteOutline,
                              onPressed: () async {
                                await viewModel.toggleFavorite();
                                if (!context.mounted) return;
                                // BUT-905: announce the new state to screen readers,
                                // which the icon swap alone doesn't convey.
                                SemanticsService.sendAnnouncement(
                                  View.of(context),
                                  viewModel.recipe.isFavorite
                                      ? context.l10n.a11yRecipeFavorited
                                      : context.l10n.a11yRecipeUnfavorited,
                                  Directionality.of(context),
                                );
                              },
                              tooltip: recipe.isFavorite
                                  ? context.l10n.favoritesRemove
                                  : context.l10n.favoritesAdd,
                            ),
                          ),
                        ),
                      // More actions menu
                      Padding(
                        key: const ValueKey('test-recipe-detail-more'),
                        padding: const EdgeInsetsDirectional.only(
                          top: AppDimensions.space4,
                          bottom: AppDimensions.space4,
                          end: AppDimensions.space8,
                        ),
                        child: RecipeHeroMenuButton<_MenuAction>(
                          // The SR name must describe the whole menu, not one
                          // item (WCAG 4.1.2).
                          tooltip: context.l10n.a11yRecipeMoreActions,
                          ringVisible: recipe.imageUrls.isNotEmpty,
                          icon: ButleryIcons.moreVertical,
                          choices: [
                            // Edit — owner-only (hidden for a friend's recipe)
                            if (ownsMenu)
                              ButleryMenuChoice(
                                itemKey: const ValueKey(
                                  'test-recipe-detail-edit',
                                ),
                                value: _MenuAction.edit,
                                icon: ButleryIcons.pencil,
                                featured: true,
                                featuredLabel: context.l10n.recipeEdit,
                                label: context.l10n.recipeEdit,
                              ),
                            // Q6-08 = A: a member of someone else's shared
                            // recipe sees "Föreslå ändring" where the owner
                            // sees Redigera.
                            if (!widget.readOnly &&
                                menuRole == RecipeMenuRole.member)
                              ButleryMenuChoice(
                                itemKey: const ValueKey(
                                  'test-recipe-detail-suggest-change',
                                ),
                                value: _MenuAction.suggestChange,
                                icon: ButleryIcons.star,
                                label: context.l10n.recipeSuggestChange,
                              ),
                            // Owned/local recipes keep "Create copy" here as a
                            // secondary action; shared recipes promote it to the
                            // app-bar instead (BUT-972).
                            if (showForkInOverflow(
                              recipe.createdBy,
                              ServiceLocator.get<PermissionService>()
                                  .currentUserId,
                            ))
                              ButleryMenuChoice(
                                value: _MenuAction.fork,
                                icon: ButleryIcons.copy,
                                label: context.l10n.recipeCreateCopy,
                              ),
                            // BUT-999: add to weekly menu — opens the
                            // multi-select day/slot picker.
                            ButleryMenuChoice(
                              itemKey: const ValueKey(
                                'test-recipe-detail-add-to-menu',
                              ),
                              value: _MenuAction.addToMenu,
                              icon: ButleryIcons.calendar,
                              featured: true,
                              featuredLabel: context.l10n.recipeMenuWeekMenu,
                              label: context.l10n.bulkAddToMenu,
                            ),
                            ButleryMenuChoice(
                              value: _MenuAction.generateShoppingList,
                              icon: ButleryIcons.shoppingCart,
                              featured: true,
                              featuredLabel:
                                  context.l10n.recipeMenuShoppingList,
                              label: context.l10n.recipeCreateShoppingList,
                            ),
                            ButleryMenuChoice(
                              itemKey: const ValueKey(
                                'test-recipe-detail-share-recipe',
                              ),
                              value: _MenuAction.share,
                              icon: ButleryIcons.share2,
                              featured: true,
                              featuredLabel: context.l10n.commonShare,
                              label: context.l10n.commonShare,
                            ),
                            // reTag/editTags/delete — owner-only: each writes
                            // the recipe.
                            if (ownsMenu)
                              ButleryMenuChoice(
                                value: _MenuAction.reTag,
                                icon: ButleryIcons.tag,
                                label: context.l10n.recipeUpdateTags,
                              ),
                            if (ownsMenu)
                              ButleryMenuChoice(
                                value: _MenuAction.editTags,
                                icon: ButleryIcons.pencil,
                                label: context.l10n.recipeEditTags,
                              ),
                            if (ownsMenu)
                              ?profileVisibilityChoice<_MenuAction>(
                                context,
                                recipe: recipe,
                                value: _MenuAction.profileVisibility,
                              ),
                            if (ownsMenu)
                              ButleryMenuChoice(
                                itemKey: const ValueKey(
                                  'test-recipe-detail-delete',
                                ),
                                value: _MenuAction.delete,
                                icon: ButleryIcons.trash2,
                                label: context.l10n.recipeDelete,
                                danger: true,
                              ),
                            // Collaboration toggle (owner only)
                            if (!widget.publicCopy &&
                                recipe.createdBy ==
                                    ServiceLocator.get<PermissionService>()
                                        .currentUserId)
                              ButleryMenuChoice(
                                value: _MenuAction.toggleCollaboration,
                                icon: recipe.isCollaborative
                                    ? ButleryIcons.x
                                    : ButleryIcons.usersPlus,
                                label: recipe.isCollaborative
                                    ? context.l10n.recipeCollaborationDisable
                                    : context.l10n.recipeCollaborationEnable,
                              ),
                            // BUT-1819: hidden unless the value is a real
                            // link. Otherwise the menu offers an action that
                            // can only produce an error — the same dead
                            // affordance the source ROW just stopped drawing.
                            if (isSafeExternalUrl(recipe.sourceUrl))
                              ButleryMenuChoice(
                                value: _MenuAction.source,
                                icon: ButleryIcons.link,
                                label: context.l10n.recipeViewSource,
                              ),
                            // BUT-1079: the captured source artefact (OCR text,
                            // transcript, pasted text) — distinct from the URL
                            // open above.
                            if (recipe.core.sourceArtefact != null)
                              ButleryMenuChoice(
                                value: _MenuAction.viewSourceArtefact,
                                icon: ButleryIcons.file,
                                label: context.l10n.recipeViewCapturedSource,
                              ),
                            if (kIsWeb)
                              ButleryMenuChoice(
                                value: _MenuAction.printRecipe,
                                icon: ButleryIcons.file,
                                label: context.l10n.recipePrint,
                              ),
                            // P5-U26b: only the owner's own recipe keeps
                            // overwritten versions, and the row shows only
                            // while one is kept.
                            if (!widget.readOnly &&
                                (_restorable?.versions.isNotEmpty ?? false))
                              ButleryMenuChoice(
                                itemKey: const ValueKey(
                                  'test-recipe-detail-restore-version',
                                ),
                                value: _MenuAction.restoreVersion,
                                icon: ButleryIcons.history,
                                label: context.l10n.overwrittenRestoreAction,
                              ),
                            ButleryMenuChoice(
                              value: _MenuAction.report,
                              icon: ButleryIcons.flag,
                              iconColor: Theme.of(context).colorScheme.error,
                              label: context.l10n.reportContent,
                            ),
                          ],
                          onSelected: (action) => _handleMenuAction(
                            context,
                            action,
                            viewModel,
                            recipe,
                          ),
                        ),
                      ),
                    ],
                  ),

                  // Share-request banner: shown when the owner opens their own recipe
                  // via a share-request notification (FCM nav helper). Lets them
                  // accept or dismiss the request inline without navigating away.
                  if (widget.shareRequest != null &&
                      recipe.createdBy ==
                          ServiceLocator.get<PermissionService>().currentUserId)
                    SliverToBoxAdapter(
                      child: _ShareRequestBanner(
                        key: _shareRequestKey,
                        shareRequest: widget.shareRequest!,
                        onResolved: () => _shareRequestOpen.value = false,
                      ),
                    ),

                  if (widget.cookbookName != null &&
                      widget.cookbookNote != null)
                    SliverToBoxAdapter(
                      child: CookbookNoteBanner(
                        cookbookName: widget.cookbookName!,
                        note: widget.cookbookNote!,
                      ),
                    ),

                  if (widget.householdRecipe)
                    SliverToBoxAdapter(
                      child: HouseholdRecipeNotice(
                        ownerName: widget.householdOwnerName,
                      ),
                    ),

                  // Recipe content — tablet uses two-column layout, mobile single-column
                  SliverToBoxAdapter(
                    child:
                        (inPane ? !paneExpanded : Breakpoints.isMobile(context))
                        ? _buildMobileContent(
                            context,
                            viewModel,
                            recipe,
                            bottomPadding,
                            cs,
                          )
                        : ButleryPageBody(
                            width: PageWidth.wide,
                            child: RecipeDetailTabletContent(
                              recipe: recipe,
                              viewModel: viewModel,
                              scrollToComments: widget.scrollToComments,
                              actions: _actions,
                              canAddPhoto: _canAddPhoto(recipe),
                              commentsKey: _commentsKey,
                              publicCopy: widget.publicCopy,
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// The corner clock for the recipe's running step timers.
  Widget _withTimerClock(String recipeId, Widget child) {
    final service = _timerService;
    if (service == null) return child;
    return RecipeTimerClockHost(
      recipeId: recipeId,
      service: service,
      child: child,
    );
  }

  /// The rail beside the content, read after it as in the shell.
  Widget _withRail({
    required bool show,
    required List<AdaptiveNavigationItem> items,
    required ValueChanged<int> onTap,
    required Widget child,
  }) {
    if (!show) return child;
    return Row(
      children: [
        Semantics(
          sortKey: const OrdinalSortKey(1),
          child: FocusTraversalGroup(
            child: ButleryNavigationRail(
              currentIndex: 0,
              items: items,
              onTap: onTap,
            ),
          ),
        ),
        Expanded(
          child: Semantics(
            sortKey: const OrdinalSortKey(0),
            child: FocusTraversalGroup(child: child),
          ),
        ),
      ],
    );
  }

  /// Mobile single-column content layout (original layout, extracted for readability).
  Widget _buildMobileContent(
    BuildContext context,
    RecipeDetailViewModel viewModel,
    Recipe recipe,
    double bottomPadding,
    ColorScheme cs,
  ) {
    return ButleryPageBody(
      width: PageWidth.wide,
      child: RecipeAboutScope(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RecipeDetailSharedWidgets.buildTitleSection(
              context: context,
              recipe: recipe,
              viewModel: viewModel,
              actions: _actions,
              canAddPhoto: _canAddPhoto(recipe),
              publicCopy: widget.publicCopy,
            ),
            const SizedBox(height: AppDimensions.space16),
            // BUT-410: render heirloom scan above recipe content so the
            // "Farmors lapp" leads visually without losing the parsed text.
            if (recipe.heirloom != null) ...[
              HeirloomSection(heirloom: recipe.heirloom!),
              const SizedBox(height: AppDimensions.space16),
            ],
            ...RecipeDetailSharedWidgets.buildBodyBlock(
              context: context,
              recipe: recipe,
              viewModel: viewModel,
              actions: _actions,
              onChanged: () => setState(() {}),
            ),
            // Sharing state, cook snaps and comments belong to the owner's
            // social data, which a public copy never shows.
            if (!widget.publicCopy) ...[
              RecipeDetailSharingStatus(
                recipe: recipe,
                onSharingChanged: () => setState(() {}),
              ),
              const SizedBox(height: AppDimensions.space16),
              _buildCookSnapGallery(recipe),
              const SizedBox(height: AppDimensions.space16),
              RecipeDetailComments(
                key: _commentsKey,
                recipe: recipe,
                initiallyExpanded: widget.scrollToComments,
                onCommentPosted: () => setState(() {}),
              ),
            ],
            SizedBox(height: bottomPadding + AppDimensions.space32),
          ],
        ),
      ),
    );
  }

  Widget _buildCookSnapGallery(Recipe recipe) {
    final currentUserId = ServiceLocator.get<PermissionService>().currentUserId;
    return ChangeNotifierProvider(
      create: (_) => CookSnapViewModel(
        service: ServiceLocator.get<CookSnapService>(),
        recipeId: recipe.id,
        recipeAuthorId: recipe.createdBy.orEmpty(),
        recipeName: recipe.core.title,
      ),
      child: Consumer<CookSnapViewModel>(
        builder: (context, vm, _) {
          return RecipeFoldSection(
            title: context.l10n.cookSnapSectionTitle,
            rowPadding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space16,
            ),
            summary: vm.isLoading || vm.error != null
                ? null
                : vm.snaps.isEmpty
                ? context.l10n.cookSnapEmptyTitle
                : context.l10n.cookSnapFoldSummary(vm.snaps.length),
            child: CookSnapGallery(
              showTitle: false,
              snaps: vm.snaps,
              isLoading: vm.isLoading,
              isUploading: vm.isUploading,
              currentUserId: currentUserId,
              error: vm.error,
              onRetry: vm.retryLoad,
              onAdd: () => _showAddSnapSheet(context, vm, recipe),
              onDelete: (snapId) => _deleteCookSnapWithUndo(snapId, vm),
              onReport: (snap) => ReportContentDialog.show(
                context: context,
                contentType: ContentType.cookSnap,
                contentId: snap.id,
                contentOwnerId: snap.userId,
              ),
            ),
          );
        },
      ),
    );
  }

  // Only the owner edits the recipe, so only the owner is offered the chip
  // that leads to the editor's photo.
  bool _canAddPhoto(Recipe recipe) =>
      !widget.readOnly &&
      recipeMenuRole(
            recipe,
            ServiceLocator.get<PermissionService>().currentUserId,
          ) ==
          RecipeMenuRole.owner;

  Future<void> _showAddSnapSheet(
    BuildContext context,
    CookSnapViewModel vm,
    Recipe recipe,
  ) async {
    final source = await ImagePickerDialogs.showImageSourceDialog(context);
    if (source == null || !mounted) return;

    // BUT-901/BUT-1214: disclose who sees the photo and offer the per-snap
    // override; a private recipe skips the dialog.
    if (!context.mounted) return;
    final choice = await askCookSnapVisibility(context, recipe);
    if (choice == null || !mounted) return;
    final visibility = choice.visibility;

    final outcome = await vm.addSnap(source: source, visibility: visibility);
    if (outcome == CookSnapAddOutcome.queuedOffline && context.mounted) {
      SnackBarUtils.showInfo(context, context.l10n.cookSnapQueuedOffline);
    }
  }

  /// BUT-937: confirm dialog, then a snackbar undo. The snap stays visible
  /// during the window; the delete is committed when the snackbar closes,
  /// also after the page is left, and Ångra cancels it.
  Future<void> _deleteCookSnapWithUndo(
    String snapId,
    CookSnapViewModel vm,
  ) async {
    final confirmed = await CommonDialogActions.showCookSnapDeleteConfirmation(
      context: context,
    );
    if (confirmed != true || !mounted) return;

    SnackBarUtils.showUndoDeferred(
      context,
      context.l10n.cookSnapDeletedUndoMessage,
      onUndo: () {},
      onCommit: () => vm.deleteSnap(snapId),
    );
  }

  Future<void> _printRecipe(Recipe recipe) async {
    await print_service.printRecipeHtml(recipe);
  }

  Future<void> _handleMenuAction(
    BuildContext context,
    _MenuAction action,
    RecipeDetailViewModel viewModel,
    Recipe recipe,
  ) async {
    switch (action) {
      case _MenuAction.edit:
        assert(!widget.readOnly, 'edit must be unreachable in readOnly mode');
        _actions.editRecipe(context);
      // The editor sees from the recipe's owner id that it is someone
      // else's and opens in suggestion mode (RecipeFormViewModel
      // .suggestsChange).
      case _MenuAction.suggestChange:
        assert(
          !widget.readOnly,
          'suggestChange must be unreachable in readOnly mode',
        );
        _actions.editRecipe(context);
      case _MenuAction.fork:
        Navigator.pushNamed(
          context,
          Routes.manualEntry,
          arguments: {
            'initialRecipe':
                (widget.publicCopy ? withoutPublicPhotos(recipe) : recipe)
                    .copyWith(
                      title: context.l10n.recipeDuplicateTitle(recipe.title),
                    ),
            'isTemplate': true,
          },
        );
      case _MenuAction.addToMenu:
        await _actions.addToMenu(context);
      case _MenuAction.generateShoppingList:
        await _actions.generateShoppingListFromRecipe(context);
      case _MenuAction.share:
        await showRecipeShareSheet(
          context,
          onFriends: widget.publicCopy
              ? null
              : () => _actions.showSocialShareDialog(context),
          onExternal: () => _actions.shareRecipe(context),
        );
      case _MenuAction.reTag:
        assert(!widget.readOnly, 'reTag must be unreachable in readOnly mode');
        await _actions.retagRecipe(context);
      case _MenuAction.editTags:
        assert(
          !widget.readOnly,
          'editTags must be unreachable in readOnly mode',
        );
        final overrides = await TagEditorDialog.show(context, recipe);
        if (overrides != null && context.mounted) {
          // BUT-1304: route the persist through the ViewModel (MVVM) instead of
          // hitting UnifiedRecipeService directly from the View. The VM owns the
          // optimistic local update + revert-on-failure.
          final saved = await viewModel.updateRecipeTagOverrides(overrides);
          if (!saved && context.mounted) {
            SnackBarUtils.showFailure(
              context,
              what: context.l10n.commonErrorOccurred,
            );
          }
        }
      case _MenuAction.profileVisibility:
        assert(
          !widget.readOnly,
          'profileVisibility must be unreachable in readOnly mode',
        );
        await changeProfileVisibility(context, viewModel);
      case _MenuAction.delete:
        assert(!widget.readOnly, 'delete must be unreachable in readOnly mode');
        await _actions.deleteRecipe(context);
      case _MenuAction.toggleCollaboration:
        await _actions.toggleCollaboration(context);
      case _MenuAction.source:
        // BUT-1819: the SAME predicate the menu item is gated on. It
        // used to be `isNotEmpty` here, which is weaker — harmless, since a
        // hidden item cannot be dispatched, but it is the version a future
        // editor reads as the rule.
        if (isSafeExternalUrl(recipe.sourceUrl)) {
          _actions.handleSourceUrlClick(context, recipe.sourceUrl!);
        }
      case _MenuAction.viewSourceArtefact:
        final artefact = recipe.core.sourceArtefact;
        if (artefact != null) {
          showSourceArtefactSheet(
            context: context,
            artefact: artefact,
            onReextract: () =>
                _reextractFromSource(context, artefact, viewModel),
          );
        }
      case _MenuAction.printRecipe:
        _printRecipe(recipe);
      case _MenuAction.restoreVersion:
        assert(
          !widget.readOnly,
          'restoreVersion must be unreachable in readOnly mode',
        );
        await RestoreOverwrittenVersion.start(
          context,
          _restorable?.versions ?? const [],
        );
      case _MenuAction.report:
        ReportContentDialog.show(
          context: context,
          contentType: ContentType.recipe,
          contentId: recipe.id,
          contentOwnerId: recipe.createdBy,
        );
    }
  }

  /// BUT-1205: confirm + drive the re-extract. All business logic (strategy
  /// selection, import, copyWith assembly, persistence, id/createdAt/
  /// sourceArtefact preservation) lives in
  /// [RecipeDetailViewModel.reextractFromSource]; the View only gates it behind
  /// a confirmation dialog (it discards manual edits) and maps the returned
  /// outcome to snackbar feedback. The source sheet UI itself lives in
  /// recipe_detail/recipe_source_artefact_sheet.dart.
  Future<void> _reextractFromSource(
    BuildContext context,
    SourceArtefact artefact,
    RecipeDetailViewModel viewModel,
  ) async {
    final confirmed = await CommonDialogActions.showActionConfirmation(
      context: context,
      title: context.l10n.recipeSourceReextractConfirmTitle,
      message: context.l10n.recipeSourceReextractConfirmMessage,
      confirmText: context.l10n.recipeSourceReextractConfirmAction,
      icon: ButleryIcons.refreshCw,
      isDangerous: true,
    );
    if (confirmed != true || !context.mounted) return;

    SnackBarUtils.showInfo(
      context,
      context.l10n.recipeSourceReextractInProgress,
    );

    final outcome = await viewModel.reextractFromSource(artefact);
    if (!context.mounted) return;

    if (outcome == ReextractOutcome.success) {
      SnackBarUtils.showSuccess(
        context,
        context.l10n.recipeSourceReextractSuccess,
      );
    } else {
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.recipeSourceReextractFailed,
      );
    }
  }
}

/// "Helskärm" / "Visa listan" in place of the back arrow on the detail pane's
/// first page.
class _PaneLeadingButton extends StatelessWidget {
  const _PaneLeadingButton({required this.controller});

  final DetailPaneController controller;

  // Chevron and gaps plus the label, which grows with the text scale.
  static double widthFor(BuildContext context) =>
      68 + 68 * MediaQuery.textScalerOf(context).scale(1);

  @override
  Widget build(BuildContext context) {
    final expanded = controller.expanded;
    return MergeSemantics(
      child: Semantics(
        toggled: expanded,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: ButleryTextButton(
            onPressed: () => controller.setExpanded(!expanded),
            icon: expanded ? ButleryIcons.chevronLeft : null,
            label: expanded
                ? context.l10n.detailPaneCollapse
                : context.l10n.detailPaneExpand,
          ),
        ),
      ),
    );
  }
}

/// Banner shown when the recipe owner opens their own recipe in response to a
/// share-request notification. Lets them accept (share) or dismiss inline.
class _ShareRequestBanner extends StatefulWidget {
  const _ShareRequestBanner({
    super.key,
    required this.shareRequest,
    required this.onResolved,
  });

  final SocialRequest shareRequest;
  final VoidCallback onResolved;

  @override
  State<_ShareRequestBanner> createState() => _ShareRequestBannerState();
}

class _ShareRequestBannerState extends State<_ShareRequestBanner> {
  bool _dismissed = false;

  @override
  Widget build(BuildContext context) {
    if (_dismissed) return const SizedBox.shrink();

    final cs = Theme.of(context).colorScheme;
    final name = widget.shareRequest.fromUserName.orEmpty();

    return ColoredBox(
      color: cs.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.space16,
          vertical: AppDimensions.space8,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                context.l10n.recipeShareRequestBanner(name),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            const SizedBox(width: AppDimensions.space8),
            ButleryTextButton(
              onPressed: () => _onShare(name),
              label: context.l10n.recipeShareRequestShareAction(name),
            ),
            ButleryCloseButton(
              onPressed: () {
                setState(() => _dismissed = true);
                widget.onResolved();
              },
              semanticLabel: context.l10n.commonClose,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _onShare(String name) async {
    if (offerAccountIfGuest(context, GuestAccountReason.share)) return;
    final ok = await ServiceLocator.get<RecipeShareRequestModule>()
        .acceptRecipeShareRequest(widget.shareRequest);
    if (!mounted) return;
    if (ok) {
      // Q4-01: a confirmation carries Stäng (content-style-guide.md:97).
      SnackBarUtils.showSuccess(
        context,
        context.l10n.recipeShareRequestShared(name),
      );
      setState(() => _dismissed = true);
      widget.onResolved();
    } else {
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.recipeShareRequestShareFailed(name),
        action: FailureAction.retry(() => _onShare(name)),
      );
    }
  }
}
