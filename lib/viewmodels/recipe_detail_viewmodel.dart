/// Comprehensive recipe detail ViewModel providing advanced recipe interaction and management for Flutter applications.
/// This module implements sophisticated recipe detail management following Single Responsibility Principle,
/// handling all aspects of individual recipe presentation including detailed display coordination, recipe interactions,
/// analytics tracking, and comprehensive state management. It provides complete recipe detail infrastructure while
/// maintaining clean separation from UI rendering, data persistence, and business logic implementation.
/// **Single Responsibility Focus:**
/// This module exclusively handles recipe detail presentation layer concerns:
/// - **Recipe Display Intelligence**: Comprehensive recipe detail coordination with multi-image support and dynamic UI state
/// - **Recipe Interaction Management**: Advanced recipe operations including cooking tracking, rating management, and user engagement
/// - **Analytics Integration**: Sophisticated analytics tracking for recipe interactions, cooking events, and user behavior
/// - **State Synchronization**: Reactive state management with service integration and real-time recipe update coordination
/// - **UI Convenience Accessors**: Comprehensive convenience getters for complex UI display logic and conditional rendering
/// **What This Module Does NOT Handle:**
/// - Recipe data persistence and storage (handled by UnifiedRecipeService and data repositories)
/// - UI rendering and widget creation (handled by RecipeDetailView and recipe detail UI components)
/// - Recipe business logic and validation (handled by recipe service layer and business logic)
/// - Analytics implementation and data processing (handled by AnalyticsService for focused analytics responsibility)
/// **Recipe Detail ViewModel Features:**
/// - **Multi-Image Support**: Advanced image management with multiple image display and gallery coordination
/// - **Cooking Interaction**: Comprehensive cooking tracking with timestamp management and analytics integration
/// - **Real-time Synchronization**: Intelligent recipe state updates with service coordination and change detection
/// - **Analytics Intelligence**: Detailed user interaction tracking with cooking events and engagement metrics
/// - **Swedish Localization**: Complete Swedish language support for display formatting and user interface
/// **Usage Examples:**
/// ```dart
/// // Initialize recipe detail ViewModel with recipe data
/// final recipeDetailViewModel = RecipeDetailViewModel(
///   recipe: selectedRecipe,
///   recipeService: unifiedRecipeService,
///   analyticsService: analyticsService,
/// );
/// // Recipe interaction operations
/// final cookingMarked = await recipeDetailViewModel.markAsCooked();
/// if (cookingMarked) {
///   // Show cooking success feedback
/// }
/// // Recipe management operations
/// final deleted = await recipeDetailViewModel.deleteRecipe();
/// if (deleted) {
///   // Navigate back to recipe list
/// }
/// // UI display convenience accessors
/// if (recipeDetailViewModel.hasMultipleImages) {
///   // Show image gallery UI
/// }
/// final portions = recipeDetailViewModel.portionsDisplay; // "4" or "–"
/// final cookingTime = recipeDetailViewModel.timeDisplay; // "30" or "–"
/// final rating = recipeDetailViewModel.ratingDisplay; // "4.5" or "–"
/// // State monitoring for UI updates
/// if (recipeDetailViewModel.isDeleting) {
///   // Show deletion progress
/// }
/// // Reactive recipe updates
/// final currentRecipe = recipeDetailViewModel.recipe; // Always current version
/// ```

// lib/viewmodels/recipe_detail_viewmodel.dart

import 'package:clock/clock.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'dart:async';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/tagging/allergen_confirmation_service.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/analytics/user_property_bootstrap.dart';
import 'package:butlery/services/in_app_review_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/viewmodels/recipe_detail/cook_record_manager.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/repositories/interfaces/cook_event_repository.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:butlery/core/l10n/app_locale.dart';

/// BUT-1205: result of [RecipeDetailViewModel.reextractFromSource] — the View
/// maps this to a success/error snackbar without knowing the import internals.
enum ReextractOutcome { success, failure }

/// Comprehensive recipe detail ViewModel providing advanced recipe interaction and management for Flutter applications.
/// Serves as the presentation layer coordinator for individual recipe operations, providing detailed display coordination,
/// recipe interactions, analytics tracking, and real-time state management while maintaining clean MVVM architecture
/// separation between recipe detail business logic and UI presentation concerns.
class RecipeDetailViewModel extends BaseViewModel {
  StreamSubscription? _recipeServiceSubscription;
  final UnifiedRecipeService _recipeService;
  final AnalyticsService _analyticsService;
  final RecipeCookingService _cookingService;
  late final CookRecordManager _cookRecord = CookRecordManager(_cookingService);

  /// BUT-838: real cook-event counts for lifecycle classification. Nullable
  /// because ServiceLocator may not have it in degraded modes (tests,
  /// cold-start race) — the post-cook analytics path degrades gracefully.
  final CookEventRepository? _cookEventRepository;

  /// BUT-2279: re-extraction goes through the import pipeline's one way in,
  /// so it takes the import quota and records an import event. Looked up only
  /// when re-extracting, so building the screen needs no [ImportManager].
  final ImportManager? _injectedImportManager;

  /// Current recipe data with real-time synchronization and state coordination.
  Recipe _recipe;

  /// Deletion operation state for UI progress indication and interaction control.
  bool _isDeleting = false;

  /// The chosen alternatives of the week's dish the recipe was opened from;
  /// see `RecipeDetailRouteArgs.weekVariants`.
  final List<EntryVariant>? weekVariants;

  /// Initializes recipe detail ViewModel with comprehensive service integration and reactive state coordination.
  /// [recipe] Recipe instance for detailed display and interaction management
  /// [recipeService] Optional UnifiedRecipeService instance for dependency injection
  /// [analyticsService] Optional AnalyticsService instance for dependency injection
  /// Establishes service layer integration with reactive state coordination, enabling
  /// comprehensive recipe detail management with automatic synchronization and analytics tracking
  /// for optimal user experience and interaction monitoring.
  RecipeDetailViewModel({
    required Recipe recipe,
    UnifiedRecipeService? recipeService,
    AnalyticsService? analyticsService,
    RecipeCookingService? cookingService,
    CookEventRepository? cookEventRepository,
    ImportManager? importManager,
    bool logView = true,
    this.weekVariants,
  }) : _recipe = recipe,
       _recipeService =
           recipeService ?? ServiceLocator.get<UnifiedRecipeService>(),
       _analyticsService =
           analyticsService ?? ServiceLocator.get<AnalyticsService>(),
       _cookingService =
           cookingService ?? ServiceLocator.get<RecipeCookingService>(),
       _cookEventRepository =
           cookEventRepository ?? ServiceLocator.tryGet<CookEventRepository>(),
       _injectedImportManager = importManager {
    _recipeServiceSubscription = _recipeService.stateStream.listen(
      (_) => _onRecipeServiceUpdate(),
    );
    CorrectionTrust.changes.addListener(notifyListeners);
    if (recipe.isMenuDish) unawaited(_openOwnRecipeOf(recipe));

    if (logView) {
      _analyticsService.recipe.logRecipeViewed(
        recipeId: recipe.id,
        recipeType: recipe.type.name,
        source: 'detail',
      );
    }
  }

  /// BUT-2654: a menu's dish lacks the owner's rating, tags and note, so the
  /// owner's page shows the recipe itself. A dish whose recipe is gone stays a
  /// dish, which is never saved.
  Future<void> _openOwnRecipeOf(Recipe dish) async {
    final uid = _recipeService.currentUserId;
    if (uid == null || dish.ownerUid != uid) return;
    final loaded = _recipeService.getRecipeById(dish.id);
    if (loaded != null) {
      _recipe = loaded;
      return;
    }
    try {
      final read = await _recipeService.fetchFriendRecipe(
        ownerId: uid,
        recipeId: dish.id,
      );
      if (read == null || isDisposed || !_recipe.isMenuDish) return;
      _recipe = read;
      notifyListeners();
    } catch (e) {
      AppLogger.warning('Own recipe of a menu dish not read: ${e.runtimeType}');
    }
  }

  /// Performs comprehensive ViewModel disposal with service listener cleanup and memory management.
  /// Removes UnifiedRecipeService listener connections and performs complete resource cleanup
  /// to prevent memory leaks and ensure proper ViewModel lifecycle management
  /// in dynamic recipe detail scenarios with ViewModel creation and disposal.
  @override
  void notifyListeners() {
    if (!isDisposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _recipeServiceSubscription?.cancel();
    CorrectionTrust.changes.removeListener(notifyListeners);
    super.dispose();
  }

  /// Handles reactive updates from recipe service changes with intelligent state synchronization.
  /// Provides seamless state synchronization between UnifiedRecipeService and ViewModel ensuring
  /// recipe data changes are immediately reflected with change detection and automatic UI updates
  /// for consistent user experience and real-time recipe status coordination.
  void _onRecipeServiceUpdate() {
    // Update our recipe if it has changed in service
    final updatedRecipe = _recipeNow();
    if (updatedRecipe != null && _hasChanged(updatedRecipe)) {
      _recipe = updatedRecipe;
      notifyListeners();
    }
  }

  /// The recipe on the page as it is now. An invited one follows its owner, and
  /// the one kept from it takes its place when the invitation ends. Anyone
  /// else's recipe must not: a kept recipe answers for the original's id too,
  /// and would replace the original on the page.
  Recipe? _recipeNow() => _recipe.invitation == null
      ? _recipeService.getRecipeById(_recipe.id)
      : _recipeService.libraryRecipeById(_recipe.id);

  /// What the user keeps for themselves on an invited recipe does not move the
  /// owner's `updatedAt`, but every change to the copy is a new object.
  bool _hasChanged(Recipe now) => _recipe.invitation == null
      ? now.updatedAt != _recipe.updatedAt
      : !identical(now, _recipe);

  /// Current recipe data with real-time synchronization and comprehensive detail access.
  /// Provides access to current recipe state with automatic synchronization from service updates
  /// ensuring UI components always display the most current recipe information.
  Recipe get recipe => _recipe;

  /// Exposes recipe service for sub-widgets that need social operations (e.g. rating checks).
  UnifiedRecipeService get recipeService => _recipeService;

  /// BUT-1057: recipes this one links to, resolved from the in-memory list.
  /// Ids that don't resolve (e.g. a friend's recipe not loaded) are dropped.
  /// Resolved here so the detail sections stay purely presentational.
  List<Recipe> get relatedRecipes {
    final ids = _recipe.core.relatedRecipeIds;
    if (ids == null || ids.isEmpty) return const [];
    return ids
        .map(_recipeService.libraryRecipeById)
        .whereType<Recipe>()
        .toList();
  }

  /// BUT-2519: the original of a baked-in part, only when it is among the
  /// loaded recipes (no read), and never this recipe itself.
  Recipe? partSource(EmbeddedPart part) {
    final id = part.sourceRecipeId;
    if (id == null || id == _recipe.id) return null;
    return _recipeService.libraryRecipeById(id);
  }

  /// BUT-1057: recipes that link TO this one ("Används i").
  /// O(n) scan over the in-memory list; acceptable at current collection sizes
  /// (a reverse-index follow-up is tracked separately).
  List<Recipe> get usedInRecipes {
    return _recipeService.libraryRecipes
        .where((r) => r.core.relatedRecipeIds?.contains(_recipe.id) ?? false)
        .toList();
  }

  /// Deletion operation state for UI progress indication and interaction control.
  /// Indicates active deletion operation for UI loading indicators and interaction disabling
  /// during recipe deletion processes for optimal user experience and operation feedback.
  bool get isDeleting => _isDeleting;

  /// Error state placeholder for future error handling expansion and consistency.
  /// Currently returns null as recipe detail operations use ErrorHandlingMixin
  /// for comprehensive error management, designed for future error state expansion.
  @override
  String? get error => null; // No error state needed for now

  /// Error presence indicator for UI conditional rendering and future error handling.
  /// Currently returns false as recipe detail operations use ErrorHandlingMixin
  /// for error management, maintaining consistency with other ViewModels.
  @override
  bool get hasError => false; // No error state needed for now
  /// Image presence indicator for conditional image display and gallery coordination.
  /// Indicates whether recipe has associated images for UI conditional rendering
  /// of image display components and gallery functionality.
  bool get hasImages => _recipe.hasImages;

  /// Multiple image indicator for gallery UI coordination and advanced image display.
  /// Indicates whether recipe has multiple images for UI gallery display decisions
  /// and advanced image navigation functionality activation.
  bool get hasMultipleImages => _recipe.imageUrls.length > 1;

  /// Formatted portions display with fallback for consistent UI presentation.
  /// Provides portions information formatted for UI display with Swedish dash fallback
  /// for recipes without portion information, ensuring consistent UI presentation.
  String get portionsDisplay => _recipe.portions?.toString() ?? '–';

  /// Formatted cooking time display with fallback for consistent UI presentation.
  /// Provides cooking time in minutes formatted for UI display with Swedish dash fallback
  /// for recipes without time information, ensuring consistent UI presentation.
  String get timeDisplay => _recipe.timeMinutes?.toString() ?? '–';

  /// Rating presence indicator for conditional rating display and UI coordination.
  /// Indicates whether recipe has rating information for UI conditional rendering
  /// of rating display components and rating-related functionality.
  bool get hasRating => _recipe.rating != null;

  /// Formatted rating display with precision control and fallback for consistent UI presentation.
  /// Provides rating formatted to one decimal place for UI display with Swedish dash fallback
  /// for recipes without rating information, ensuring consistent UI presentation.
  String get ratingDisplay => _recipe.rating?.toStringAsFixed(1) ?? '–';

  /// Tags presence indicator for conditional tag display and UI coordination.
  /// Indicates whether recipe has associated tags for UI conditional rendering
  /// of tag display components and tag-related functionality.
  bool get hasTags =>
      _recipe.personalTagIds != null && _recipe.personalTagIds!.isNotEmpty;

  /// Deletes recipe with comprehensive analytics tracking and progress management.
  /// Returns true if deletion succeeds, false if operation fails.
  /// Performs complete recipe deletion flow including service coordination, analytics tracking,
  /// and comprehensive error handling with progress state management for optimal user experience.
  /// **Deletion Process:**
  /// - Deletion state management with UI progress indication
  /// - Service-coordinated recipe deletion with error handling
  /// - Comprehensive analytics tracking with recipe metadata
  /// - Progress state cleanup with automatic UI synchronization
  /// **Usage Example:**
  /// ```dart
  /// final deleted = await recipeDetailViewModel.deleteRecipe();
  /// if (deleted) {
  ///   // Navigate back to recipe list
  /// } else {
  ///   // Show deletion error message
  /// }
  /// ```
  Future<bool> deleteRecipe() async {
    _setDeleting(true);

    try {
      final result = await executeAsync(() async {
        final success = await _recipeService.deleteRecipe(_recipe.id);

        if (success) {
          // Log analytics for recipe deletion
          await _analyticsService.logRecipeDeleted(
            recipeId: _recipe.id,
            mealType: _recipe.mealType,
            isPersonal: _recipe.isPersonal,
            createdAt: _recipe.createdAt,
          );

          // P8-15: Update recipe count user property
          await _analyticsService.setUserProperties(
            recipeCount: _recipeService.recipes.length,
          );

          return true;
        } else {
          final errorMessage =
              _recipeService.error ??
              AppLocale.current.errorCouldNotDeleteRecipe;
          throw Exception(errorMessage);
        }
      });

      return result;
    } finally {
      _setDeleting(false);
    }
  }

  /// Whether this recipe was already marked as cooked today.
  bool get wasCookedToday {
    final last = _recipe.lastCookedAt;
    if (last == null) return false;
    final now = clock.now();
    return last.year == now.year &&
        last.month == now.month &&
        last.day == now.day;
  }

  /// Saves the after-cook sheet onto the event [markAsCooked] just wrote. A
  /// rating also goes to the recipe's own rating through the same social path
  /// the family entry mirrors to; that mirror is best-effort (it refuses a
  /// recipe the user owns) and never fails the saved event.
  Future<bool> saveCookDetails({int? rating, String? note}) async {
    final saved = await _cookingService.saveCookDetails(
      rating: rating,
      note: note,
    );
    // On a recipe the user is invited to the star stays on their own cook
    // record: such a recipe shows no ratings (BUT-2660).
    if (rating != null && _recipe.invitation == null) {
      try {
        await _recipeService.social.rateRecipe(
          recipeId: _recipe.id,
          rating: rating.toDouble(),
        );
      } catch (e) {
        AppLogger.warning('Cook rating mirror failed, event kept: $e');
      }
    }
    return saved;
  }

  /// The cook [markAsCooked] recorded on this screen, until Ångra takes it
  /// back; the handler offers Ångra only while this is set.
  CookUndoToken? get cookUndoToken => _cookRecord.undoToken;

  /// Ångra: takes back the cook record (event, count, last-cooked time).
  /// Family rating, cook details and pantry deductions are not undone.
  Future<bool> undoMarkAsCooked() async {
    final shown = await _cookRecord.undo(() => _recipe);
    if (shown == null || isDisposed) return shown != null;
    _recipe = shown;
    notifyListeners();
    return true;
  }

  Future<bool> markAsCooked({List<String> attendeeMemberIds = const []}) async {
    if (wasCookedToday) return false;

    return await executeAsync(() async {
      final isFirstTime = _recipe.lastCookedAt == null;

      // One atomic WriteBatch: the cook-event doc + FieldValue.increment(1)
      // on cookCount/lastCookedAt commit together (BUT-838), keyed
      // per-session to swallow rapid double-taps. See RecipeCookingService
      // for the dedup contract. [attendeeMemberIds] is the who's-eating pick
      // (empty when skipped) — recorded on the event for the family aggregate.
      final shown = await _cookRecord.markAsCooked(
        () => _recipe,
        attendeeMemberIds: attendeeMemberIds,
      );

      if (shown != null) {
        _recipe = shown;
        notifyListeners();

        await _analyticsService.logRecipeCooked(
          recipeId: _recipe.id,
          mealType: _recipe.mealType,
          isFirstTime: isFirstTime,
        );

        // BUT-834 + BUT-830: post-cook analytics enrichment. Resolve the
        // user lazily — the VM doesn't take UserService as a constructor dep
        // because most VM callsites don't need it. ServiceLocator returns
        // null in degraded modes (tests, cold-start race) and the helpers
        // tolerate null inputs.
        final userService = ServiceLocator.tryGet<OwnProfileReader>();
        final profile = userService?.currentUserProfile;
        final userId = userService?.currentUserId;

        // BUT-834: idempotent first_cook milestone (SharedPreferences-deduped).
        unawaited(
          _analyticsService.recipe.logFirstCookIfMilestone(
            userId: userId,
            mealType: _recipe.mealType,
            joinedAt: profile?.joinedAt,
          ),
        );

        // BUT-830: re-emit lifecycle_stage so cohort progression
        // (`new_` → `activated` → `habitual`) propagates without waiting
        // for the next session-start bootstrap.
        //
        // BUT-838: cooks-in-14d comes from the real per-user cook-event
        // log (CookEventRepository.countSince), replacing the old
        // distinct-recipe proxy that undercounted repeat cooks of the
        // same recipe (3 cooks of one recipe counted as 1, making
        // `habitual` unreachable). The event for THIS cook was committed
        // in the same atomic batch as the counter bump, so the aggregate
        // already includes it — no local +1 compensation. Floors at 1
        // (this cook definitely happened) and falls back to 1 when the
        // repository is unavailable or the query fails — analytics
        // enrichment must never break the cook flow.
        // Resolve the lifecycle emitter BEFORE the count: the aggregate is
        // a billed server round-trip whose only consumer is emitLifecycle —
        // in degraded modes (no bootstrap registered) skip it entirely.
        final bootstrap = ServiceLocator.tryGet<UserPropertyBootstrap>();
        final now = clock.now();
        final since = now.subtract(const Duration(days: 14));
        var cooksLast14d = 1;
        final cookEventRepository = _cookEventRepository;
        if (bootstrap != null &&
            cookEventRepository != null &&
            userId != null) {
          try {
            final counted = await cookEventRepository.countSince(userId, since);
            if (counted > 1) cooksLast14d = counted;
          } catch (e) {
            AppLogger.warning(
              'cooksLast14Days count failed, falling back to 1: $e',
            );
          }
        }
        if (bootstrap != null) {
          unawaited(
            bootstrap.emitLifecycle(
              profile: profile,
              lastCookAt: now,
              cooksLast14Days: cooksLast14d,
              now: now,
            ),
          );
        }

        return true;
      } else {
        throw Exception(AppLocale.current.errorCouldNotUpdate('recept'));
      }
    });
  }

  /// Toggles the favorite status with optimistic update and rollback.
  Future<void> toggleFavorite() async {
    final newValue = !_recipe.isFavorite;
    _recipe = _recipe.copyWith(isFavorite: newValue);
    notifyListeners();

    // Pass the in-hand recipe as fallback: a shared/deep-linked recipe may not
    // be in the service's in-memory cache, in which case the toggle would
    // otherwise bail and the heart would bounce back.
    final success = await _recipeService.toggleFavorite(
      _recipe.id,
      newValue,
      fallbackRecipe: _recipe,
    );
    if (!success) {
      _recipe = _recipe.copyWith(isFavorite: !newValue);
      notifyListeners();
    }
  }

  /// Rates this recipe with a 1-5 star value.
  /// For personal recipes: persists via updateRecipe.
  /// For shared/collaborative: uses social rating system. The owner's star on
  /// their own shared recipe is their own rating (BUT-2654): the social system
  /// refuses it.
  Future<bool> rateRecipe(double rating) async {
    return await executeAsync(() async {
      final previousRating = _recipe.rating;

      final owner = _recipe.ownerUid;
      final own = owner != null && owner == _recipeService.currentUserId;
      if (_recipe.isPersonal || own) {
        // Optimistic update
        _recipe = _recipe.copyWith(rating: rating);
        notifyListeners();

        final success = await _recipeService.updateRecipe(_recipe);
        if (!success) {
          // Revert on failure
          _recipe = _recipe.copyWith(rating: previousRating);
          notifyListeners();
          throw Exception(AppLocale.current.errorCouldNotUpdate('betyg'));
        }
        await _maybeRequestInAppReview(rating);
        return true;
      } else {
        // Shared/collaborative — use social rating system
        final success = await _recipeService.social.rateRecipe(
          recipeId: _recipe.id,
          rating: rating,
        );
        if (success) {
          _recipe = _recipe.copyWith(rating: rating);
          notifyListeners();
          await _maybeRequestInAppReview(rating);
          return true;
        } else {
          throw Exception(AppLocale.current.errorCouldNotUpdate('betyg'));
        }
      }
    });
  }

  /// BUT-1304: persists edited tag overrides through the ViewModel so the View
  /// no longer reaches into [UnifiedRecipeService] directly (MVVM violation).
  /// Mirrors [rateRecipe]'s optimistic-update + persist + revert pattern:
  /// applies the new overrides locally, notifies, then persists — rolling back
  /// to the previous overrides if the service write fails so the UI never shows
  /// an edit that wasn't saved. Returns true on success, false on failure.
  Future<bool> updateRecipeTagOverrides(TagOverrides overrides) async {
    final previousOverrides = _recipe.tagOverrides;

    // Optimistic update so the tag UI reflects the edit immediately.
    _recipe = _recipe.copyWith(tagOverrides: overrides);
    notifyListeners();

    final success = await _recipeService.updateRecipe(_recipe);
    if (!success) {
      // Revert on failure.
      _recipe = _recipe.copyWith(tagOverrides: previousOverrides);
      notifyListeners();
      return false;
    }
    return true;
  }

  /// Removes the user's override for one allergen so the tagger's own answer
  /// applies again. Returns false when there was nothing to remove or the save
  /// failed.
  Future<bool> resetAllergenOverride(String allergenKey) {
    final current = _recipe.tagOverrides;
    if (current == null || !current.hasAllergenOverride(allergenKey)) {
      return Future.value(false);
    }
    return updateRecipeTagOverrides(
      current.withoutAllergenOverride(
        allergenKey,
        editedBy: (ServiceLocator.tryGet<OwnProfileReader>()?.currentUserId)
            .orEmpty(),
      ),
    );
  }

  /// Stores the user's yes to someone else's "free from" for [allergenKey],
  /// or takes it back. It counts for this user only and is not written on the
  /// recipe (BUT-2607). False when it could not be stored.
  Future<bool> setAllergenConfirmed(
    String allergenKey, {
    required bool confirmed,
  }) async =>
      await ServiceLocator.tryGet<AllergenConfirmationService>()?.setConfirmed(
        _recipe,
        allergenKey,
        confirmed: confirmed,
      ) ??
      false;

  /// BUT-678: trigger in-app review prompt at the happy moment.
  /// Best-effort — never propagates failures back into the rating flow.
  Future<void> _maybeRequestInAppReview(double rating) async {
    try {
      final reviewService = ServiceLocator.tryGet<InAppReviewService>();
      await reviewService?.maybeRequest(rating: rating);
    } catch (_) {
      // Courtesy prompt failure must never affect rating success.
    }
  }

  /// Removes the current user's rating from this recipe.
  /// Returns true if the rating was successfully removed.
  Future<bool> removeMyRating() async {
    return await executeAsync(() async {
      final success = await _recipeService.social.removeRating(_recipe.id);
      if (success) {
        // Clear the local rating so UI updates immediately
        _recipe = _recipe.copyWith(rating: null);
        notifyListeners();
        return true;
      } else {
        throw Exception(AppLocale.current.errorCouldNotDelete('betyg'));
      }
    });
  }

  /// Updates deletion state with automatic UI notification for progress indication.
  /// [value] New deletion state for progress tracking
  /// Manages deletion operation state with immediate UI notification enabling
  /// progress indicators and interaction control during recipe deletion operations.
  void _setDeleting(bool value) {
    _isDeleting = value;
    notifyListeners();
  }

  /// Updates recipe with new data and notifies listeners.
  /// Used for in-place updates like re-tagging without full service reload.
  void updateRecipe(Recipe updatedRecipe) {
    _recipe = updatedRecipe;
    notifyListeners();
  }

  /// BUT-1205: re-run the import pipeline on the stored source payload and
  /// overwrite the recipe's parsed fields, persisting the result. This is
  /// business logic (import, copyWith assembly,
  /// persistence) — it lives here, not in the View, which only drives the
  /// confirm dialog + feedback from the returned [ReextractOutcome].
  ///
  /// Identity is preserved: [Recipe.copyWith] never overwrites `id` /
  /// `createdAt`, and the ORIGINAL [artefact] is re-passed so comments,
  /// cook-snaps and history stay attached and the capture metadata survives.
  /// On any failure (import error or persistence failure) the existing recipe
  /// is left untouched.
  Future<ReextractOutcome> reextractFromSource(SourceArtefact artefact) async {
    ImportManagerResult result;
    try {
      result =
          await (_injectedImportManager ?? ServiceLocator.get<ImportManager>())
              .reimportFromArtefact(artefact, sourceUrl: _recipe.sourceUrl);
    } catch (e) {
      return ReextractOutcome.failure;
    }

    final extracted = result.recipe;
    if (!result.isSuccess || extracted == null) {
      return ReextractOutcome.failure;
    }
    // A pasted text the AI read is re-read by the rules alone, which found few
    // or no ingredients in it then either.
    final reread = extracted.ingredients.length;
    if (reread <= ImportManager.fewIngredients &&
        reread < _recipe.ingredients.length) {
      return ReextractOutcome.failure;
    }

    // A source whose text and pictures may not be kept, as YouTube's, reads
    // back without them. What is there now is the owner's own.
    final description = extracted.description.trim().isEmpty
        ? _recipe.description
        : extracted.description;
    final imageUrls = extracted.imageUrls.isEmpty
        ? _recipe.imageUrls
        : extracted.imageUrls;
    // A post's text can name the ingredients only.
    final keepSteps =
        extracted.instructions.isEmpty && _recipe.instructions.isNotEmpty;

    // Overwrite only the parsed fields; copyWith keeps id + createdAt, and we
    // re-pass the ORIGINAL sourceArtefact so the capture metadata is preserved.
    final updated = _recipe.copyWith(
      title: extracted.title,
      description: description,
      ingredients: extracted.ingredients,
      structuredIngredients: extracted.core.structuredIngredients,
      instructions: keepSteps ? _recipe.instructions : extracted.instructions,
      instructionSections: keepSteps
          ? _recipe.core.instructionSections
          : extracted.core.instructionSections,
      portions: extracted.core.portions,
      timeMinutes: extracted.core.timeMinutes,
      imageUrls: imageUrls,
      sourceArtefact: artefact,
    );

    try {
      final success = await _recipeService.updateRecipe(updated);
      if (!success) return ReextractOutcome.failure;
      updateRecipe(updated);
      return ReextractOutcome.success;
    } catch (e) {
      return ReextractOutcome.failure;
    }
  }

  /// Clears error state with comprehensive state management and UI synchronization.
  /// Provides error state cleanup capability designed for future error handling expansion
  /// and consistency with other ViewModels for comprehensive error management patterns.
  @override
  void clearError() {
    if (isDisposed) return;

    // This ViewModel exposes no error state of its own (error => null), so the
    // notify exists only to keep listeners in sync with the base contract.
    notifyListeners();
  }
}
