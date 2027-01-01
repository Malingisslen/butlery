// lib/views/recipe_detail_view.dart

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/realtime/overwritten_version.dart';
import 'package:butlery/services/realtime/overwritten_version_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:flutter/material.dart';
import 'package:butlery/widgets/menu/calendar/week_dish_follower.dart';
import 'package:butlery/widgets/menu/calendar/week_dish_link.dart';
import 'package:butlery/views/recipe_detail/linked_recipe_parts.dart';
import 'package:butlery/views/recipe_detail/handlers/recipe_adapt_handler.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:flutter/semantics.dart';
import 'package:butlery/views/recipe_detail/recipe_compare_view.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:butlery/core/utils/firebase_url_utils.dart';
import 'package:butlery/core/utils/captured_snackbars.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:provider/provider.dart';
import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/core/router/recipe_detail_route_args.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/views/recipe_detail/cook_snap_visibility.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/recipe_detail/fork_placement.dart';
import 'package:butlery/views/recipe_detail/recipe_guest_lookup.dart';
import 'package:butlery/views/recipe_detail/recipe_menu_role.dart';
import 'package:butlery/views/recipe_detail/recipe_profile_visibility.dart';
import 'package:butlery/views/cooking_mode_view.dart' show CookingModeExit;
import 'package:butlery/views/mina_recept/invited_recipe_actions.dart';
import 'package:butlery/views/recipe_detail/handlers/cooked_finish_flow.dart';
import 'package:butlery/views/recipe_detail/recipe_action_bar.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_actions.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_hero_buttons.dart';
import 'package:butlery/widgets/cookbooks/cookbook_note_banner.dart';
import 'package:butlery/widgets/menu/household_recipe_notice.dart';
import 'package:butlery/widgets/recipe/recipe_image_states.dart';
import 'package:butlery/widgets/recipe/recipe_step_timer.dart';
import 'package:butlery/services/cooking/cooking_step_memory.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/widgets/recipe/recipe_hero_photo_flow.dart';
import 'package:butlery/widgets/recipe/recipe_hero_header.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_comments.dart';
import 'package:butlery/core/utils/common_dialog_actions.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_sharing_status.dart';
import 'package:butlery/views/recipe_detail/recipe_related_recipes_section.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_shared_widgets.dart';
import 'package:butlery/views/recipe_detail/recipe_tag_editing.dart';
import 'package:butlery/widgets/recipe/recipe_about_section.dart';
import 'package:butlery/views/recipe_detail/borrowed_image_frame.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_tablet_content.dart';
import 'package:butlery/core/responsive/breakpoints.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/views/recipe_detail/recipe_share_flow.dart';
import 'package:butlery/widgets/common/layout_components.dart';
import 'package:butlery/widgets/recipe/recipe_waiting_row_host.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/image/image_config.dart';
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
import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/models/social_request.dart';
import 'package:butlery/widgets/recipe/received_copy_flow.dart';
import 'package:butlery/widgets/recipe/save_others_copy.dart';
import 'package:butlery/widgets/recipe/received_copy_message.dart';
import 'package:butlery/services/recipe_print_service.dart' as print_service;
import 'package:butlery/widgets/image/image_picker_dialogs.dart';
import 'package:butlery/core/utils/external_link.dart';
import 'package:butlery/models/realtime/realtime_resource.dart';
import 'package:butlery/models/recipe/cooked_amount.dart';
import 'package:butlery/widgets/realtime/restore_overwritten_version.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/shopping/recipe_pantry_check.dart';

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
  adapt,
  fork,
  addToMenu,
  generateShoppingList,
  share,
  reTag,
  editTags,
  profileVisibility,
  delete,
  toggleCollaboration,
  leave,
  compareWithOriginal,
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

  /// See [RecipeDetailRouteArgs.cookedPortions].
  final int? cookedPortions;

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

  /// See [RecipeDetailRouteArgs.weekDish].
  final WeekDishLink? weekDish;

  /// See [RecipeDetailRouteArgs.guestNeeds].
  final GuestNeeds? guestNeeds;

  /// See [RecipeDetailRouteArgs.receivedCopy].
  final SharedRecipe? receivedCopy;

  /// Non-null for someone else's recipe behind an open link (BUT-681). It is
  /// read, cooked, shopped for and saved; nothing else.
  final OpenRecipeLink? link;

  const RecipeDetailView({
    super.key,
    required this.recipe,
    this.scrollToComments = false,
    this.readOnly = false,
    this.publicCopy = false,
    this.shareRequest,
    this.presentServings,
    this.cookedPortions,
    this.backTo,
    this.cookbookName,
    this.cookbookNote,
    this.householdRecipe = false,
    this.householdOwnerName,
    this.weekVariants,
    this.weekDish,
    this.guestNeeds,
    this.receivedCopy,
    this.link,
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
        cookedPortions: args.cookedPortions,
        cookbookName: args.cookbookName,
        cookbookNote: args.cookbookNote,
        householdRecipe: args.householdRecipe,
        householdOwnerName: args.householdOwnerName,
        weekVariants: args.weekVariants,
        weekDish: args.weekDish is WeekDishLink
            ? args.weekDish! as WeekDishLink
            : null,
        guestNeeds: args.guestNeeds,
        receivedCopy: args.receivedCopy,
      );

  @override
  State<RecipeDetailView> createState() => _RecipeDetailViewState();
}

class _RecipeDetailViewState extends State<RecipeDetailView> {
  late final SocialRecipeViewModel _socialRecipeViewModel;
  late final RecipeAdapt _adapt = RecipeAdapt(
    link: widget.weekDish,
    fromWeek: widget.weekVariants != null,
    presentServings: widget.presentServings,
    publicCopy: _publicCopy,
    fromProfile: widget.publicCopy,
  );

  // The household grant opens only the recipe document, and a received copy
  // not even that, so the owner's social data is hidden as for a public copy.
  bool get _publicCopy =>
      widget.publicCopy ||
      widget.householdRecipe ||
      widget.receivedCopy != null ||
      widget.link != null;

  @override
  void initState() {
    super.initState();
    _socialRecipeViewModel = ServiceLocator.get<SocialRecipeViewModel>();
  }

  @override
  void dispose() {
    _adapt.dispose();
    _socialRecipeViewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<RecipeAdapt?>.value(
          value: widget.link == null ? _adapt : null,
        ),
        ChangeNotifierProvider(
          create: (_) => RecipeDetailViewModel(
            recipe: widget.recipe,
            weekVariants: widget.weekVariants,
            guestNeeds: widget.guestNeeds,
          ),
        ),
        ChangeNotifierProvider<SocialRecipeViewModel>.value(
          value: _socialRecipeViewModel,
        ),
        ChangeNotifierProvider.value(
          value: ServiceLocator.get<UserService>(),
        ),
      ],
      child: WeekDishFollower(
        link: widget.weekDish,
        child: _RecipeDetailViewContent(
          recipe: widget.recipe,
          scrollToComments: widget.scrollToComments,
          readOnly:
              widget.readOnly ||
              widget.publicCopy ||
              widget.receivedCopy != null ||
              widget.link != null,
          publicCopy: _publicCopy,
          fromProfile: widget.publicCopy,
          receivedCopy: widget.receivedCopy,
          link: widget.link,
          shareRequest: widget.shareRequest,
          presentServings: widget.presentServings,
          cookedPortions: widget.cookedPortions,
          backTo: widget.backTo,
          cookbookName: widget.cookbookName,
          cookbookNote: widget.cookbookNote,
          householdRecipe: widget.householdRecipe,
          householdOwnerName: widget.householdOwnerName,
        ),
      ),
    );
  }
}

class _RecipeDetailViewContent extends StatefulWidget {
  final Recipe recipe;
  final bool scrollToComments;
  final bool readOnly;
  final bool publicCopy;

  /// The page shows a profile copy; [publicCopy] is wider than that.
  final bool fromProfile;
  final SocialRequest? shareRequest;

  /// BUT-1613: present count forwarded to cooking mode (see RecipeDetailView).
  final int? presentServings;

  /// See [RecipeDetailRouteArgs.cookedPortions].
  final int? cookedPortions;
  final String? backTo;
  final String? cookbookName;
  final String? cookbookNote;
  final bool householdRecipe;
  final String? householdOwnerName;
  final SharedRecipe? receivedCopy;
  final OpenRecipeLink? link;

  const _RecipeDetailViewContent({
    required this.recipe,
    this.scrollToComments = false,
    this.readOnly = false,
    this.publicCopy = false,
    this.fromProfile = false,
    this.shareRequest,
    this.presentServings,
    this.cookedPortions,
    this.backTo,
    this.cookbookName,
    this.cookbookNote,
    this.householdRecipe = false,
    this.householdOwnerName,
    this.receivedCopy,
    this.link,
  });

  @override
  State<_RecipeDetailViewContent> createState() =>
      _RecipeDetailViewContentState();
}

class _RecipeDetailViewContentState extends State<_RecipeDetailViewContent>
    with RecipeGuestLookup {
  late RecipeDetailActions _actions;
  StepTimerService? _timerService;
  UserService? _userService;

  // Only watch versions while the overflow sheet can show them.
  List<OverwrittenVersion> _versions = const [];
  StreamSubscription<bool>? _sentInvitations;
  bool _hasInvitations = false;
  bool _showSnaps = false;

  bool _hasAudience(Recipe recipe) {
    final social = recipe.socialData;
    final owner = recipe.ownerUid;
    return !recipe.isPersonal ||
        recipe.isPublic ||
        recipe.showOnProfile ||
        recipe.invitation != null ||
        widget.shareRequest != null ||
        _hasInvitations ||
        (owner != null &&
            owner != ServiceLocator.get<PermissionService>().currentUserId) ||
        (social?.allowGuestViewing ?? false) ||
        (social?.categoryIds?.isNotEmpty ?? false) ||
        (social?.memberPermissions?.keys.any((id) => id != owner) ?? false);
  }

  Stream<List<ButleryMenuChoice<_MenuAction>>> _menuVersions(
    List<ButleryMenuChoice<_MenuAction>> choices,
  ) async* {
    final service = ServiceLocator.tryGet<OverwrittenVersionService>();
    if (service == null) return;
    try {
      await for (final versions in service.watch(
        entity: ConflictEntity.recipeOwn,
        resourceId: widget.recipe.id,
      )) {
        if (!mounted) return;
        _versions = OverwrittenVersionService.stillKept(versions);
        final rows = List.of(choices);
        if (_versions.isNotEmpty) {
          final beforeReport = rows.indexWhere(
            (row) => row.value == _MenuAction.report,
          );
          rows.insert(
            beforeReport < 0 ? rows.length : beforeReport,
            ButleryMenuChoice(
              itemKey: const ValueKey('test-recipe-detail-restore-version'),
              value: _MenuAction.restoreVersion,
              icon: ButleryIcons.history,
              label: context.l10n.overwrittenRestoreAction,
            ),
          );
        }
        yield rows;
      }
    } catch (error) {
      AppLogger.error('Could not read kept versions', error);
    }
  }

  // Q4-03: the pantry the add-to-shopping-list button counts against.
  late final RecipePantryWatcher _pantry;

  bool _savingCopy = false;
  bool _waitingToCook = false;
  bool _linkPhotoFailed = false;

  /// The link's photo while it can be shown.
  String? get _linkPhoto => _linkPhotoFailed ? null : widget.link?.photoUrl;

  /// Someone else's recipe the user holds no copy of: nothing about their own
  /// food or the recipe's completeness is asked.
  bool get _unsaved => widget.receivedCopy != null || widget.link != null;

  // A dish's category is the app's default where a link names none.
  String _category(Recipe recipe) =>
      widget.link == null ? recipe.mealType.trim() : '';

  // Where the waiting sheet scrolls to for the comments.
  final _commentsKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _timerService = ServiceLocator.tryGet<StepTimerService>();
    _actions = RecipeDetailActions(plannedPortions: widget.cookedPortions);
    _pantry = RecipePantryWatcher(
      pantryService: ServiceLocator.tryGet<PantryService>(),
      userId: ServiceLocator.tryGet<AuthRepository>()?.currentUserId,
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
    // The session already shares this feed across recipes. Invitations can
    // grant access without changing the owner document's personal type.
    if (!widget.publicCopy &&
        widget.recipe.invitation == null &&
        recipeInvitationsOn()) {
      _sentInvitations = ServiceLocator.tryGet<UnifiedRecipeService>()
          ?.watchSentInvitations(widget.recipe.id)
          .map((sent) => !sent.isEmpty)
          .distinct()
          .listen(
            (hasInvitations) {
              if (mounted && _hasInvitations != hasInvitations) {
                setState(() => _hasInvitations = hasInvitations);
              }
            },
            onError: (Object error) {
              AppLogger.warning('Could not read sent invitations: $error');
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

    // LA-08: a step left on before the app was closed arrives from the device.
    CookingStepMemory.load(widget.recipe.id).then((_) {
      if (mounted) setState(() {});
    });
    _findGuests();
  }

  bool _offersResume(Recipe recipe) {
    final step = CookingStepMemory.recall(recipe.id);
    return step > 0 && step < recipe.instructions.length;
  }

  /// Any recipe may stand on a party. A page opened from the week has been
  /// told, and someone else's open link gets an id of its own each time it is
  /// read, which no week can hold.
  void _findGuests() {
    if (widget.link != null) return;
    if (recipeAdaptOf(context)?.fromWeek ?? false) return;
    findGuests(context.read());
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
    unawaited(_sentInvitations?.cancel());
    _pantry.dispose();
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
        // Before anything below reads the portion count.
        _actions.syncWithRecipe(recipe);
        // Someone else's recipe the user is invited to (BUT-2660): it is read,
        // cooked and left, and only what the user keeps for themselves is
        // written.
        final invited = recipe.invitation != null;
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
        final addToListLabel = _addToListLabel(
          context,
          viewModel.recipeToBuy(_actions.currentPortions),
        );
        final allAtHome = _actions.pantryCoversAll(
          viewModel.recipeToBuy(_actions.currentPortions),
          _pantry.pantry,
        );
        Future<void> startCooking() async {
          // Cooking mode is always full screen, so inside the detail pane it
          // goes on the root navigator and returns to the same pane state.
          // A web or screen-reader tap sends no pointer, so the pane's default
          // page is kept here, or a new default would replace it mid-cook.
          DetailPaneScope.maybeOf(context)?.keep();
          if (findingGuests case final finding?) {
            if (_waitingToCook) return;
            _waitingToCook = true;
            await finding.whenComplete(() => _waitingToCook = false);
            if (!context.mounted) return;
          }
          // The week may change the page's choices while cooking.
          final cookedWith = viewModel.weekVariants;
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
                  'weekVariants': ?cookedWith,
                  'guestNeeds': ?viewModel.guestNeeds,
                  'presentServings':
                      ?widget.cookedPortions ?? widget.presentServings,
                  'chosenPortions': ?_actions.chosenPortions,
                  'batch': _actions.batch,
                  'copyInsteadOfEdit': widget.readOnly || isOthersRecipe,
                },
              );
          if (!context.mounted) return;
          // The step cooking mode left on, or none after Klart.
          setState(() {});
          if (_offersResume(viewModel.recipe)) _findGuests();
          switch (exit) {
            // "Klart": who ate, record the cook, pantry, then a snackbar with
            // Ångra. The per-day debounce stays in the flow. A dish in the
            // household's week is a cook like any other, whoever owns it.
            case final CookedAmount cooked:
              if (!widget.publicCopy || widget.householdRecipe) {
                await CookedFinishFlow.run(
                  context,
                  viewModel,
                  cooked,
                  cookedWith: cookedWith ?? const [],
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
            // A recipe without steps: "Skriv stegen" opens the editor, on an
            // unsaved copy when the recipe is not the user's to edit.
            case CookingModeExit.editRecipe:
              if (_unsaved) {
                await _handleMenuAction(
                  context,
                  _MenuAction.fork,
                  viewModel,
                  recipe,
                );
              } else if (widget.readOnly || isOthersRecipe) {
                _openCopyInEditor(context, recipe);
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

        // Outside a week the swaps are for this cooking only (BUT-2488).
        Future<void> cookOnce(List<EntryVariant> variants) async {
          final before = viewModel.weekVariants;
          viewModel.showWeekVariants(variants);
          try {
            await startCooking();
          } finally {
            // The dish may have changed on the week meanwhile; that stays.
            if (identical(viewModel.weekVariants, variants)) {
              viewModel.showWeekVariants(before);
            }
          }
        }

        // Only a step that still exists in the recipe is offered.
        final resumeIndex = CookingStepMemory.recall(recipe.id);
        final resumeValid = _offersResume(recipe);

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
                onSaveCopy: () => _handleMenuAction(
                  context,
                  _MenuAction.fork,
                  viewModel,
                  recipe,
                ),
                // Cooking mode reopens on the remembered step by itself.
                resumeStep: resumeValid ? resumeIndex + 1 : null,
                resumeTotal: recipe.instructions.length,
                onResume: startCooking,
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
                  // App bar with recipe title and actions
                  // BUT-706: a SliverAppBar, because the hero image collapses
                  // into the bar. One bar on both platforms (B-45).
                  SliverAppBar(
                    expandedHeight: recipeHeroHeight(
                      context,
                      title: recipe.title,
                      category: _category(recipe),
                      hasPhoto:
                          recipe.imageUrls.isNotEmpty || _linkPhoto != null,
                      hasCamera: _canAddPhoto(recipe),
                    ),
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
                              icon: ButleryIcons.arrowLeft,
                              onPressed: () => Navigator.pop(context),
                              tooltip: widget.backTo == null
                                  ? context.l10n.accessibilityBackButton
                                  : context.l10n.commonBackTo(widget.backTo!),
                            ),
                          ),
                    title: RecipeCollapsedTitle(title: recipe.title),
                    flexibleSpace: RecipeHeroHeader(
                      title: recipe.title,
                      category: _category(recipe),
                      photo: _linkPhoto != null
                          ? LinkedRecipePhoto(
                              url: _linkPhoto!,
                              onFailed: () {
                                if (mounted) {
                                  setState(() => _linkPhotoFailed = true);
                                }
                              },
                            )
                          : recipe.imageUrls.isEmpty
                          ? null
                          : Hero(
                              tag: ImageConfig.recipeHeroTag(recipe.id),
                              child: BorrowedImageFrame(
                                imageUrl: recipe.imageUrls.first,
                                sourceUrl: recipe.sourceUrl,
                                child: Semantics(
                                  label: context.l10n.a11yRecipeImageFullscreen,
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
                                      cacheKey: FirebaseUrlUtils.stableCacheKey(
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
                                      placeholder: (context, url) => ColoredBox(
                                        color: cs.surfaceContainerHighest,
                                      ),
                                      errorWidget: (context, url, error) =>
                                          const RecipeImageFailedPlate(),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                      camera: _canAddPhoto(recipe)
                          ? RecipeHeroButton(
                              icon: ButleryIcons.camera,
                              tooltip: context.l10n.recipeAddPhoto,
                              onPressed: () => RecipeHeroPhotoFlow.run(context),
                            )
                          : null,
                    ),
                    // UI Redesign: Hero action buttons with cream background.
                    // BUT-2194: 4 dp above and below in the 56 dp bar leaves each
                    // button its full 48 dp tap target.
                    actions: [
                      // Someone else's recipe: a dark "Spara" where the
                      // heart sits (a copy is what you can favourite).
                      // An invited one has the heart: it is already in
                      // the user's library.
                      if (isOthersRecipe && !invited)
                        Padding(
                          padding: AppDimensions.paddingVertical4,
                          // The bar's height is fixed, so the label stops
                          // growing before the button is taller than the bar.
                          child: MediaQuery.withClampedTextScaling(
                            maxScaleFactor: 1.3,
                            child: Semantics(
                              identifier: 'btn-save-copy',
                              button: true,
                              child: FormButton(
                                key: const ValueKey(
                                  'test-recipe-detail-save-copy',
                                ),
                                label: context.l10n.commonSave,
                                busy: _savingCopy,
                                semanticLabel:
                                    context.l10n.recipeSaveToMyKitchen,
                                minimumSize: const Size(
                                  0,
                                  AppDimensions.buttonVisualHeight,
                                ),
                                onPressed: () => _handleMenuAction(
                                  context,
                                  _MenuAction.fork,
                                  viewModel,
                                  recipe,
                                ),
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
                          icon: ButleryIcons.moreVertical,
                          watchChoices:
                              widget.readOnly ||
                                  widget.publicCopy ||
                                  invited ||
                                  !ownsMenu
                              ? null
                              : _menuVersions,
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
                            // A received copy is saved first, as for the week.
                            if (!_unsaved &&
                                (recipeAdaptOf(context)?.canAdapt ?? false))
                              ButleryMenuChoice(
                                itemKey: const ValueKey(
                                  'test-recipe-detail-adapt',
                                ),
                                value: _MenuAction.adapt,
                                icon: ButleryIcons.swapHorizontal,
                                label: context.l10n.adaptRecipeMenu,
                              ),
                            // Owned/local recipes keep "Create copy" here as a
                            // secondary action; shared recipes promote it to the
                            // app-bar instead (BUT-972).
                            if (invited ||
                                showForkInOverflow(
                                  recipe.createdBy,
                                  ServiceLocator.get<PermissionService>()
                                      .currentUserId,
                                ))
                              ButleryMenuChoice(
                                value: _MenuAction.fork,
                                featured: invited,
                                icon: ButleryIcons.copy,
                                label: context.l10n.recipeCreateCopy,
                              ),
                            // BUT-999: add to weekly menu — opens the
                            // multi-select day/slot picker.
                            // A received copy must be saved first: a week
                            // would point at a recipe the user cannot open.
                            if (!_unsaved)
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
                            if (!invited && widget.link == null)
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
                            // Collaboration toggle (owner only). With
                            // invitations on it can only be turned off.
                            if (!widget.publicCopy &&
                                (recipe.isCollaborative ||
                                    !recipeInvitationsOn()) &&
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
                            // "Från {site}" on the page is the way in; only a
                            // recipe without that line needs a menu row.
                            if (!RecipeDetailSharedWidgets.hasSourceLink(
                                  recipe,
                                ) &&
                                (recipe.core.sourceArtefact != null ||
                                    (ownsMenu &&
                                        isSafeExternalUrl(recipe.sourceUrl))))
                              ButleryMenuChoice(
                                value: _MenuAction.compareWithOriginal,
                                icon: ButleryIcons.file,
                                label: context.l10n.recipeCompareMenu,
                              ),
                            if (kIsWeb)
                              ButleryMenuChoice(
                                value: _MenuAction.printRecipe,
                                icon: ButleryIcons.file,
                                label: context.l10n.recipePrint,
                              ),
                            ButleryMenuChoice(
                              value: _MenuAction.report,
                              icon: ButleryIcons.flag,
                              iconColor: Theme.of(context).colorScheme.error,
                              label: widget.link == null
                                  ? context.l10n.reportContent
                                  : context.l10n.linkedRecipeReport,
                            ),
                            if (invited)
                              ButleryMenuChoice(
                                itemKey: const ValueKey(
                                  'test-recipe-detail-leave',
                                ),
                                value: _MenuAction.leave,
                                icon: ButleryIcons.logOut,
                                label: context.l10n.recipeLeave,
                                subtitle: context.l10n.recipeLeaveSubtitle,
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
                          ],
                          onSelected: (action) => _handleMenuAction(
                            context,
                            action,
                            viewModel,
                            recipe,
                            cookOnce: cookOnce,
                          ),
                        ),
                      ),
                    ],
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

                  if (widget.receivedCopy?.shareMessage case final message?
                      when message.trim().isNotEmpty)
                    SliverToBoxAdapter(
                      child: ReceivedCopyMessage(message: message.trim()),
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
                            canManageTags: ownsMenu,
                          )
                        : ButleryPageBody(
                            width: PageWidth.wide,
                            child: RecipeDetailTabletContent(
                              recipe: recipe,
                              viewModel: viewModel,
                              scrollToComments: widget.scrollToComments,
                              actions: _actions,
                              onCompare: () => _compareWithOriginal(recipe),
                              canAddPhoto: _canAddPhoto(recipe),
                              commentsKey: _commentsKey,
                              waitingRow: _buildWaitingRow(recipe),
                              cookSnaps: _buildCookSnapGallery(recipe),
                              publicCopy: widget.publicCopy,
                              receivedCopy: _unsaved,
                              canManageTags: ownsMenu,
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
    ColorScheme cs, {
    required bool canManageTags,
  }) {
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
              onCompare: () => _compareWithOriginal(recipe),
              canAddPhoto: _canAddPhoto(recipe),
              publicCopy: widget.publicCopy,
              receivedCopy: _unsaved,
              waitingRow: _buildWaitingRow(recipe),
            ),
            // The tabs carry air of their own above their words, so they sit
            // close under the head unless something else comes first.
            SizedBox(
              height:
                  recipe.heirloom == null &&
                      !RecipeDetailSharedWidgets.showsCompletenessBanner(
                        recipe,
                        receivedCopy: _unsaved,
                      )
                  ? AppDimensions.space4
                  : AppDimensions.space16,
            ),
            // BUT-410: render heirloom scan above recipe content so the
            // "Farmors lapp" leads visually without losing the parsed text.
            if (recipe.heirloom != null) ...[
              HeirloomSection(heirloom: recipe.heirloom!),
              const SizedBox(height: AppDimensions.space16),
            ],
            ...RecipeDetailSharedWidgets.buildBodyBlock(
              context: context,
              publicCopy: widget.publicCopy,
              receivedCopy: _unsaved,
              canManageTags: canManageTags,
              recipe: recipe,
              viewModel: viewModel,
              actions: _actions,
              onChanged: () => setState(() {}),
            ),
            // Sharing state, cook snaps and comments belong to the owner's
            // social data, which a public copy never shows.
            // Comments, sharing and others' photos would show who else is
            // invited (R-72).
            if (!widget.publicCopy && recipe.invitation == null) ...[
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
                loadPreview: _hasAudience(recipe),
                onCommentPosted: () => setState(() {}),
              ),
            ],
            UsedInSection(usedIn: viewModel.usedInRecipes),
            // Last on the page and never folded (Malin 2026-12-20).
            RelatedRecipesSection(related: viewModel.relatedRecipes),
            SizedBox(height: bottomPadding + AppDimensions.space32),
          ],
        ),
      ),
    );
  }

  /// The one notice row under the facts: a version conflict, and for the
  /// owner the suggestions, the share request and new comments. A public copy
  /// is someone else's data, so nothing about it is watched. On a recipe the
  /// user is invited to it holds their own suggestion.
  Widget? _buildWaitingRow(Recipe recipe) {
    if (widget.publicCopy) return null;
    final me = ServiceLocator.get<PermissionService>().currentUserId;
    final social = _hasAudience(recipe);
    return RecipeWaitingRowHost(
      key: ValueKey((recipe.id, social)),
      watchSuggestions: social,
      recipeId: recipe.id,
      commentsKey: _commentsKey,
      isOwner: recipe.ownerUid != null && recipe.ownerUid == me,
      shareRequest: recipe.createdBy == me ? widget.shareRequest : null,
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
      child: Builder(
        builder: (context) {
          final vm = _showSnaps || _hasAudience(recipe)
              ? context.watch<CookSnapViewModel>()
              : null;
          return RecipeFoldSection(
            title: context.l10n.cookSnapSectionTitle,
            rowPadding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space16,
            ),
            onToggle: (open) {
              if (open && !_showSnaps) setState(() => _showSnaps = true);
            },
            summary: vm == null || vm.isLoading || vm.error != null
                ? null
                : vm.snaps.isEmpty
                ? context.l10n.cookSnapEmptyTitle
                : context.l10n.cookSnapFoldSummary(vm.snaps.length),
            child: vm == null
                ? const SizedBox.shrink()
                : CookSnapGallery(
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

  // Only the owner edits the recipe, so only the owner is offered the camera.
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

  Recipe _copySource(Recipe recipe) =>
      widget.publicCopy ? withoutPublicPhotos(recipe) : recipe;

  void _openCopyInEditor(BuildContext context, Recipe recipe) {
    Navigator.pushNamed(
      context,
      Routes.manualEntry,
      arguments: {
        'initialRecipe': _copySource(
          recipe,
        ).copyWith(title: context.l10n.recipeDuplicateTitle(recipe.title)),
        'isTemplate': true,
      },
    );
  }

  Future<void> _handleMenuAction(
    BuildContext context,
    _MenuAction action,
    RecipeDetailViewModel viewModel,
    Recipe recipe, {
    Future<void> Function(List<EntryVariant> variants)? cookOnce,
  }) async {
    switch (action) {
      case _MenuAction.adapt:
        await recipeAdaptOf(
          context,
        )?.open(context, viewModel, cookOnce: cookOnce!);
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
      case _MenuAction.fork when widget.receivedCopy != null:
        if (_savingCopy) return;
        setState(() => _savingCopy = true);
        await saveReceivedCopy(context, widget.receivedCopy!);
        if (mounted) setState(() => _savingCopy = false);
      case _MenuAction.fork
          when showForkInAppBar(
            recipe.createdBy,
            ServiceLocator.get<PermissionService>().currentUserId,
          ):
        if (_savingCopy) return;
        setState(() => _savingCopy = true);
        await saveOthersRecipeCopy(
          context,
          _copySource(recipe),
          fromProfile: widget.fromProfile,
        );
        if (mounted) setState(() => _savingCopy = false);
      // Duplicating one's own recipe.
      case _MenuAction.fork:
        _openCopyInEditor(context, recipe);
      case _MenuAction.addToMenu:
        await _actions.addToMenu(context);
      case _MenuAction.generateShoppingList:
        await _actions.generateShoppingListFromRecipe(context);
      case _MenuAction.share:
        await openRecipeShare(
          context,
          recipe: viewModel.recipe,
          actions: _actions,
          publicCopy: widget.publicCopy,
        );
      case _MenuAction.reTag:
        assert(!widget.readOnly, 'reTag must be unreachable in readOnly mode');
        await _actions.retagRecipe(context);
      case _MenuAction.editTags:
        assert(
          !widget.readOnly,
          'editTags must be unreachable in readOnly mode',
        );
        await manageRecipeTags(context, viewModel);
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
      case _MenuAction.leave:
        final left = await confirmAndLeaveRecipes(context, [recipe]);
        if (left && context.mounted) Navigator.of(context).maybePop();
      case _MenuAction.compareWithOriginal:
        await _compareWithOriginal(viewModel.recipe);
      case _MenuAction.printRecipe:
        _printRecipe(recipe);
      case _MenuAction.restoreVersion:
        assert(
          !widget.readOnly,
          'restoreVersion must be unreachable in readOnly mode',
        );
        await RestoreOverwrittenVersion.start(
          context,
          OverwrittenVersionService.stillKept(_versions),
        );
      case _MenuAction.report when widget.link != null:
        await reportLinkedRecipe(context, widget.link!.code);
      case _MenuAction.report:
        ReportContentDialog.show(
          context: context,
          contentType: ContentType.recipe,
          contentId: recipe.id,
          contentOwnerId: recipe.createdBy,
        );
    }
  }

  /// The recipe beside its original. Rows taken over from it are saved there;
  /// the way back is offered here, where the result is seen.
  Future<void> _compareWithOriginal(Recipe recipe) async {
    final undo = await RecipeCompareView.open(
      context,
      recipe: recipe,
      canEdit:
          !widget.readOnly &&
          recipeMenuRole(
                recipe,
                ServiceLocator.get<PermissionService>().currentUserId,
              ) ==
              RecipeMenuRole.owner,
    );
    if (undo == null || !mounted) return;
    final snackBars = CapturedSnackBars.capture(context);
    final what = context.l10n.recipeDiffUndoFailed;
    final preserved = context.l10n.recipeDiffUndoPreserved;
    SnackBarUtils.showUndo(
      context,
      context.l10n.recipeDiffSaved,
      onUndo: () async {
        if (!await undo()) {
          snackBars.showFailure(what: what, preserved: preserved);
        }
      },
    );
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
