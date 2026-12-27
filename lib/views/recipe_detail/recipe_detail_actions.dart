// lib/views/recipe_detail/recipe_detail_actions.dart

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/batch_size.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/widgets/common/input/portion_scaler_logic.dart';
import 'package:butlery/views/recipe_detail/fullscreen_image_viewer.dart';
import 'package:butlery/views/recipe_detail/handlers/recipe_management_handler.dart';
import 'package:butlery/views/recipe_detail/handlers/recipe_social_handler.dart';
import 'package:butlery/views/recipe_detail/handlers/recipe_menu_handler.dart';
import 'package:butlery/views/recipe_detail/handlers/recipe_shopping_handler.dart';
import 'package:butlery/views/recipe_detail/handlers/recipe_tagging_handler.dart';
import 'package:butlery/views/recipe_detail/handlers/recipe_personal_tag_handler.dart';
import 'package:butlery/widgets/guest/guest_account_sheet.dart';
import 'package:butlery/widgets/guest/guest_gate.dart';

/// Recipe detail actions facade
/// **SRP Compliance:** This facade coordinates action handlers and manages view state.
/// Delegates action logic to specialized handlers:
/// - RecipeManagementHandler: CRUD operations
/// - RecipeSocialHandler: Social features
/// - RecipeShoppingHandler: Shopping list generation
class RecipeDetailActions {
  RecipeDetailActions({this.plannedPortions});

  /// How many portions the week cooks of this dish when an evening of
  /// leftovers comes from it (BUT-2540). Stands before the household's size.
  final int? plannedPortions;

  // State variables
  List<String> _scaledIngredients = [];
  bool _isCommentsExpanded = false;
  int _currentPortions = 1;

  // Kept apart from [_currentPortions]: a recipe without portions holds 1
  // there, so the nutrition section keeps showing the whole recipe (R-45).
  BatchSize _batch = BatchSize.one;

  // BUT-1322: scaling-analytics state — set by [initializeScaling], the
  // manual-override event fires once per recipe-open.
  String _recipeId = '';
  bool _manualOverrideLogged = false;

  // BUT-1515: true once the user has scaled by hand this open. The boot-race
  // re-apply ([refreshHouseholdDefault]) must never clobber a manual choice.
  bool _manualOverride = false;

  /// The unscaled lines [_scaledIngredients] was built from.
  List<String> _sourceIngredients = const [];

  /// The recipe's own portion count [_scaledIngredients] was scaled from.
  int? _sourcePortions;

  /// Rescales when the recipe was rewritten while the page is open (an
  /// ingredient swap, rows taken over from the original, or their Ångra).
  /// A stale list would offer the same swap again and apply its ratio twice.
  /// The portion count shown is kept, unless the recipe's own count changed
  /// and the user has not chosen one: the amounts belong to the new count.
  void syncWithRecipe(Recipe recipe) {
    if (recipe.id != _recipeId) return;
    final base = recipe.portions;
    final samePortions = base == _sourcePortions;
    if (samePortions && listEquals(recipe.ingredients, _sourceIngredients)) {
      return;
    }
    _sourceIngredients = List.of(recipe.ingredients);
    _sourcePortions = base;
    final hasBase = base != null && base > 0;
    if (hasBase) _batch = BatchSize.one;
    if (!samePortions && !(_manualOverride && hasBase)) {
      _currentPortions = hasBase ? _resolveDefault() ?? base : base ?? 1;
    }
    if (!hasBase) {
      _scaledIngredients = PortionScalerLogic.scaleEntriesByFactor(
        recipe.structuredIngredients,
        _batch.factor,
        false,
      );
      return;
    }
    _scaledIngredients = base != _currentPortions
        ? PortionScalerLogic.scaleEntries(
            recipe.structuredIngredients,
            base,
            _currentPortions,
            false,
          )
        : List.from(recipe.ingredients);
  }

  // Getters
  List<String> get scaledIngredients => _scaledIngredients;
  bool get isCommentsExpanded => _isCommentsExpanded;
  int get currentPortions => _currentPortions;
  BatchSize get batch => _batch;

  /// [currentPortions] when the user picked them by hand, otherwise null.
  int? get chosenPortions => _manualOverride ? _currentPortions : null;

  /// BUT-1322: initialize portion state with the household-size default
  /// (`householdSize ?? recipe.portions ?? 1`). The recipe's own portions
  /// stay the scaling BASE; when the household default differs, the initial
  /// ingredient list is pre-scaled so the detail view, the cooking-mode
  /// handoff, and add-to-shopping (which reads [currentPortions]) all agree.
  /// householdSize null — or equal to the recipe's portions — reproduces the
  /// pre-BUT-1322 init exactly. The manual scaler stays the explicit override.
  void initializeScaling(Recipe recipe) {
    _recipeId = recipe.id;
    _manualOverrideLogged = false;
    _manualOverride = false;
    _isCommentsExpanded = false;
    _batch = BatchSize.one;
    // Guard (review): only auto-apply the household default when the recipe
    // declares a REAL portion count (> 0). A null/0-portions recipe has no
    // meaningful base — scaling "from 1" would multiply the printed amounts
    // by the household size, and scaling from 0 is a scaler no-op that would
    // desync the header from the amounts and log a bogus analytics event.
    final declared = recipe.portions;
    final base = declared ?? 1;
    final household = (declared != null && declared > 0)
        ? _resolveDefault()
        : null;
    _currentPortions = household ?? base;
    _sourceIngredients = List.of(recipe.ingredients);
    _sourcePortions = declared;
    if (_currentPortions != base) {
      _scaledIngredients = PortionScalerLogic.scaleEntries(
        recipe.structuredIngredients,
        base,
        _currentPortions,
        false,
      );
      _logScalingApplied(
        source: plannedPortions == null
            ? 'household_default'
            : 'planned_portions',
        fromPortions: base,
        toPortions: _currentPortions,
      );
    } else {
      _scaledIngredients = List.from(recipe.ingredients);
    }
  }

  int? _resolveDefault() => plannedPortions ?? _resolveHouseholdDefault();

  /// Household default from the user profile (model enforces range 1–12).
  /// `tryGet` keeps this safe when UserService isn't registered (tests).
  int? _resolveHouseholdDefault() {
    try {
      return ServiceLocator.tryGet<OwnProfileReader>()
          ?.currentUserProfile
          ?.householdSize;
    } catch (_) {
      return null;
    }
  }

  /// BUT-1515: re-resolve and re-apply the household-size default after the
  /// user profile finishes loading. On a cold deep-link into a recipe the
  /// profile can still be null when [initializeScaling] runs (boot race), so
  /// the household default silently falls back to the recipe's own portions.
  /// The view calls this when UserService notifies that the profile loaded.
  /// Returns true when the portion state changed (so the view can rebuild).
  ///
  /// A manual override always wins: once the user has scaled by hand we never
  /// clobber their choice. Idempotent — a no-op once the state already matches
  /// the household default, so repeated UserService notifications (online
  /// status, FCM token, etc.) don't re-scale or re-log.
  bool refreshHouseholdDefault(Recipe recipe) {
    if (_manualOverride || plannedPortions != null) return false;
    if (recipe.id != _recipeId) return false;
    // Mirror the [initializeScaling] guard: a null/0-portions recipe has no
    // meaningful base, so it is never auto-scaled to the household size.
    final declared = recipe.portions;
    if (declared == null || declared <= 0) return false;
    final household = _resolveHouseholdDefault();
    if (household == null || household == _currentPortions) return false;

    _currentPortions = household;
    _sourceIngredients = List.of(recipe.ingredients);
    _sourcePortions = declared;
    _scaledIngredients = PortionScalerLogic.scaleEntries(
      recipe.structuredIngredients,
      declared,
      _currentPortions,
      false,
    );
    _logScalingApplied(
      source: 'household_default',
      fromPortions: declared,
      toPortions: _currentPortions,
    );
    return true;
  }

  /// BUT-1322 (binding monetization condition): scaling telemetry.
  /// Best-effort fire-and-forget — analytics failures never surface here.
  void _logScalingApplied({
    required String source,
    required int fromPortions,
    required int toPortions,
  }) {
    if (_recipeId.isEmpty) return;
    try {
      ServiceLocator.tryGet<AnalyticsService>()
          ?.logPortionScalingApplied(
            recipeId: _recipeId,
            source: source,
            fromPortions: fromPortions,
            toPortions: toPortions,
          )
          .catchError((Object _) {});
    } catch (_) {}
  }

  // ACTION METHODS (Delegating to specialized handlers)

  /// Delete recipe with confirmation dialog
  Future<void> deleteRecipe(BuildContext context) async {
    await RecipeManagementHandler.deleteRecipe(
      context,
      onSuccess: () {},
      popNavigation: () {
        if (context.mounted) {
          Navigator.pop(context);
        }
      },
    );
  }

  /// Share recipe functionality
  Future<void> shareRecipe(BuildContext context, {bool withLink = true}) async {
    if (offerAccountIfGuest(context, GuestAccountReason.share)) return;
    await RecipeManagementHandler.shareRecipe(context, withLink: withLink);
  }

  Future<void> copyRecipeLink(BuildContext context) async {
    if (offerAccountIfGuest(context, GuestAccountReason.share)) return;
    await RecipeManagementHandler.copyRecipeLink(context);
  }

  /// Edit recipe
  Future<void> editRecipe(BuildContext context) async {
    await RecipeManagementHandler.editRecipe(
      context,
      onRecipeUpdated: initializeScaling,
    );
  }

  /// Show social sharing dialog
  Future<void> showSocialShareDialog(BuildContext context) async {
    if (offerAccountIfGuest(context, GuestAccountReason.share)) return;
    await RecipeSocialHandler.showSocialShareDialog(context);
  }

  /// Generate shopping list from recipe
  Future<void> generateShoppingListFromRecipe(BuildContext context) async {
    await RecipeShoppingHandler.generateShoppingListFromRecipe(
      context,
      currentPortions: _currentPortions,
      batchFactor: _batch.factor,
    );
  }

  /// Show add to cart confirmation dialog (FAB action)
  /// UI Redesign: Shows ingredient list before adding to shopping list
  ///
  /// Q4-03: with a known [pantry], only what it does not cover is added,
  /// the same items [countToBuy] counted for the button.
  Future<void> showAddToCartConfirmation(
    BuildContext context, {
    List<PantryItem>? pantry,
  }) async {
    await RecipeShoppingHandler.showAddToCartConfirmation(
      context,
      currentPortions: _currentPortions,
      batchFactor: _batch.factor,
      pantry: pantry,
    );
  }

  /// Q4-03: the count on "Lägg {n} varor i inköpslistan" at the current
  /// portions, or null for "Lägg i inköpslistan".
  int? countToBuy(Recipe recipe, List<PantryItem>? pantry) =>
      RecipeShoppingHandler.countToBuy(
        recipe,
        portions: _currentPortions,
        batchFactor: _batch.factor,
        pantry: pantry,
      );

  /// Q6-09 = C: whether the pantry covers every ingredient at the current
  /// portions, so the recipe says "Allt finns hemma" instead of offering to
  /// add anything.
  bool pantryCoversAll(Recipe recipe, List<PantryItem>? pantry) =>
      RecipeShoppingHandler.coversEverything(
        recipe,
        portions: _currentPortions,
        batchFactor: _batch.factor,
        pantry: pantry,
      );

  /// BUT-999: add the recipe to one or more weekly-menu day/slot targets.
  Future<void> addToMenu(BuildContext context) async {
    await RecipeMenuHandler.addToMenu(context);
  }

  /// Toggle collaborative editing on a recipe
  Future<void> toggleCollaboration(BuildContext context) async {
    await RecipeManagementHandler.toggleCollaboration(context);
  }

  /// Re-tag recipe with new allergen and dietary analysis
  Future<void> retagRecipe(BuildContext context) async {
    await RecipeTaggingHandler.retagRecipe(context);
  }

  /// Quick add/remove personal tags
  Future<void> showPersonalTagSelector(BuildContext context) async {
    await RecipePersonalTagHandler.showQuickTagSelector(context);
  }

  // UI HELPER METHODS

  /// Show fullscreen images
  Future<void> showFullscreenImages(
    BuildContext context,
    List<String> imageUrls, {
    int initialIndex = 0,
  }) async {
    if (!context.mounted || imageUrls.isEmpty) return;

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => FullscreenImageViewer(
          imageUrls: imageUrls,
          initialIndex: initialIndex,
        ),
      ),
    );
  }

  // STATE MANAGEMENT METHODS

  /// Handle portion scaling from the manual scaler (the explicit override).
  void onPortionChanged(int newPortions, List<String> newIngredients) {
    // BUT-1322: a real portion change is an explicit override of the
    // household default — record it once per recipe-open. The unit-conversion
    // toggle re-fires this callback with unchanged portions; skip those.
    if (newPortions != _currentPortions) {
      // BUT-1515: latch the override so a late profile-load re-apply can't
      // overwrite the user's hand-scaled choice.
      _manualOverride = true;
      if (!_manualOverrideLogged) {
        _manualOverrideLogged = true;
        _logScalingApplied(
          source: 'manual_override',
          fromPortions: _currentPortions,
          toPortions: newPortions,
        );
      }
    }
    _currentPortions = newPortions;
    _scaledIngredients = newIngredients;
  }

  void onBatchChanged(BatchSize batch, List<String> newIngredients) {
    _batch = batch;
    _scaledIngredients = newIngredients;
  }

  /// Toggle comments expansion
  void toggleCommentsExpansion() {
    _isCommentsExpanded = !_isCommentsExpanded;
  }

  /// Reset state
  void reset() {
    _scaledIngredients = [];
    _isCommentsExpanded = false;
    _currentPortions = 1;
    _batch = BatchSize.one;
    _manualOverride = false;
  }

  /// Dispose resources
  void dispose() {
    // Resources are cleaned up
  }
}
