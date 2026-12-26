// lib/services/unified/unified_recipe_service.dart

import 'package:butlery/services/unified/operations/modules/recipe_sharing_manager.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/services/ingredients/ingredient_id_resolver.dart';
import 'package:butlery/services/attribution_source.dart';
import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:rxdart/rxdart.dart';
import 'package:butlery/services/unified/types/service_states.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:butlery/repositories/firebase/firebase_auth_repository.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/repositories/interfaces/comments_repository.dart';
import 'package:butlery/services/social/blocking/blocked_user_filter.dart';
import 'package:butlery/repositories/interfaces/ratings_repository.dart';
import 'package:butlery/repositories/interfaces/notifications_repository.dart';
import 'package:butlery/repositories/interfaces/trash_repository.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/core/cache/json_cache_helper.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/analytics/analytics_events.dart';
import 'package:butlery/services/offline/queued_recipe_writer.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';
import 'package:butlery/services/realtime_sync_service.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/services/notifications/notification_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/social/activity_feed_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/models/recipe/sent_recipe_invitations.dart';
import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/mixins/firebase_service_mixin.dart';
import 'package:butlery/core/mixins/error_handling_mixin.dart';
import 'package:butlery/core/l10n/app_locale.dart';

// Focused modules
import 'package:butlery/services/unified/recipe_relations_service.dart';
import 'package:butlery/services/unified/modules/personal_recipe_module.dart';
import 'package:butlery/services/unified/modules/social_recipe_module.dart';
import 'package:butlery/services/unified/modules/recipe_cache_module.dart';
import 'package:butlery/services/unified/modules/recipe_library_completion.dart';
import 'package:butlery/services/unified/modules/invited_recipe_module.dart';
import 'package:butlery/services/unified/modules/sent_recipe_invitations_module.dart';
import 'package:butlery/services/unified/modules/service_adapters/recipe_service_adapter.dart';
import 'package:butlery/repositories/firebase/firebase_shared_recipe_repository.dart';

// Legacy feature interfaces (for backward compatibility)
import 'package:butlery/services/unified/operations/personal_recipe_operations.dart';
import 'package:butlery/services/unified/operations/social_recipe_operations.dart';
import 'package:butlery/services/unified/operations/realtime_recipe/collaboration_management_module.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/services/unified/helpers/recipe_content_operations.dart';
import 'package:butlery/services/unified/helpers/recipe_auth_state_handler.dart';
import 'package:butlery/services/unified/helpers/personal_recipe_crud.dart';
import 'package:butlery/services/unified/helpers/recipe_utility_operations.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/recipe/recipe_photo_copier.dart';

/// Unified recipe service coordinating personal, social, and real-time recipe operations.
///
/// ## Usage
/// ```dart
/// final service = ServiceLocator.get<UnifiedRecipeService>();
///
/// // Personal recipe operations
/// final recipe = await service.personal.createRecipe(title: 'Pasta', ...);
/// await service.personal.updateRecipe(recipe.copyWith(title: 'Updated'));
///
/// // Social sharing
/// await service.social.shareRecipe(recipeId: recipe.id, userIds: [...]);
///
/// // Samarbete toggle (personal <-> shared recipe)
/// await service.collaboration.enableCollaborativeEditing(recipe.id, memberIds);
/// ```
///
/// Delegates to specialized modules (PersonalRecipeModule, SocialRecipeModule,
/// RecipeCacheModule) with backward-compatible legacy interfaces.
class UnifiedRecipeService
    with ErrorHandlingMixin, FirebaseServiceMixin
    implements PersonalRecipeDelegate {
  final FirebaseFirestore _firestore;
  final FirebaseAuthRepository _authRepository;
  final RecipeRepository _recipeRepository;
  final TrashRepository _trashRepository;
  final FirebaseSharedRecipeRepository _sharedRecipeRepository;
  final FriendCategory? Function(String groupId) _findFriendGroup;
  final CommentsRepository? _commentsRepository;
  final BlockedUserFilter? _blockedUserFilter;
  final RatingsRepository _ratingsRepository;
  final AnalyticsService _analyticsService;
  final PermissionService _permissionService;
  final OwnProfileReader _userService;
  final ActivityFeedService _activityFeedService;
  final NotificationsRepository? _notificationsRepository;
  final IngredientIdResolver? _ingredientIdResolver;
  final FirestoreRepository _firestoreRepository;
  final Future<void> Function(String recipeId, List<String> userIds)?
  _removeRecipientsFromOwnShares;
  final Future<void> Function(String recipeId)? _removeFromWeeklyMenus;
  final RecipePhotoCopier? Function()? _getPhotoCopier;
  final NotificationService? Function()? _getNotificationService;
  final ShareRecipeFn _shareRecipe;
  // User-scoped and optional: read when the modules are built, not when the
  // service is constructed.
  final TaggingService? Function()? _getTaggingService;
  final PersonalTagService? Function()? _getPersonalTagService;
  final OfflineService? Function()? _getOfflineService;
  final FeatureFlagService? Function()? _getFeatureFlags;
  final RealtimeSyncService? Function()? _getRealtimeSync;
  final FirebaseAuditRepository? Function()? _getAuditRepository;
  final InvitedRecipeRepository? Function()? _getInvitedRecipes;
  final RecipeInvitationsGate _invitationsGate;

  // BUT-1360: Upper bound on the web cold-start direct Firebase fetch so a
  // stalled/offline `.get()` can never leave the loading skeleton spinning.
  // Overridable in tests to exercise the timeout path without a real-time wait.
  @visibleForTesting
  Duration webRecipeFetchTimeout = const Duration(seconds: 8);

  // Focused modules
  late final PersonalRecipeModule _personalModule;
  late final SocialRecipeModule _socialModule;
  late final RecipeCacheModule _cacheModule;

  /// The recipes the user is invited to (BUT-2660), never among [_recipes].
  late final InvitedRecipeModule _invited = InvitedRecipeModule(
    gate: _invitationsGate,
    repository: () => _getInvitedRecipes?.call(),
    tagging: () => _tryResolve(_getTaggingService),
    onChanged: _notifyStateOnly,
  );
  late final SentRecipeInvitationsModule _sentInvitations =
      SentRecipeInvitationsModule(
        gate: _invitationsGate,
        repository: () => _getInvitedRecipes?.call(),
      );
  bool _modulesInitialized = false;

  // Legacy feature interfaces (maintained for backward compatibility)
  late final PersonalRecipeOperations personal;
  late final SocialRecipeOperations social;
  late final CollaborationManagementModule collaboration;

  // Content operations helper
  late final RecipeContentOperations _contentOps;

  // Auth state handler
  late final RecipeAuthStateHandler _authHandler;

  // Personal recipe CRUD helper
  late final PersonalRecipeCrud _personalCrud;

  // Utility operations helper
  late final RecipeUtilityOperations _utilityOps;

  // State
  final List<Recipe> _recipes = [];

  /// O(1) lookup index kept in sync with [_recipes] via [_reindex].
  /// Rebuilt by [notifyListeners] after every mutation.
  final Map<String, Recipe> _recipeById = {};

  /// The recipes kept from ended invitations, by the id the invited recipe
  /// had. Rebuilt with [_recipeById].
  final Map<String, Recipe> _keptByOriginalId = {};

  bool _isInitialized = false;
  bool _isLoading = false;
  String? _error;

  /// BUT-382: Suppresses auth handler recipe reload during initial initialize().
  /// The auth stream fires immediately on listen, but initialize() already handles
  /// cache loading and sync — the auth handler's reload would be redundant.
  bool _initializing = false;

  // A load started under an older value belongs to an account that has since
  // signed out and is dropped.
  int _generation = 0;

  // Cached unmodifiable views — invalidated on every _recipes mutation
  List<Recipe>? _cachedUnmodifiable;
  List<Recipe>? _cachedPersonal;
  List<Recipe>? _cachedCollaborative;

  final _stateSubject = BehaviorSubject<RecipeServiceState>.seeded(
    const RecipeStateLoading(),
  );

  Stream<RecipeServiceState> get stateStream => _stateSubject.stream;
  RecipeServiceState get currentState => _stateSubject.value;

  void _invalidateListCaches() {
    _cachedUnmodifiable = null;
    _cachedPersonal = null;
    _cachedCollaborative = null;
  }

  /// Rebuild the O(1) id→recipe index from the current [_recipes] list.
  /// Called from [notifyListeners] only when the list actually changed.
  void _reindex() {
    _recipeById
      ..clear()
      ..addEntries(_recipes.map((r) => MapEntry(r.id, r)));
    _keptByOriginalId.clear();
    for (final recipe in _recipes) {
      final originalId = recipe.core.origin?.invitedFromId;
      if (originalId == null) continue;
      final other = _keptByOriginalId[originalId];
      // Invited, ended and invited again: the latest version is the one kept.
      if (other == null || recipe.createdAt.isAfter(other.createdAt)) {
        _keptByOriginalId[originalId] = recipe;
      }
    }
  }

  /// Default notify path: the [_recipes] list may have changed, so the O(1)
  /// [_recipeById] index is rebuilt. Kept parameterless so it still satisfies
  /// the `ChangeNotifier.notifyListeners()` signature that mocks mix in.
  void notifyListeners() {
    _invalidateListCaches();
    _reindex();
    _emitState();
  }

  /// BUT-1252: notify path for state changes that provably leave [_recipes]
  /// untouched (error/loading-state flips). Skips BOTH the O(n) index rebuild
  /// and the list-cache invalidation — the list-derived caches (unmodifiable /
  /// personal / collaborative) stay valid when [_recipes] hasn't changed — and
  /// only re-emits state.
  void _notifyStateOnly() {
    _emitState();
  }

  void _emitState() {
    if (_stateSubject.isClosed) return;
    if (!_isInitialized && _error == null) {
      _stateSubject.add(const RecipeStateLoading());
      return;
    }
    if (_error != null && _recipes.isEmpty) {
      _stateSubject.add(RecipeStateError(message: _error!));
      return;
    }
    _stateSubject.add(
      RecipeStateData(
        recipes: _recipes,
        error: _error,
      ),
    );
  }

  // Auth state subscription (stored to prevent garbage collection)
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<String>? _queueSentSubscription;
  StreamSubscription<String>? _queueDroppedSubscription;

  /// CRIT-7: Stream controller for tagging failure notifications.
  /// UI can listen to this stream to show snackbars when tagging fails.
  final _taggingFailureController = StreamController<String>.broadcast();

  /// CRIT-7: Stream of recipe titles for which tagging has failed.
  /// Listen to this stream to show user-facing notifications.
  Stream<String> get taggingFailures => _taggingFailureController.stream;

  UnifiedRecipeService({
    FirebaseAuthRepository? authRepository,
    required RecipeRepository recipeRepository,
    required TrashRepository trashRepository,
    required FirestoreRepository firestoreRepository,
    required FirebaseSharedRecipeRepository sharedRecipeRepository,
    required FriendCategory? Function(String groupId) findFriendGroup,
    required ShareRecipeFn shareRecipe,
    CommentsRepository? commentsRepository,
    BlockedUserFilter? blockedUserFilter,
    required RatingsRepository ratingsRepository,
    required AnalyticsService analyticsService,
    required PermissionService permissionService,
    required OwnProfileReader userService,
    required ActivityFeedService activityFeedService,
    NotificationsRepository? notificationsRepository,
    IngredientIdResolver? ingredientIdResolver,
    TaggingService? Function()? getTaggingService,
    PersonalTagService? Function()? getPersonalTagService,
    OfflineService? Function()? getOfflineService,
    FeatureFlagService? Function()? getFeatureFlags,
    RealtimeSyncService? Function()? getRealtimeSync,
    FirebaseAuditRepository? Function()? getAuditRepository,
    InvitedRecipeRepository? Function()? getInvitedRecipes,
    RecipeInvitationsGate? invitationsGate,
    NotificationService? Function()? getNotificationService,
    Future<void> Function(String recipeId, List<String> userIds)?
    removeRecipientsFromOwnShares,
    Future<void> Function(String recipeId)? removeFromWeeklyMenus,
    RecipePhotoCopier? Function()? getPhotoCopier,
  }) : _removeRecipientsFromOwnShares = removeRecipientsFromOwnShares,
       _getPhotoCopier = getPhotoCopier,
       _removeFromWeeklyMenus = removeFromWeeklyMenus,
       _ingredientIdResolver = ingredientIdResolver,
       _getTaggingService = getTaggingService,
       _getPersonalTagService = getPersonalTagService,
       _getOfflineService = getOfflineService,
       _getFeatureFlags = getFeatureFlags,
       _getRealtimeSync = getRealtimeSync,
       _getAuditRepository = getAuditRepository,
       _getInvitedRecipes = getInvitedRecipes,
       _invitationsGate =
           invitationsGate ??
           RecipeInvitationsGate(featureFlags: () => getFeatureFlags?.call()),
       _getNotificationService = getNotificationService,
       _firestoreRepository = firestoreRepository,
       _firestore = firestoreRepository.firestore,
       _authRepository = authRepository ?? FirebaseAuthRepository(),
       _recipeRepository = recipeRepository,
       _trashRepository = trashRepository,
       _sharedRecipeRepository = sharedRecipeRepository,
       _findFriendGroup = findFriendGroup,
       _shareRecipe = shareRecipe,
       _commentsRepository = commentsRepository,
       _blockedUserFilter = blockedUserFilter,
       _ratingsRepository = ratingsRepository,
       _analyticsService = analyticsService,
       _permissionService = permissionService,
       _userService = userService,
       _activityFeedService = activityFeedService,
       _notificationsRepository = notificationsRepository {
    // Initialize legacy interfaces immediately for backward compatibility
    _initializeLegacyInterfaces();

    // Delay module initialization to avoid circular dependencies.
    // Guard the body: this microtask is unawaited, so a throw here would
    // surface as an uncaught async error on a fresh first launch (the modules
    // feed the home recipe stream). Catch + surface it cleanly instead.
    Future.microtask(() {
      try {
        _initializeModules();
      } catch (e, stackTrace) {
        AppLogger.error(
          '❌ [UnifiedRecipeService] Deferred module init failed: $e\n$stackTrace',
        );
        _setError(AppLocale.current.errorCouldNotLoadRecipes);
      }
    });

    AppLogger.info(
      '✅ UnifiedRecipeService initialized with focused modules and legacy interfaces',
    );
  }
  @override
  FirestoreRepository get firestoreRepository => _firestoreRepository;

  RecipeRepository _getRecipeRepository() => _recipeRepository;

  // Tagging is optional: a lookup that fails leaves the recipe untagged
  // rather than failing module setup.
  T? _tryResolve<T>(T? Function()? lookup) {
    try {
      return lookup?.call();
    } catch (_) {
      return null;
    }
  }

  OfflineService? _tryGetOfflineService() => _getOfflineService?.call();

  /// Create service adapter with all dependencies
  /// Made lazy to avoid circular dependency issues during initialization
  RecipeServiceAdapter? _serviceAdapter;
  RecipeServiceAdapter _getServiceAdapter() {
    // Lazy initialization to avoid circular dependencies
    _serviceAdapter ??= RecipeServiceAdapter(
      recipeRepository: _recipeRepository,
      trashRepository: _trashRepository,
      commentsRepository: _commentsRepository,
      ratingsRepository: _ratingsRepository,
      notificationsRepository: _notificationsRepository,
    );
    return _serviceAdapter!;
  }

  // Lazy cache helper getter
  JsonCacheHelper? _cacheHelperField;
  JsonCacheHelper get _cacheHelper {
    if (_cacheHelperField == null) {
      final offlineService = _tryGetOfflineService();
      if (offlineService == null) {
        throw StateError(
          'UnifiedRecipeService: no OfflineService for the cache',
        );
      }
      _cacheHelperField = JsonCacheHelper(
        'unified_recipes_cache',
        offlineService.database.cacheDao,
      );
    }
    return _cacheHelperField!;
  }

  void _initializeModules() {
    _personalModule = PersonalRecipeModule(
      recipeRepository: _getRecipeRepository(),
      getCacheHelper: () => _cacheHelper,
      getCurrentUserId: () => currentUserId,
      getCurrentUserDisplayName: () => currentUserDisplayName,
      setError: _setError,
      notifyListeners: notifyListeners,
      getServiceAdapter: () => _getServiceAdapter(),
      taggingService: _tryResolve(_getTaggingService),
      ingredientIdResolver: _ingredientIdResolver,
      personalTagService: _tryResolve(_getPersonalTagService),
      // CRIT-7: Wire up tagging failure notifications to stream
      onTaggingFailed: (recipeTitle) {
        _taggingFailureController.add(recipeTitle);
      },
      getOfflineQueue: _tryGetOfflineService,
      getFeatureFlags: () => _getFeatureFlags?.call(),
      getRealtimeSync: () => _getRealtimeSync?.call(),
      getAuditRepository: () => _getAuditRepository?.call(),
      getPhotoCopier: _getPhotoCopier,
      invitationsGate: _invitationsGate,
      getRecipes: () => _recipes,
    );
    _tryGetOfflineService()?.attachRecipeWriter(
      LazyQueuedRecipeWriter(_getServiceAdapter),
    );

    _socialModule = SocialRecipeModule(
      getCacheHelper: () => _cacheHelper,
      getCurrentUserId: () => currentUserId,
      getCurrentUserDisplayName: () => currentUserDisplayName,
      setError: _setError,
      notifyListeners: notifyListeners,
      getRecipe: (String id) async => getRecipeById(id),
      saveRecipe: saveRecipeForSocialModule,
      serviceAdapter: RecipeServiceAdapter(
        recipeRepository: _recipeRepository,
        trashRepository: _trashRepository,
        commentsRepository: _commentsRepository,
        ratingsRepository: _ratingsRepository,
        notificationsRepository: _notificationsRepository,
      ),
      sharedRecipeRepository: _sharedRecipeRepository,
      findFriendGroup: _findFriendGroup,
      filterShareRecipients: (ids) =>
          BlockedUserFilter.filterShareRecipients(_blockedUserFilter, ids),
    );

    _cacheModule = RecipeCacheModule(
      cacheHelper: _cacheHelper,
      getCurrentUserId: () => currentUserId,
      setError: _setError,
      notifyListeners: notifyListeners,
      // Every platform takes a synced change into the list on screen. On
      // native the change is also cached, but nothing re-reads the cache
      // after the first sync, so a fresh install would stay empty.
      onRecipeUpdated: _handleDirectRecipeUpdate,
      onRecipesLoaded: _handleRecipesLoaded,
      onRecipeRemoved: _handleDirectRecipeRemoval,
      hasUnsentWrite: _hasUnsentWrite,
      readRecipe: (recipeId) => _getRecipeRepository().read(recipeId),
    );
    unawaited(_queueSentSubscription?.cancel());
    _queueSentSubscription = _tryGetOfflineService()?.recipesSent.listen(
      _cacheModule.refreshAfterQueueSend,
    );
    unawaited(_queueDroppedSubscription?.cancel());
    _queueDroppedSubscription = _tryGetOfflineService()?.recipesDropped.listen(
      _cacheModule.dropDiscardedRecipe,
    );

    _contentOps = RecipeContentOperations(
      lookupRecipe: getRecipeById,
      saveRecipe: updateRecipe,
    );

    _authHandler = RecipeAuthStateHandler(
      cacheModule: _cacheModule,
      authRepository: _authRepository,
      fetchRecipesFromFirebase: (userId) =>
          _getRecipeRepository().fetchUserRecipes(userId),
      recipes: _recipes,
      setError: _setError,
      setLoading: (loading) => _isLoading = loading,
      notifyListeners: notifyListeners,
    );

    _personalCrud = PersonalRecipeCrud(
      personalModule: _personalModule,
      cacheModule: _cacheModule,
      recipes: _recipes,
      notifyListeners: notifyListeners,
      removeFromWeeklyMenus: _removeFromWeeklyMenus,
    );

    _utilityOps = RecipeUtilityOperations(
      cacheModule: _cacheModule,
      authRepository: _authRepository,
      recipes: _recipes,
      getServiceAdapter: () => _getServiceAdapter(),
      getRecipeById: (id) => getRecipeById(id),
      setError: _setError,
      setLoading: (loading) => _isLoading = loading,
      notifyListeners: notifyListeners,
      hasUnsentWrite: _hasUnsentWrite,
    );

    _modulesInitialized = true;
  }

  Future<bool> _hasUnsentWrite(String recipeId) async {
    final userId = currentUserId;
    final queue = _tryGetOfflineService();
    if (userId == null || queue == null) return false;
    return queue.hasUnsentRecipeWrite(recipeId, userId);
  }

  String? _userIdGetter() => currentUserId;
  String? _displayNameGetter() => currentUserDisplayName;
  List<Recipe> _recipesGetter() => recipes;

  SocialRecipeOperations _buildSocialOperations() => SocialRecipeOperations(
    serverTellsRecipients: () => _invitationsGate.isOn,
    getCurrentUserId: _userIdGetter,
    getCurrentUserDisplayName: _displayNameGetter,
    getRecipes: _recipesGetter,
    // BUT-1785 root cause. `RecipeMemberManager` filters `r.isCollaborative`
    // and rebuilds with `type: recipe.type`, so it needs a writer that ACCEPTS
    // collaborative recipes. Bound to `updateRecipe` it reached
    // `personal_recipe_module.dart`, which returns false for them, and
    // add-member, remove-member and remove-group never once wrote.
    //
    // `saveRecipeForSocialModule` exists for precisely this and says so on its
    // own doc comment; `SocialRecipeModule` already uses it two bindings up.
    // The member-manager tests missed it by stubbing this seam to `true`.
    updateRecipe: saveRecipeForSocialModule,
    shareRecipe: _shareRecipe,
    createPersonalRecipe: createRecipeFrom,
    // BUT-1056: surface share-cap rejection from the RecipeSharingManager
    // path through the same error sink the UI already observes.
    onShareError: _setError,
    removeRecipientsFromOwnShares: _removeRecipientsFromOwnShares,
    ratingsRepository: _ratingsRepository,
    firestoreRepository: _firestoreRepository,
    analyticsService: _analyticsService,
    notificationService: _getNotificationService?.call(),
    userService: _userService,
    activityFeedService: _activityFeedService,
    commentsRepository: _commentsRepository,
    blockedUserFilter: _blockedUserFilter,
  );

  void _initializeLegacyInterfaces() {
    // Initialize legacy interfaces for backward compatibility
    personal = PersonalRecipeOperations(this);
    collaboration = CollaborationManagementModule(
      getRecipes: _recipesGetter,
      startSharing: (recipeId, socialData) =>
          _utilityOps.startSharing(recipeId, socialData),
      stopSharing: unshareRecipe,
      getOwnerDisplayName: _displayNameGetter,
      permissionService: _permissionService,
    );

    social = _buildSocialOperations();
  }

  bool _areModulesInitialized() => _modulesInitialized;

  /// Fetch all user recipes using cursor-based pagination (no cap).
  @override
  Future<List<Recipe>> fetchAllUserRecipes(String userId) async {
    return await _personalModule.fetchAllUserRecipes(userId);
  }

  List<Recipe> get recipes =>
      _cachedUnmodifiable ??= List.unmodifiable(_recipes);
  List<Recipe> get personalRecipes =>
      _cachedPersonal ??= recipes.where((r) => r.isPersonal).toList();

  /// The recipes the user owns, shared or not: the ones this app keeps tagged.
  List<Recipe> get ownRecipes {
    final me = currentUserId;
    return [
      for (final r in recipes)
        if (!r.isReadOnlyCopy &&
            (r.isPersonal || (me != null && r.ownerUid == me)))
          r,
    ];
  }

  /// [recipes] and then the ones the user is invited to (BUT-2660). For
  /// reading and showing only: an invited recipe is its owner's, so nothing
  /// that saves, shares, exports or counts the user's own reads this.
  List<Recipe> get libraryRecipes => _invited.libraryOver(recipes);

  List<Recipe> get collaborativeRecipes =>
      _cachedCollaborative ??= recipes.where((r) => r.isCollaborative).toList();

  bool get hasRecipes => _recipes.isNotEmpty;
  bool get isInitialized => _isInitialized;
  bool get isLoading => _isLoading;
  String? get error => _error;
  bool get hasError => _error != null;
  String? get lastError => _error; // Legacy property

  String? get currentUserId => _authRepository.currentUserId;
  // BUT-2009: every social writer below this service reads its name here, so
  // it is the profile name — never the Google/Apple account name.
  String? get currentUserDisplayName =>
      AttributionSource(userService: () => _userService).displayName;
  bool get isSyncing {
    try {
      return _cacheModule.isSyncing;
    } catch (_) {
      // Module not yet initialized
      return false;
    }
  }

  bool get hasPendingWrites {
    try {
      return _cacheModule.hasPendingWrites;
    } catch (_) {
      return false;
    }
  }

  bool get isFromCache {
    try {
      return _cacheModule.isFromCache;
    } catch (_) {
      return false;
    }
  }

  /// BUT-1252: Self-contained — calls [notifyListeners] itself at the end. The
  /// cache module therefore skips its own notify (it notifies only when
  /// its direct callback is null — see RecipeCacheModule._updateCachedRecipe),
  /// so the listener signal fires exactly once. This keeps the mutation and the
  /// signal in one place and guarantees the O(1) index is rebuilt for the
  /// freshly-mutated [_recipes].
  void _handleDirectRecipeUpdate(Recipe recipe) {
    final existingIndex = _recipes.indexWhere((r) => r.id == recipe.id);
    if (existingIndex >= 0) {
      _recipes[existingIndex] = recipe;
    } else {
      _recipes.add(recipe);
    }
    AppLogger.debug('📝 Direct recipe update: ${recipe.title}');
    notifyListeners();
  }

  void _handleRecipesLoaded(List<Recipe> recipes) {
    takeRecipes(_recipes, recipes);
    notifyListeners();
  }

  /// BUT-1252: Self-contained — see [_handleDirectRecipeUpdate].
  void _handleDirectRecipeRemoval(String recipeId) {
    _recipes.removeWhere((r) => r.id == recipeId);
    AppLogger.debug('🗑️ Direct recipe removal: $recipeId');
    notifyListeners();
  }

  /// Public getter for firestore instance (for legacy interfaces)
  @override
  FirebaseFirestore get firestore => _firestore;
  Future<void> initialize() async {
    // Early return guard to prevent double initialization
    if (_isInitialized) {
      return;
    }

    final generation = _generation;
    try {
      AppLogger.info(
        '🔄 [UnifiedRecipeService.initialize] Starting initialization (early return guard active)...',
      );
      _initializing = true;
      _isLoading = true;
      notifyListeners();

      // Firestore settings are configured early in main.dart bootstrap
      // (before any DI modules run) to avoid microtask queue races.

      // Wait for modules to be initialized if not already
      if (!_areModulesInitialized()) {
        await Future.delayed(const Duration(milliseconds: 50));
        if (generation != _generation) return;
        if (!_areModulesInitialized()) {
          AppLogger.warning('Modules not initialized, initializing now...');
          _initializeModules();
        }
      }

      // Initialize cache and load cached recipes
      final cachedRecipes = await _cacheModule.initializeCache();
      if (generation != _generation) return;
      _recipes.clear();
      _recipes.addAll(cachedRecipes);

      // Listen to auth state changes with error handling
      _authSubscription = _authRepository.authStateChanges().listen(
        (user) {
          try {
            AppLogger.info(
              '🔔 [UnifiedRecipeService] Auth state listener fired - User: ${user?.uid ?? "NULL"}',
            );
            _handleAuthStateChange(user?.uid);
          } catch (e) {
            AppLogger.error(
              '❌ [UnifiedRecipeService] Auth state listener error: $e',
            );
          }
        },
        onError: (error) {
          AppLogger.error(
            '❌ [UnifiedRecipeService] Auth state stream error: $error',
          );
        },
      );
      AppLogger.success(
        '✅ [UnifiedRecipeService] Auth state listener registered',
      );

      // Start Firebase sync if authenticated
      if (_authRepository.currentUser != null) {
        await _cacheModule.startFirebaseSync();
        if (generation != _generation) return;

        // BUG-003 FIX: On web, cache is stubbed so we load directly from Firebase
        if (kIsWeb) {
          final userId = _authRepository.currentUserId;
          if (userId != null) {
            await loadWebRecipesBounded(userId);
            if (generation != _generation) return;
          }
        } else {
          // BUT-198: startFirebaseSync returns immediately (listeners + background fetch).
          // Cache was already loaded earlier in initialize(), real-time listeners
          // will push updates as they arrive — no blocking reload needed.
          AppLogger.info(
            '📦 Firebase sync started, serving ${_recipes.length} cached recipes',
          );
        }
      }

      _watchInvited(currentUserId);
      _isInitialized = true;
      _isLoading = false;
      _initializing = false;
      AppLogger.success('✅ UnifiedRecipeService initialized');
      notifyListeners();
    } catch (e, stackTrace) {
      AppLogger.error(
        '❌ [UnifiedRecipeService] Initialization failed: $e\n$stackTrace',
      );
      if (generation == _generation) {
        _initializing = false;
        _setError(AppLocale.current.errorCouldNotLoadRecipes);
        _isLoading = false;
        notifyListeners();
      }
      rethrow; // CRITICAL: Propagate failure to bootstrap system
    }
  }

  /// BUT-1360: Web-only cold-start recipe load, bounded so loading can never
  /// hang forever.
  ///
  /// On web the local cache is stubbed, so [initialize] loads recipes via a
  /// one-shot `.get()` (`fetchUserRecipes`). The Firestore JS SDK won't serve
  /// that `.get()` from a cold cache without `Source.cache`, so an offline
  /// cold-start would otherwise never resolve and `_isLoading` would stay true
  /// (the skeleton list spins indefinitely). This bounds the fetch with a
  /// timeout and absorbs any failure locally: on timeout/error we keep whatever
  /// recipes are already loaded rather than rethrowing (which would fail
  /// bootstrap) or spinning. A successful fetch resolves well
  /// within the timeout, and its recipes go into the list.
  ///
  /// Extracted and made visible for testing because the `kIsWeb` branch in
  /// [initialize] can't run in the Dart VM; this lets the "loading never hangs"
  /// contract be unit-proven via the injectable repository seam.
  @visibleForTesting
  Future<void> loadWebRecipesBounded(String userId) async {
    try {
      final generation = _generation;
      final firebaseRecipes = await _getRecipeRepository()
          .fetchUserRecipes(userId)
          .timeout(webRecipeFetchTimeout);
      if (generation != _generation) return;
      // Fewer than the list may already hold, so they are put into it.
      takeRecipes(_recipes, firebaseRecipes);
      AppLogger.info(
        '📦 [Web] Loaded ${firebaseRecipes.length} recipes directly from Firebase',
      );
    } on TimeoutException {
      AppLogger.warning(
        '⏱️ [Web] Recipe fetch timed out after '
        '${webRecipeFetchTimeout.inSeconds}s — serving '
        '${_recipes.length} already-loaded recipes; loading will resolve',
      );
    } catch (e) {
      AppLogger.warning(
        '⚠️ [Web] Recipe fetch failed: $e — serving '
        '${_recipes.length} already-loaded recipes; loading will resolve',
      );
    }
  }

  /// The stored page text of the signed-in user's own recipe [recipeId], or
  /// null when there is none ([RecipeRepository.readSourceText]).
  Future<String?> readSourceText(String recipeId) async {
    final text = await _getRecipeRepository().readSourceText(recipeId);
    if (text != null && text.isNotEmpty) {
      // Measurement must never cost the owner the text they asked for.
      unawaited(
        Future.sync(_analyticsService.logRecipeOriginalTextRead).catchError(
          (Object e) => AppLogger.warning(
            'recipe_original_text_read not logged: ${e.runtimeType}',
          ),
        ),
      );
    }
    return text;
  }

  /// Deletes the stored page text of the signed-in user's own recipe
  /// [recipeId]; false when the delete failed
  /// ([RecipeRepository.deleteSourceText]).
  ///
  /// The device's copy loses the text first, so a write of the recipe still
  /// waiting in the queue does not write it back after the delete.
  Future<bool> deleteSourceText(String recipeId) async {
    final userId = currentUserId;
    final queue = _tryGetOfflineService();
    if (userId != null && queue != null && queue.isInitialized) {
      try {
        await queue.userStorage.clearQueuedSourceText(recipeId, userId);
      } catch (e) {
        AppLogger.warning(
          'Queued page text not cleared for $recipeId: ${e.runtimeType}',
        );
      }
    }
    return _getRecipeRepository().deleteSourceText(recipeId);
  }

  Future<String?> createPersonalRecipe({
    required String title,
    String description = '',
    List<String> ingredients = const [],
    List<String> instructions = const [],
    List<String> imageUrls = const [],
    String mealType = 'Middag',
    int? portions,
    int? timeMinutes,
    double? rating,
    List<String>? personalTagIds,
    String? sourceUrl,
    bool isOwnerCopy = false,
  }) async => _personalCrud.createPersonalRecipe(
    title: title,
    description: description,
    ingredients: ingredients,
    instructions: instructions,
    imageUrls: imageUrls,
    mealType: mealType,
    portions: portions,
    timeMinutes: timeMinutes,
    rating: rating,
    personalTagIds: personalTagIds,
    sourceUrl: sourceUrl,
    isOwnerCopy: isOwnerCopy,
  );

  @override
  Future<String?> createRecipeFrom(Recipe draft) async =>
      _personalCrud.createPersonalRecipeFrom(draft);

  @override
  Future<void> saveRecipeRaw(Recipe recipe) async =>
      _personalCrud.saveRecipeRaw(recipe);

  @override
  Future<void> saveRetagged(Recipe recipe) async {
    if (_isOnlyInvited(recipe.id)) {
      throw StateError('An invited recipe is not saved as ${recipe.id}');
    }
    await _personalCrud.saveRetagged(recipe);
  }

  @override
  Future<bool> updateRecipe(Recipe updatedRecipe) async {
    // Also when the caller built the recipe anew and lost its invitation: it
    // would be saved as a recipe of the user's own, under the owner's id.
    if (_isOnlyInvited(updatedRecipe.id)) {
      _setError(AppLocale.current.errorCanOnlyUpdatePersonalRecipes);
      return false;
    }
    return _personalCrud.updateRecipe(updatedRecipe);
  }

  bool _isOnlyInvited(String recipeId) =>
      _recipeById[recipeId] == null && _invited.byId(recipeId) != null;

  /// Saves the user's own tags as [updated] has them: on their copy of a recipe
  /// they are invited to (BUT-2660), else on the recipe.
  Future<bool> savePersonalTags(Recipe updated) => updated.invitation == null
      ? updateRecipe(updated)
      : _invited.setPersonalTags(updated);

  @override
  Future<bool> deleteRecipe(String recipeId) async {
    // An invited recipe is its owner's. Deleting it here would find nothing to
    // delete but still take the dish out of the user's weeks.
    if (_isOnlyInvited(recipeId)) {
      _setError(AppLocale.current.errorCouldNotDeleteRecipe);
      return false;
    }
    return _personalCrud.deleteRecipe(recipeId);
  }

  /// Save a recipe from the social module - handles both personal and collaborative types.
  /// Unlike [updateRecipe], this does not reject collaborative recipes.
  Future<bool> saveRecipeForSocialModule(Recipe recipe) async =>
      _utilityOps.saveRecipeForSocialModule(recipe);
  Future<String?> createCollaborativeRecipe({
    required String title,
    required List<String> memberIds,
    String description = '',
    List<String> ingredients = const [],
    List<String> instructions = const [],
    List<String> imageUrls = const [],
    String mealType = 'Middag',
    int? portions,
    int? timeMinutes,
    double? rating,
    List<String>? personalTagIds,
    String? sourceUrl,
    String? descriptionCollaborative,
    bool allowGuestViewing = false,
    bool allowMemberInvites = true,
    List<String>? categoryIds,

    /// The recipe the shared one is made from (BUT-2599).
    RecipeCore? contentFrom,
  }) async {
    // BUT-1797: `categoryIds` was accepted here and silently dropped, so the app
    // forgot which group you picked the moment you tapped share — which is why
    // un-sharing a group could never take the recipe back from anyone. It now
    // reaches the document, and carries the grant provenance with it.
    final recipeId = await _socialModule.createCollaborativeRecipe(
      title: title,
      ingredients: ingredients,
      instructions: instructions,
      initialMembers: memberIds,
      description: description,
      portions: portions,
      cookingTime: timeMinutes,
      personalTagIds: personalTagIds,
      categoryIds: categoryIds,
      contentFrom:
          contentFrom ??
          RecipeCore(
            title: title,
            description: description,
            ingredients: ingredients,
            instructions: instructions,
            mealType: mealType,
            sourceUrl: sourceUrl,
          ),
    );

    // Note: Recipe is already added to _recipes in saveRecipeForSocialModule
    // No need to add it again here

    return recipeId;
  }

  Future<bool> addMemberToRecipe(
    String recipeId,
    String userId,
    ResourcePermission permission,
  ) async {
    return await _socialModule.addMemberToRecipe(recipeId, userId, permission);
  }

  Future<bool> removeMemberFromRecipe(String recipeId, String userId) async {
    return await _socialModule.removeMemberFromRecipe(recipeId, userId);
  }

  /// Remove all sharing from a recipe (revoke all members, mark non-collaborative)
  Future<bool> unshareRecipe(String recipeId) async {
    return await _socialModule.unshareRecipe(recipeId);
  }

  Future<bool> updateMemberPermission(
    String recipeId,
    String userId,
    ResourcePermission permission,
  ) async {
    return await _socialModule.updateMemberPermission(
      recipeId,
      userId,
      permission,
    );
  }

  @override
  Future<bool> updateRecipeContent({
    required String recipeId,
    String? title,
    String? description,
    List<String>? ingredients,
    List<String>? instructions,
    List<String>? imageUrls,
    String? mealType,
    int? portions,
    int? timeMinutes,
    double? rating,
    List<String>? personalTagIds,
    String? sourceUrl,
  }) async =>
      await updateRecipeContentOutcome(
        recipeId: recipeId,
        title: title,
        description: description,
        ingredients: ingredients,
        instructions: instructions,
        imageUrls: imageUrls,
        mealType: mealType,
        portions: portions,
        timeMinutes: timeMinutes,
        rating: rating,
        personalTagIds: personalTagIds,
        sourceUrl: sourceUrl,
      ) ==
      RecipeUpdateOutcome.saved;

  @override
  Future<RecipeUpdateOutcome> updateRecipeContentOutcome({
    required String recipeId,
    String? title,
    String? description,
    List<String>? ingredients,
    List<String>? instructions,
    List<String>? imageUrls,
    String? mealType,
    int? portions,
    int? timeMinutes,
    double? rating,
    List<String>? personalTagIds,
    String? sourceUrl,
  }) async => _utilityOps.updateRecipeContentOutcome(
    recipeId: recipeId,
    currentUserId: currentUserId,
    currentUserDisplayName: currentUserDisplayName,
    updateRecipe: _personalCrud.updateRecipeOutcome,
    title: title,
    description: description,
    ingredients: ingredients,
    instructions: instructions,
    imageUrls: imageUrls,
    mealType: mealType,
    portions: portions,
    timeMinutes: timeMinutes,
    rating: rating,
    personalTagIds: personalTagIds,
    sourceUrl: sourceUrl,
  );

  // Ingredient operations (delegated to content helper)
  @override
  Future<bool> addIngredient(String recipeId, String ingredient) async =>
      _contentOps.addIngredient(recipeId, ingredient);

  @override
  Future<bool> updateIngredient(
    String recipeId,
    int index,
    String newIngredient,
  ) async => _contentOps.updateIngredient(recipeId, index, newIngredient);

  /// Ångra after an ingredient swap: the line and its structured entry as
  /// they were.
  Future<bool> restoreIngredient(
    String recipeId,
    int index,
    String line,
    RecipeIngredient? entry,
  ) async => _contentOps.restoreIngredient(recipeId, index, line, entry);

  @override
  Future<bool> removeIngredient(String recipeId, int index) async =>
      _contentOps.removeIngredient(recipeId, index);

  // Instruction operations (delegated to content helper)
  @override
  Future<bool> addInstruction(String recipeId, String instruction) async =>
      _contentOps.addInstruction(recipeId, instruction);

  @override
  Future<bool> updateInstruction(
    String recipeId,
    int index,
    String newInstruction,
  ) async => _contentOps.updateInstruction(recipeId, index, newInstruction);

  @override
  Future<bool> removeInstruction(String recipeId, int index) async =>
      _contentOps.removeInstruction(recipeId, index);

  /// Toggle favorite status for a recipe.
  /// Performs optimistic update via copyWith + updateRecipe.
  ///
  /// BUT-803 (PA9): emits `recipe_favorited` so favoriting becomes visible in
  /// analytics. `recipe_id` is hashed by the repository's PII gate; `action`
  /// is `'add'` or `'remove'`. Fire-and-forget so a logging failure cannot
  /// fail the actual toggle.
  ///
  /// [fallbackRecipe]: when the recipe is not in the in-memory cache (e.g. a
  /// shared/collaborative recipe opened via deep link, or one freshly created
  /// before sync settles), [getRecipeById] returns null. Without a fallback the
  /// toggle silently bailed and the heart bounced back in the UI. Callers that
  /// already hold the Recipe should pass it so the change can still persist.
  Future<bool> toggleFavorite(
    String recipeId,
    bool isFavorite, {
    Recipe? fallbackRecipe,
  }) async {
    final recipe =
        getRecipeById(recipeId) ?? _invited.byId(recipeId) ?? fallbackRecipe;
    if (recipe == null) return false;
    final result = recipe.invitation == null
        ? await updateRecipe(recipe.copyWith(isFavorite: isFavorite))
        : await _invited.setFavorite(recipe, isFavorite: isFavorite);
    if (result) {
      AnalyticsService.tryLog(
        AnalyticsEvents.recipeFavorited,
        parameters: <String, Object>{
          'recipe_id': recipeId,
          'action': isFavorite ? 'add' : 'remove',
        },
      );
    }
    return result;
  }

  /// Legacy createRecipe method
  @override
  Future<String?> createRecipe({
    required String title,
    required String description,
    required List<String> ingredients,
    required List<String> instructions,
    required List<String> imageUrls,
    required String mealType,
    int? portions,
    int? timeMinutes,
    double? rating,
    List<String>? personalTagIds,
    String? sourceUrl,
  }) async {
    return await createPersonalRecipe(
      title: title,
      description: description,
      ingredients: ingredients,
      instructions: instructions,
      imageUrls: imageUrls,
      mealType: mealType,
      portions: portions,
      timeMinutes: timeMinutes,
      rating: rating,
      personalTagIds: personalTagIds,
      sourceUrl: sourceUrl,
    );
  }

  /// Legacy deleteRecipeById method
  Future<RecipeOperationResult> deleteRecipeById(String id) async {
    final success = await deleteRecipe(id);
    if (success) {
      return RecipeOperationResult.success();
    } else {
      return RecipeOperationResult.failure(
        _error ?? AppLocale.current.errorCouldNotDeleteRecipe,
      );
    }
  }

  /// Legacy refresh method (delegated to utility helper)
  Future<void> refresh() async {
    _watchInvited(currentUserId);
    await _utilityOps.refresh();
  }

  void _watchInvited(String? userId) {
    if (userId == null) {
      _invited.stop();
      _sentInvitations.stop();
    } else {
      _invited.watch(userId);
    }
  }

  /// Whom the user has invited to [recipeId], a recipe of their own
  /// (BUT-2660). Always empty for one they are invited to: they are not told
  /// who else is (Malin 2026-12-23).
  Stream<SentRecipeInvitations> watchSentInvitations(String recipeId) {
    final userId = currentUserId;
    return userId == null || _isOnlyInvited(recipeId)
        ? Stream.value(const SentRecipeInvitations())
        : _sentInvitations.forRecipe(userId, recipeId);
  }

  /// Invites to [recipeId], a recipe of the user's own (BUT-2660).
  Future<SendRecipeInvitationsResult> sendRecipeInvitations({
    required String recipeId,
    List<String> userIds = const [],
    List<RecipeInviteGroup> groups = const [],
    String? message,
  }) => _sentInvitations.send(
    recipeId: recipeId,
    userIds: userIds,
    groups: groups,
    message: message,
  );

  /// Takes back [userId]'s invitation, waiting or accepted.
  Future<void> withdrawRecipeInvitation({
    required String recipeId,
    required String userId,
  }) => _sentInvitations.withdraw(recipeId: recipeId, userId: userId);

  /// Takes back what still waits for an answer in a group.
  Future<void> withdrawRecipeGroupInvitation({
    required String recipeId,
    required String groupId,
  }) => _sentInvitations.withdrawGroup(recipeId: recipeId, groupId: groupId);

  Recipe? getRecipeById(String id) {
    return _recipeById[id];
  }

  /// The recipe a week or a cook event means by [id]: the user's own, else the
  /// one they are invited to, else the one they kept when the invitation to
  /// [id] ended (BUT-2660). For reading and showing only; the recipe found can
  /// have another id.
  Recipe? libraryRecipeById(String id) =>
      _recipeById[id] ?? _invited.byId(id) ?? _keptByOriginalId[id];

  /// See [InvitedRecipeModule.whenHere].
  Future<Recipe?> awaitInvitedRecipe(
    String id, {
    bool firstReadOnly = false,
  }) => _invited.whenHere(id, firstReadOnly: firstReadOnly);

  /// The invited user leaves [recipe] and keeps nothing.
  Future<bool> leaveInvitedRecipe(Recipe recipe) => _invited.leave(recipe);

  /// Resolve a recipe that may belong to a friend. Returns a locally-cached
  /// recipe (the user's own) when present, otherwise reads the owner's doc via
  /// the repository (authorized by Firestore rules). Null = not visible to us.
  Future<Recipe?> fetchFriendRecipe({
    required String ownerId,
    required String recipeId,
  }) async {
    final cached = getRecipeById(recipeId);
    if (cached != null) return cached;
    return _getRecipeRepository().readSharedRecipe(
      ownerId: ownerId,
      recipeId: recipeId,
    );
  }

  // Optimistic local-only list mutations for undo delete support
  void optimisticRemove(String recipeId) {
    _recipes.removeWhere((r) => r.id == recipeId);
    notifyListeners();
  }

  /// Remove recipe and return its original index for position-aware restore.
  int optimisticRemoveWithIndex(String recipeId) {
    final index = _recipes.indexWhere((r) => r.id == recipeId);
    if (index >= 0) {
      _recipes.removeAt(index);
      notifyListeners();
    }
    return index;
  }

  void optimisticRestore(Recipe recipe) {
    _recipes.add(recipe);
    notifyListeners();
  }

  /// BUT-907: [recipe], restored from the trash on the server, back in the
  /// device cache and the list.
  Future<void> adoptRestoredRecipe(Recipe recipe) async {
    await _cacheModule.saveRecipeToCache(recipe);
    final index = _recipes.indexWhere((r) => r.id == recipe.id);
    if (index >= 0) {
      _recipes[index] = recipe;
    } else {
      _recipes.add(recipe);
    }
    notifyListeners();
  }

  /// Replace a recipe in the in-memory list without persisting.
  /// Used for optimistic UI updates with rollback on failure.
  void optimisticUpdate(Recipe updated) {
    final index = _recipes.indexWhere((r) => r.id == updated.id);
    if (index >= 0) {
      _recipes[index] = updated;
      notifyListeners();
    }
  }

  /// "Ta med nästa vecka" on the user's own recipe, or off it when [at] is
  /// null (BUT-2541). One write, and [recipes] shows it at once. False, with
  /// the recipe as it was, when the write is refused.
  Future<bool> setNextWeekAt(String recipeId, DateTime? at) async {
    final before = _recipeById[recipeId];
    if (before == null) return false;
    void show(DateTime? shown) {
      final now = _recipeById[recipeId];
      if (now == null) return;
      optimisticUpdate(
        now.copyWith(nextWeekAt: shown, updatedAt: now.updatedAt),
      );
    }

    show(at);
    try {
      await _getRecipeRepository().setNextWeekAt(recipeId, at);
      return true;
    } catch (e) {
      AppLogger.warning('Next week mark not written (${e.runtimeType})');
      show(before.nextWeekAt);
      return false;
    }
  }

  /// Insert recipe at a specific position for ordered restore after undo.
  /// Sync may have put the row back during the undo window. That copy is newer
  /// than the one held for the undo, so it stays and nothing is added.
  void optimisticRestoreAt(Recipe recipe, int index) {
    if (_recipes.any((r) => r.id == recipe.id)) return;
    _recipes.insert(index.clamp(0, _recipes.length), recipe);
    notifyListeners();
  }

  /// Find recipes by source URL for duplicate detection during import.
  Future<List<Recipe>> findBySourceUrl(String url) async {
    return await _getRecipeRepository().findBySourceUrl(url);
  }

  /// BUT-989 / BUT-1048: symmetric link/unlink delegated to
  /// [RecipeRelationsService]. Facade methods retained for backwards
  /// compatibility with existing callers; new tests should target the
  /// extracted service directly (mockable without the
  /// `implements Interface` noSuchMethod-on-concrete-method trap).
  late final RecipeRelationsService _relations = RecipeRelationsService(
    getRecipe: getRecipeById,
    updateRecipe: (recipe) async =>
        (await personal.updateUnifiedRecipe(recipe)).isSuccess,
  );

  Future<bool> linkRecipes(String aId, String bId) => _relations.link(aId, bId);

  Future<bool> unlinkRecipes(String aId, String bId) =>
      _relations.unlink(aId, bId);

  /// Find recipes by title for duplicate detection during import.
  Future<List<Recipe>> findByTitle(String title) async {
    return await _getRecipeRepository().findByTitle(title);
  }

  void clearError() {
    _error = null;
    // BUT-1252: error-only state change — _recipes is untouched, skip reindex.
    _notifyStateOnly();
  }

  void _handleAuthStateChange(String? userId) {
    // BUT-382: Skip redundant reload during initialize() — it already handles
    // cache loading and Firebase sync. The auth stream always fires on listen,
    // so without this guard the first event would trigger a full duplicate reload.
    if (_initializing && userId != null) {
      AppLogger.debug(
        '⏭️ Skipping auth handler reload during initialize() — already syncing',
      );
      return;
    }
    _watchInvited(userId);
    _authHandler.handleAuthStateChange(userId);
  }

  void _setError(String message) {
    _error = message.isEmpty ? null : message;
    // BUT-1252: error-only state change — _recipes is untouched, skip reindex.
    _notifyStateOnly();
  }

  /// Get service status for debugging
  Map<String, dynamic> getServiceStatus() {
    return {
      'initialized': _isInitialized,
      'loading': _isLoading,
      'error': _error,
      'recipeCount': _recipes.length,
      'personalCount': personalRecipes.length,
      'collaborativeCount': collaborativeRecipes.length,
      'cacheStatus': _areModulesInitialized()
          ? _cacheModule.getSyncStatus()
          : 'not initialized',
    };
  }

  /// See [RecipeCacheModule.stopLibraryCompletion].
  void stopLibraryCompletion() {
    if (_areModulesInitialized()) _cacheModule.stopLibraryCompletion();
  }

  /// Reset state for logout. Allows re-initialization for a new user session.
  /// Safe to call mid-operation — cancels subscriptions/timers first, then clears state.
  void resetForLogout() {
    _generation++;
    _initializing = false;
    if (_areModulesInitialized()) _authHandler.cancelInFlight();
    // Cancel subscriptions first to prevent callbacks during reset
    _authSubscription?.cancel();
    _authSubscription = null;

    // Note: _taggingFailureController kept open — broadcast stream, new listeners after re-login OK

    // Clear recipe state
    _recipes.clear();
    // Clear the id→recipe index too — resetForLogout does NOT route through
    // notifyListeners(), so _reindex() won't fire; without this the index would
    // retain the previous user's recipes and getRecipeById would leak them.
    _recipeById.clear();
    _keptByOriginalId.clear();
    _invited.stop();
    _sentInvitations.stop();
    _invalidateListCaches();
    _isInitialized = false;
    _isLoading = false;
    _error = null;
    _serviceAdapter = null;

    if (_areModulesInitialized()) {
      _cacheModule.dispose();
      _modulesInitialized = false;
    }

    _stateSubject.add(const RecipeStateLoading());
    AppLogger.info('UnifiedRecipeService reset for logout');
  }

  void dispose() {
    _generation++;
    if (_areModulesInitialized()) _authHandler.cancelInFlight();
    _authSubscription?.cancel();
    _invited.stop();
    _sentInvitations.stop();
    _queueSentSubscription?.cancel();
    _queueDroppedSubscription?.cancel();
    _taggingFailureController.close();
    _stateSubject.close();

    if (_areModulesInitialized()) {
      _cacheModule.dispose();
    }
  }
}
