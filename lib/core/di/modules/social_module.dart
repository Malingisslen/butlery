library;

import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/services/unified/modules/social_recipe/recipe_copy_sender.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:get_it/get_it.dart';

import 'package:butlery/core/di/home_household_from_locator.dart';
import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/core/di/portion_size_from_locator.dart';
import 'package:butlery/core/di/interfaces/di_module.dart';
import 'package:butlery/core/di/share_links_from_locator.dart';
import 'package:butlery/core/di/interfaces/service_health.dart';

import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/firestore_repository.dart';

import 'package:butlery/repositories/interfaces/user_repository.dart';
import 'package:butlery/repositories/firebase/firebase_user_repository.dart';
import 'package:butlery/repositories/interfaces/friends_repository.dart';
import 'package:butlery/repositories/firebase/firebase_friends_repository.dart';
import 'package:butlery/repositories/firebase/firebase_block_repository.dart';
import 'package:butlery/services/social/blocking/blocked_user_filter.dart';
import 'package:butlery/repositories/interfaces/comments_repository.dart';
import 'package:butlery/repositories/firebase/firebase_comments_repository.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_ownership_resolver.dart';
import 'package:butlery/repositories/interfaces/ratings_repository.dart';
import 'package:butlery/repositories/firebase/firebase_ratings_repository.dart';
import 'package:butlery/repositories/firebase/firebase_shared_recipe_repository.dart';
import 'package:butlery/repositories/interfaces/notifications_repository.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/repositories/interfaces/trash_repository.dart';
import 'package:butlery/services/unified/modules/service_adapters/recipe_service_adapter.dart';
import 'package:butlery/repositories/firebase/firebase_shared_menu_repository.dart';
import 'package:butlery/repositories/firebase/firebase_social_request_repository.dart';
import 'package:butlery/repositories/interfaces/deeplink_repository.dart';
import 'package:butlery/repositories/firebase/firebase_deeplink_repository.dart';
import 'package:butlery/repositories/interfaces/connectivity_repository.dart';
import 'package:butlery/repositories/firebase/firebase_connectivity_repository.dart';

import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/unified/operations/social_menu_operations.dart';
import 'package:butlery/services/social_recipe_service.dart';
import 'package:butlery/services/social/modules/recipe_share_request_module.dart';
import 'package:butlery/services/deep_link_service.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/unified/unified_menu_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/services/notifications/notification_service.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/family/own_allergen_share_mirror.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/social/profile_searchability_service.dart';
import 'package:butlery/services/nutrition/nutrition_service.dart';
import 'package:butlery/services/tagging/household_meaning_service.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/family/family_rating_service.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/repositories/firebase/firebase_household_repository.dart';
import 'package:butlery/core/di/modules/household_recipe_registrations.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/repositories/firebase/firebase_diner_profile_repository.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/interfaces/household_allergen_share_repository.dart';
import 'package:butlery/repositories/firebase/firebase_household_allergen_share_repository.dart';
import 'package:butlery/repositories/interfaces/family_rating_repository.dart';
import 'package:butlery/repositories/firebase/firebase_family_rating_repository.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/group_shared_content_service.dart';
import 'package:butlery/repositories/interfaces/group_shared_content_repository.dart';
import 'package:butlery/repositories/firebase/firebase_group_shared_content_repository.dart';
import 'package:butlery/services/unified/modules/social_recipe/social_recipe_coordinator.dart';
import 'package:butlery/services/unified/modules/social_menu/social_menu_coordinator.dart';
import 'package:butlery/services/unified/modules/social_shopping/social_shopping_coordinator.dart';
import 'package:butlery/repositories/firebase/firebase_shared_shopping_repository.dart';
import 'package:butlery/services/realtime/realtime_menu_service.dart';
import 'package:butlery/core/cache/json_cache_helper.dart';
import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/models/recipe_unified.dart';

import 'package:butlery/repositories/interfaces/cook_snap_repository.dart';
import 'package:butlery/repositories/firebase/firebase_cook_snap_repository.dart';
import 'package:butlery/services/cook_snap_links.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/services/image_picker_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';

import 'package:butlery/repositories/interfaces/activity_event_repository.dart';
import 'package:butlery/repositories/firebase/firebase_public_recipe_repository.dart';
import 'package:butlery/repositories/interfaces/public_recipe_repository.dart';
import 'package:butlery/services/recipe/public_recipe_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/repositories/firebase/firebase_activity_event_repository.dart';
import 'package:butlery/services/social/activity_feed_service.dart';

import 'package:butlery/repositories/firebase/firebase_report_repository.dart';
import 'package:butlery/services/moderation/moderation_appeals_service.dart';
import 'package:butlery/services/moderation/pool_moderation_service.dart';
import 'package:butlery/services/moderation/report_outcomes_service.dart';
import 'package:butlery/services/moderation/report_service.dart';
import 'package:butlery/services/moderation/content_filter_service.dart';
import 'package:butlery/repositories/firebase/friends/incoming_invitations.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';
import 'package:butlery/core/di/modules/core_module.dart';
import 'package:butlery/core/di/modules/content_module.dart';
import 'package:butlery/core/di/service_roles_registration.dart';
import 'package:butlery/core/constants/firestore_collections.dart';

class SocialModule implements DIModule {
  @override
  String get name => 'Social';

  @override
  List<Type> get dependencies => [CoreModule, ContentModule];

  @override
  List<Type> get provides => [
    UserRepository,
    UserService,
    FriendsRepository,
    FirebaseSocialRequestRepository,
    IncomingInvitations,
    UnifiedFriendsService,
    CommentsRepository,
    RatingsRepository,
    SocialRecipeService,
    RecipeShareRequestModule,
    DeepLinkRepository,
    DeepLinkService,
    ConnectivityRepository,
    ConnectivityMonitoringService,
    SocialMenuOperations,
    GroupSharedContentRepository,
    GroupSharedContentService,
    // Social coordinators for shared content (Issue #014)
    SocialRecipeCoordinator,
    SocialMenuCoordinator,
    SocialShoppingCoordinator,
    CookSnapRepository,
    CookSnapService,
    ActivityEventRepository,
    ActivityFeedService,
    PublicRecipeRepository,
    PublicRecipeService,
    FirebaseReportRepository,
    ReportService,
    ReportOutcomesService,
    ModerationAppealsService,
    PoolModerationService,
    ContentFilterService,
    FirebaseBlockRepository,
    BlockedUserFilter,
    HouseholdService,
    HouseholdRepository,
    DinerProfileRepository,
    HouseholdAllergenShareRepository,
    FamilyRatingRepository,
    HouseholdRosterService,
    FamilyRatingService,
    NutritionService,
  ];

  @override
  int get priority => 20;

  @override
  Future<void> configureUserScope(GetIt container) async {
    final app = GetIt.instance;

    // UserService is in app scope (needed by AuthWrapper before login)

    // BUT-2660: one listener for list and recipe invitations.
    container.registerLazySingleton<IncomingInvitations>(
      () => IncomingInvitations(
        firestore: app<FirestoreRepository>().firestore,
        recipeInvitationsOn: () =>
            container.isRegistered<RecipeInvitationsGate>() &&
            container<RecipeInvitationsGate>().isOn,
      ),
    );

    container.registerLazySingleton<UnifiedFriendsService>(
      () => UnifiedFriendsService(
        firestoreRepository: app<FirestoreRepository>(),
        authRepository: app<AuthRepository>(),
        permissionService: app<PermissionService>(),
        userService: app<UserService>(),
        blockRepository: app<FirebaseBlockRepository>(),
        generateShortUrl: shortUrlFromLocator,
        auditRepository: app<FirebaseAuditRepository>(),
        getNotificationService: () => app.isRegistered<NotificationService>()
            ? app<NotificationService>()
            : null,
        getAnalyticsService: () => app.isRegistered<AnalyticsService>()
            ? app<AnalyticsService>()
            : null,
        incomingInvitations: container<IncomingInvitations>(),
      ),
      dispose: (s) => s.dispose(),
    );
    registerFriendsServiceRoles(container);

    // BUT-2525: user scope, because it holds the user's own save counts.
    container.registerLazySingleton<PublicRecipeRepository>(
      () => FirebasePublicRecipeRepository(
        authRepository: app<AuthRepository>(),
      ),
    );
    container.registerLazySingleton<PublicRecipeService>(
      () => PublicRecipeService(
        repository: container<PublicRecipeRepository>(),
        currentUserId: () => app<PermissionService>().currentUserId,
      ),
    );

    final householdLinks = householdLinksFromLocator();

    container.registerLazySingleton<HouseholdService>(
      () => HouseholdService(
        friendsService: container<UnifiedFriendsService>(),
        userService: app<UserService>(),
        links: householdLinks,
      ),
    );

    container.registerLazySingleton<HouseholdRepository>(
      () => FirebaseHouseholdRepository(
        authRepository: container<AuthRepository>(),
        homeHouseholdFor: homeHouseholdFromProfile(container),
      ),
    );

    HouseholdRecipeRegistrations.register(container);

    container.registerLazySingleton<NutritionService>(
      () => NutritionService(
        householdRepository: container<HouseholdRepository>(),
        currentUserId: householdLinks.currentUserId,
        portionSize: portionSizeFromProfile(container),
        meanings: () async =>
            await ServiceLocator.tryGet<HouseholdMeaningService>()
                ?.meaningsForTagging() ??
            const {},
      ),
      dispose: (s) => s.dispose(),
    );

    container.registerLazySingleton<DinerProfileRepository>(
      () => FirebaseDinerProfileRepository(
        authRepository: container<AuthRepository>(),
        householdRepository: container<HouseholdRepository>(),
      ),
    );

    // The audit repository is not optional here the way it is for the siblings:
    // without it `logPermissionCheck` persists nothing, and these rows are the
    // only record of a share that outlives its own deletion.
    container.registerLazySingleton<HouseholdAllergenShareRepository>(
      () => FirebaseHouseholdAllergenShareRepository(
        authRepository: container<AuthRepository>(),
        householdRepository: container<HouseholdRepository>(),
        auditRepository: container<FirebaseAuditRepository>(),
      ),
    );

    container.registerLazySingleton<FamilyRatingRepository>(
      () => FirebaseFamilyRatingRepository(
        authRepository: container<AuthRepository>(),
        householdRepository: container<HouseholdRepository>(),
      ),
    );

    container.registerLazySingleton<HouseholdRosterService>(
      () => HouseholdRosterService(
        householdRepository: container<HouseholdRepository>(),
        dinerProfileRepository: container<DinerProfileRepository>(),
        userService: app<UserService>(),
      ),
    );

    container.registerLazySingleton<FamilyRatingService>(
      () => FamilyRatingService(
        ratings: container<FamilyRatingRepository>(),
        recipeService: container<UnifiedRecipeService>(),
        authRepository: app<AuthRepository>(),
        firestoreRepository: app<FirestoreRepository>(),
      ),
    );

    container.registerLazySingleton<SocialRecipeService>(
      () => SocialRecipeService(
        userService: container<UserService>(),
        permissionService: app<PermissionService>(),
        sharedRecipeRepository: app<FirebaseSharedRecipeRepository>(),
        getShoppingService: () => app.isRegistered<UnifiedShoppingService>()
            ? app<UnifiedShoppingService>()
            : null,
      ),
    );

    container.registerLazySingleton<RecipeShareRequestModule>(
      () => RecipeShareRequestModule(
        socialRequestRepository: app<FirebaseSocialRequestRepository>(),
        permissionService: app<PermissionService>(),
        userService: container<UserService>(),
        getRecipeCoordinator: () => container<SocialRecipeCoordinator>(),
        getNotificationService: () =>
            container.isRegistered<NotificationService>()
            ? container<NotificationService>()
            : null,
      ),
    );

    container.registerLazySingleton<SocialRecipeCoordinator>(() {
      final authRepo = app<AuthRepository>();
      final userService = container<UserService>();
      final recipeService = container<UnifiedRecipeService>();
      return SocialRecipeCoordinator(
        getCacheHelper: () => app<JsonCacheHelper>(),
        getCurrentUserId: () => authRepo.currentUserId,
        getCurrentUserDisplayName: () =>
            (userService.currentUserProfile?.displayName).orEmpty(),
        setError: (error) =>
            AppLogger.error('SocialRecipeCoordinator error: $error'),
        notifyListeners: () {},
        getRecipe: (id) async => recipeService.getRecipeById(id),
        saveRecipe: (recipe) async =>
            await recipeService.saveRecipeForSocialModule(recipe),
        serviceAdapter: RecipeServiceAdapter(
          recipeRepository: app<RecipeRepository>(),
          trashRepository: app<TrashRepository>(),
          commentsRepository: app.isRegistered<CommentsRepository>()
              ? app<CommentsRepository>()
              : null,
          ratingsRepository: app.isRegistered<RatingsRepository>()
              ? app<RatingsRepository>()
              : null,
          notificationsRepository: app.isRegistered<NotificationsRepository>()
              ? app<NotificationsRepository>()
              : null,
        ),
        sharedRecipeRepository: app<FirebaseSharedRecipeRepository>(),
        findFriendGroup: (groupId) =>
            container<UnifiedFriendsService>().getCategoryByIdInternal(groupId),
        filterShareRecipients: shareRecipientsFromLocator,
        copySender:
            container.isRegistered<RecipeInvitationsGate>() &&
                container.isRegistered<InvitedRecipeRepository>()
            ? RecipeCopySender(
                gate: container<RecipeInvitationsGate>(),
                repository: () => container<InvitedRecipeRepository>(),
                getRecipe: (id) async => recipeService.getRecipeById(id),
                findFriendGroup: (groupId) => container<UnifiedFriendsService>()
                    .getCategoryByIdInternal(groupId),
                currentUserId: () => authRepo.currentUserId,
              )
            : null,
      );
    });

    container.registerLazySingleton<SocialMenuCoordinator>(() {
      final authRepo = app<AuthRepository>();
      final userService = container<UserService>();
      final menuService = container<UnifiedMenuService>();
      final firestoreRepo = app<FirestoreRepository>();
      return SocialMenuCoordinator(
        getCurrentUserId: () => authRepo.currentUserId,
        getCurrentUserDisplayName: () =>
            (userService.currentUserProfile?.displayName).orEmpty(),
        setError: (error) =>
            AppLogger.error('SocialMenuCoordinator error: $error'),
        notifyListeners: () {},
        userService: userService,
        getMenu: (id) async => menuService.getMenuById(id)?.menuSnapshot,
        saveMenu: (Map<String, List<Recipe>> menu) async {
          try {
            final userId = authRepo.currentUserId;
            final displayName = (userService.currentUserProfile?.displayName)
                .orEmpty();
            if (userId == null) return null;
            final sharedMenu = SharedMenu.create(
              sharedByUserId: userId,
              sharedByDisplayName: displayName,
              sharedToUserIds: [],
              shareMessage: null,
              menuTitle: 'Importerad meny',
              menuSnapshot: menu,
            );
            final menuData = sharedMenu.toFirestore();
            final docRef = await firestoreRepo.firestore
                .collection(FirestoreCollections.menus)
                .add(menuData);
            return docRef.id;
          } catch (e) {
            AppLogger.error('Failed to save imported menu: $e');
            return null;
          }
        },
        menuService: menuService,
        getRealtimeMenuService: () => container<RealtimeMenuService>(),
        cacheHelper: app<JsonCacheHelper>(),
        filterShareRecipients: shareRecipientsFromLocator,
      );
    });

    container.registerLazySingleton<SocialShoppingCoordinator>(() {
      final authRepo = app<AuthRepository>();
      final userService = container<UserService>();
      final shoppingService = container<UnifiedShoppingService>();
      return SocialShoppingCoordinator(
        getCurrentUserId: () => authRepo.currentUserId,
        getCurrentUserDisplayName: () =>
            (userService.currentUserProfile?.displayName).orEmpty(),
        setError: (error) =>
            AppLogger.error('SocialShoppingCoordinator error: $error'),
        notifyListeners: () {},
        userService: userService,
        getShoppingList: (id) async =>
            shoppingService.lists.where((l) => l.id == id).firstOrNull,
        saveShoppingList: (list) async {
          AppLogger.warning(
            'SocialShoppingCoordinator.saveShoppingList called unexpectedly',
          );
          return null;
        },
        serviceAdapter: ShoppingListServiceAdapter(
          shoppingService: shoppingService,
        ),
        sharedShoppingRepository: app<FirebaseSharedShoppingRepository>(),
        cacheHelper: app<JsonCacheHelper>(),
        filterShareRecipients: shareRecipientsFromLocator,
      );
    });

    container.registerLazySingleton<SocialMenuOperations>(
      () => SocialMenuOperations(
        firestore: app<FirestoreRepository>().firestore,
        friendsService: container<UnifiedFriendsService>(),
        permissionService: app<PermissionService>(),
        userService: app<UserService>(),
        filterShareRecipients: shareRecipientsFromLocator,
      ),
    );
  }

  @override
  Future<void> configure(GetIt container) async {
    try {
      container.registerLazySingleton<UserRepository>(
        () => FirebaseUserRepository(
          authRepository: container<AuthRepository>(),
          consentAudit: container<FirebaseAuditRepository>(),
        ),
      );

      // UserService in app scope — needed by AuthWrapper before login
      container.registerLazySingleton<UserService>(
        () => UserService(
          repository: container<UserRepository>(),
          authRepository: container<AuthRepository>(),
          firestoreRepository: container<FirestoreRepository>(),
          permissionService: () => container<PermissionService>(),
          profileSearchability:
              ServiceLocator.tryGet<ProfileSearchabilityService>,
          allergenShareMirror: OwnAllergenShareMirror(
            householdLinksFromLocator(),
          ),
        ),
      );
      registerUserServiceRoles(container);

      // UnifiedFriendsService, SocialRecipeService,
      // coordinators, SocialMenuOperations: registered in configureUserScope

      container.registerLazySingleton<FriendsRepository>(
        () => FirebaseFriendsRepository(
          authRepository: container<AuthRepository>(),
        ),
      );

      container.registerLazySingleton<FirebaseBlockRepository>(
        () => FirebaseBlockRepository(
          authRepository: container<AuthRepository>(),
        ),
      );

      // BUT-544: shared block-aware filter for comment + chat read paths.
      // Singleton so the streamed cache is shared across both surfaces.
      container.registerLazySingleton<BlockedUserFilter>(
        () => BlockedUserFilter(
          blockRepository: container<FirebaseBlockRepository>(),
        ),
        dispose: (f) => f.dispose(),
      );

      container.registerLazySingleton<CommentsRepository>(
        () => FirebaseCommentsRepository(
          authRepository: container<AuthRepository>(),
          recipeAccessValidator: (recipeId, userId) async {
            try {
              final coordinator = container<SocialRecipeCoordinator>();
              return await coordinator.canViewRecipe(recipeId, userId);
            } catch (_) {
              return false;
            }
          },
          // BUT-458: production wiring of the ownership resolver. The
          // recipe service is user-scoped (registered post-login in
          // `configureUserScope`), so we resolve it lazily on each call
          // — pre-login attempts return null and the comment writes
          // without denorm fields (rules degrade to author-only read).
          recipeOwnershipResolver: (recipeId) async {
            try {
              if (!container.isRegistered<UnifiedRecipeService>()) {
                return null;
              }
              final recipeService = container<UnifiedRecipeService>();
              final resolver = FirebaseRecipeOwnershipResolver(
                getRecipe: (id) async => recipeService.getRecipeById(id),
              );
              return await resolver.resolve(recipeId);
            } catch (_) {
              return null;
            }
          },
        ),
      );

      container.registerLazySingleton<RatingsRepository>(
        () => FirebaseRatingsRepository(
          authRepository: container<AuthRepository>(),
        ),
      );

      // Phase 1 shared content repositories (Issue #014)
      container.registerLazySingleton<FirebaseSharedRecipeRepository>(
        () => FirebaseSharedRecipeRepository(
          authRepository: container<AuthRepository>(),
        ),
      );

      container.registerLazySingleton<FirebaseSharedMenuRepository>(
        () => FirebaseSharedMenuRepository(
          authRepository: container<AuthRepository>(),
        ),
      );

      container.registerLazySingleton<FirebaseSharedShoppingRepository>(
        () => FirebaseSharedShoppingRepository(
          authRepository: container<AuthRepository>(),
        ),
      );

      // Recipe-share requests reuse the unified social_requests collection.
      // RecipeShareRequestModule injects this for the "ask a friend for a recipe"
      // + accept flow (idempotent recipeShareRequest writes).
      container.registerLazySingleton<FirebaseSocialRequestRepository>(
        () => FirebaseSocialRequestRepository(
          authRepository: container<AuthRepository>(),
        ),
      );

      // CookSnap repository and service
      container.registerLazySingleton<CookSnapRepository>(
        () => FirebaseCookSnapRepository(
          authRepository: container<AuthRepository>(),
        ),
      );

      container.registerLazySingleton<CookSnapService>(
        () => CookSnapService(
          repository: container<CookSnapRepository>(),
          friendsRepository: container<FriendsRepository>(),
          links: CookSnapLinks(
            connectivity: () => container<ConnectivityMonitoringService>(),
            offline: () => container.isRegistered<OfflineService>()
                ? container<OfflineService>()
                : null,
            contentFilter: () => container<ContentFilterService>(),
            imagePicker: () => container<ImagePickerService>(),
            permissions: () => container<PermissionService>(),
            imageUpload: () => container<ImageUploadService>(),
            users: () => container<UserService>(),
            activityFeed: () => container<ActivityFeedService>(),
            friends: () => container.isRegistered<UnifiedFriendsService>()
                ? container<UnifiedFriendsService>()
                : null,
            notifications: () => container<NotificationService>(),
          ),
        ),
      );

      // Activity feed repository and service
      container.registerLazySingleton<ActivityEventRepository>(
        () => FirebaseActivityEventRepository(
          authRepository: container<AuthRepository>(),
        ),
      );

      container.registerLazySingleton<ActivityFeedService>(
        () => ActivityFeedService(
          repository: container<ActivityEventRepository>(),
          getPermissionService: () => container<PermissionService>(),
          getUserService: () => container<UserService>(),
          getFriendsRepository: () => container<FriendsRepository>(),
          getFriends: () => container.isRegistered<FriendsReader>()
              ? container<FriendsReader>()
              : null,
        ),
      );

      // Content reporting repository and service
      container.registerLazySingleton<FirebaseReportRepository>(
        () => FirebaseReportRepository(
          authRepository: container<AuthRepository>(),
        ),
      );

      container.registerLazySingleton<ReportService>(
        () => ReportService(
          reportRepository: container<FirebaseReportRepository>(),
          authRepository: container<AuthRepository>(),
          firestoreRepository: container<FirestoreRepository>(),
        ),
      );

      container.registerLazySingleton<ReportOutcomesService>(
        () => ReportOutcomesService(
          functions: FirebaseFunctions.instanceFor(region: 'europe-west1'),
        ),
      );

      container.registerLazySingleton<ModerationAppealsService>(
        () => ModerationAppealsService(
          functions: FirebaseFunctions.instanceFor(region: 'europe-west1'),
        ),
      );

      container.registerLazySingleton<PoolModerationService>(
        () => PoolModerationService(
          functions: FirebaseFunctions.instanceFor(region: 'europe-west1'),
        ),
      );

      container.registerLazySingleton<ContentFilterService>(
        () => ContentFilterService(),
      );

      // Deep link repository and service
      container.registerLazySingleton<DeepLinkRepository>(
        () => FirebaseDeepLinkRepository(
          authRepository: container<AuthRepository>(),
        ),
      );

      container.registerLazySingleton<DeepLinkService>(
        () => DeepLinkService(
          deepLinkRepository: container<DeepLinkRepository>(),
          isAuthenticated: () => container<PermissionService>().isAuthenticated,
        ),
      );

      // Connectivity repository and monitoring service
      container.registerLazySingleton<ConnectivityRepository>(
        () => FirebaseConnectivityRepository(
          authRepository: container<AuthRepository>(),
        ),
      );

      container.registerLazySingleton<ConnectivityMonitoringService>(
        () => ConnectivityMonitoringService(
          container<ConnectivityRepository>(),
        ),
      );

      // Group shared content service for displaying shared content in groups
      container.registerLazySingleton<GroupSharedContentRepository>(
        () => FirebaseGroupSharedContentRepository(
          firestore: container<FirestoreRepository>().firestore,
        ),
      );
      container.registerLazySingleton<GroupSharedContentService>(
        () => GroupSharedContentService(
          repository: container<GroupSharedContentRepository>(),
          permissionService: container<PermissionService>(),
        ),
      );
    } catch (e) {
      throw DIModuleException(
        name,
        'configuration',
        'Failed to configure social services',
        e,
      );
    }
  }

  @override
  Future<void> initialize() async {
    try {
      final container = GetIt.instance;

      // Validate app-scoped services are accessible
      container<DeepLinkService>();
      // Without this start the service keeps its defaults and every consumer
      // (upload queue, shopping list, cook snaps, cooking mode) sees "online"
      // forever. Internet only: the Firebase half is a Firestore listener.
      container<ConnectivityMonitoringService>().startMonitoring(
        includeFirebase: false,
      );

      // UserService is app-scoped — initialize it so it subscribes to auth
      // state and loads the profile. Without this, returning users with
      // persisted Firebase sessions get a permanent spinner (BUG-043).
      await container<UserService>().initialize();

      // Loaded at sign-in so a share dialog rarely has to wait for it. Not
      // awaited, so startup does not wait on it.
      if (container.isRegistered<UnifiedFriendsService>()) {
        unawaited(
          container<UnifiedFriendsService>().initialize().catchError((
            Object e,
          ) {
            AppLogger.warning('Friends list load at sign-in failed: $e');
          }),
        );
      }
    } catch (e) {
      throw DIModuleException(
        name,
        'initialization',
        'Failed to initialize social services',
        e,
      );
    }
  }

  @override
  Future<bool> healthCheck() async {
    try {
      final container = GetIt.instance;

      // App-scoped services (always available)
      final services = <String, dynamic>{
        'UserRepository': container<UserRepository>(),
        'UserService': container<UserService>(),
        'FriendsRepository': container<FriendsRepository>(),
        'CommentsRepository': container<CommentsRepository>(),
        'RatingsRepository': container<RatingsRepository>(),
        'DeepLinkRepository': container<DeepLinkRepository>(),
        'DeepLinkService': container<DeepLinkService>(),
        'ConnectivityRepository': container<ConnectivityRepository>(),
        'ConnectivityMonitoringService':
            container<ConnectivityMonitoringService>(),
        'GroupSharedContentService': container<GroupSharedContentService>(),
      };

      // User-scoped services (only after login)
      if (container.isRegistered<UnifiedFriendsService>()) {
        services['UnifiedFriendsService'] = container<UnifiedFriendsService>();
      }

      // Perform health checks on services that support it
      for (final entry in services.entries) {
        final service = entry.value;

        if (service is HealthCheckable) {
          final isHealthy = await service.healthCheck();
          if (!isHealthy) {
            return false;
          }
        }

        // Basic validation - service is not null
        if (service == null) {
          return false;
        }
      }

      return true;
    } catch (e) {
      return false;
    }
  }
}

/// Social module factory for easy instantiation.
class SocialModuleFactory {
  /// Create a new SocialModule instance.
  static SocialModule create() => SocialModule();

  /// Create SocialModule with custom configuration.
  static SocialModule createWithConfig({
    bool enableSocialSharing = true,
    bool enableComments = true,
    bool enableRatings = true,
    bool enableDeepLinks = true,
  }) {
    // For now, return standard module
    // In future, this could customize the module based on config
    return SocialModule();
  }
}
