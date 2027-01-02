/// Content module for recipe and menu management services.
/// This module handles all content-related functionality including:
/// - Recipe management and operations
/// - Menu planning and organization
/// - Import functionality (text, photo, URL, archive)
/// - Search and discovery services
/// - Storage and file management
/// - Image handling services
/// Depends on Core Module for authentication and database access.
library;

import 'dart:async';

import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

// Core interfaces
import 'package:butlery/core/bootstrap/retagging_start.dart';
import 'package:butlery/services/cooking/active_allergens.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';
import 'package:butlery/viewmodels/menu/household_choice_sources.dart';
import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/services/unified/modules/social_recipe/social_recipe_coordinator.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/di/interfaces/di_module.dart';
import 'package:butlery/core/di/share_links_from_locator.dart';
import 'package:butlery/repositories/firebase/firebase_shared_recipe_repository.dart';
import 'package:butlery/core/di/modules/import_registrations.dart';
import 'package:butlery/core/di/modules/offline_registrations.dart';
import 'package:butlery/core/di/modules/recipe_link_registrations.dart';
import 'package:butlery/core/di/modules/trash_registrations.dart';
import 'package:butlery/core/di/modules/week_plan_registrations.dart';
import 'package:butlery/repositories/interfaces/recipe_link_repository.dart';
import 'package:butlery/repositories/interfaces/trash_repository.dart';
import 'package:butlery/repositories/interfaces/comments_repository.dart';
import 'package:butlery/services/social/blocking/blocked_user_filter.dart';
import 'package:butlery/repositories/interfaces/notifications_repository.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/feature_flags/recipe_links_gate.dart';
import 'package:butlery/services/recipe/linked_recipe_service.dart';
import 'package:butlery/services/recipe/own_recipe_link_service.dart';
import 'package:butlery/services/trash/trash_service.dart';
import 'package:butlery/core/di/interfaces/service_health.dart';

// Dependencies from Core Module
import 'package:butlery/repositories/interfaces/auth_repository.dart' as auth;
import 'package:butlery/repositories/firebase/firebase_auth_repository.dart';
import 'package:butlery/repositories/firebase/firebase_signup_allowlist_repository.dart';
import 'package:butlery/repositories/interfaces/signup_allowlist_repository.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/services/account/ai_reading_no_store.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/realtime_sync_service.dart';
import 'package:butlery/repositories/firestore_repository.dart';

// Recipe repositories and interfaces
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/repositories/interfaces/invited_recipe_repository.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_repository.dart';
import 'package:butlery/repositories/firebase/firebase_personal_tag_repository.dart';

// Cook-event log (BUT-838)
import 'package:butlery/repositories/interfaces/cook_event_repository.dart';
import 'package:butlery/repositories/firebase/firebase_cook_event_repository.dart';

// Storage repository
import 'package:butlery/repositories/interfaces/storage_repository.dart';
import 'package:butlery/repositories/firebase/firebase_storage_repository.dart';

// Social repositories (for UnifiedRecipeService dependencies)
import 'package:butlery/repositories/interfaces/ratings_repository.dart';
import 'package:butlery/services/menu/pooled_menu_ratings.dart';

// Content services
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/unified/unified_menu_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/recipe/recipe_photo_copier.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/spoken_text_reimport_strategy.dart';
import 'package:butlery/services/import/parser_shadow_sampler.dart';
import 'package:butlery/services/import/incoming_share_service.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/shopping/two_week_pair_store.dart';
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/composite_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/firestore_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/repositories/firebase/firebase_menu_lexicon_repository.dart';
import 'package:butlery/services/menu/usual_week_days.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/menu/own_next_week_marks.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/menu/group_weekly_menu_plan_service.dart';
import 'package:butlery/services/unified/operations/realtime_group_menu/realtime_group_menu_module.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/repositories/interfaces/group_weekly_menu_plan_repository.dart';
import 'package:butlery/repositories/firebase/firebase_group_weekly_menu_plan_repository.dart';
import 'package:butlery/services/search_service.dart';
import 'package:butlery/services/share_service.dart';
import 'package:butlery/services/storage_service.dart';
import 'package:butlery/services/image_picker_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/services/upload/upload_retry_manager.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/backup_service.dart';
import 'package:butlery/services/social_media_extractor.dart';
import 'package:butlery/services/content_detector_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/realtime/realtime_menu_service.dart';
import 'package:butlery/services/social/activity_feed_service.dart';

// Recipe presence repository (for realtime operations)
import 'package:butlery/repositories/firebase/firebase_recipe_presence_repository.dart';

// Import core module for dependencies
import 'package:butlery/core/di/modules/core_module.dart';
import 'package:butlery/core/di/modules/tagging_module.dart';

// Site parsers for URL import
import 'package:butlery/services/extraction/site_parsers/site_parser_registry.dart';
import 'package:butlery/services/extraction/site_parsers/ica_recipe_parser.dart';
import 'package:butlery/services/extraction/site_parsers/arla_recipe_parser.dart';
import 'package:butlery/services/extraction/site_parsers/koket_recipe_parser.dart';
import 'package:butlery/services/extraction/site_parsers/recept_recipe_parser.dart';

// Import rate limiting
import 'package:butlery/services/import/import_rate_limiter.dart';

// Consent service (for AI processing consent gate)
import 'package:butlery/services/account/consent_service.dart';

// LLM services
import 'package:butlery/services/llm/llm_service.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/guest/guest_status.dart';
import 'package:butlery/services/guest/guest_import_session.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';

// YouTube import services
import 'package:butlery/services/import/youtube/youtube_import_strategy.dart';
import 'package:butlery/repositories/firebase/firebase_youtube_video_repository.dart';

// TikTok import pipeline
import 'package:butlery/services/import/fetchers/http_content_fetcher.dart';
import 'package:butlery/services/import/pipelines/tiktok_pipeline.dart';
import 'package:butlery/services/import/pipelines/instagram_pipeline.dart';

// Recipe parser services (tier-based architecture)
import 'package:butlery/services/parsing/recipe_parser_service.dart';
import 'package:butlery/repositories/site_config_repository.dart';
import 'package:butlery/repositories/engagement_repository.dart';
import 'package:butlery/repositories/recipe_stats_repository.dart';
import 'package:butlery/repositories/ops_log_repository.dart';
import 'package:butlery/repositories/parse_events_repository.dart';
import 'package:butlery/repositories/anomaly_repository.dart';
import 'package:butlery/repositories/daily_snapshot_repository.dart';
import 'package:butlery/services/admin/metrics_assembler.dart';

// Parser feedback loop (correction tracking + remote weight updates)
import 'package:butlery/services/parsing/feedback/recipe_diff_calculator.dart';
import 'package:butlery/services/parsing/feedback/parse_correction_uploader.dart';
import 'package:butlery/services/parsing/cache/parsed_recipe_cache.dart';
import 'package:butlery/services/parsing/crf/remote_weight_loader.dart';
import 'package:butlery/services/parsing/ingredient_parsing_strategy.dart';
import 'package:butlery/repositories/parsing_correction_repository.dart';

// On-device BERT NER for ingredient parsing
import 'package:firebase_storage/firebase_storage.dart';
import 'package:butlery/services/parsing/ner/onnx_ner_service.dart';
import 'package:butlery/services/parsing/ner/ner_model_manager.dart';
import 'package:butlery/services/parsing/ner/neural_ingredient_parser.dart';

// On-device neural line classifier
import 'package:butlery/services/parsing/line_classifier/line_classifier_model_manager.dart';
import 'package:butlery/services/parsing/line_classifier/onnx_line_classifier_service.dart';
import 'package:butlery/services/parsing/line_classifier/neural_line_classifier.dart';

// Cooking-mode substitution suggestions (canonical-ID based, BUT-202)
import 'package:butlery/services/voice/voice_capture_service.dart';
import 'package:butlery/services/voice/whisper_model_manager.dart';
import 'package:butlery/services/voice/tts_service.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/services/notifications/local_reminder_service.dart';
import 'package:butlery/services/notifications/local_timer_notification_service.dart';
import 'package:butlery/services/notifications/reminder_settings_store.dart';
import 'package:butlery/services/notifications/thaw_reminder_planner.dart';
import 'package:butlery/services/notifications/thaw_reminder_sync.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/services/notifications/notification_service.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/cooking/substitution_safety_filter.dart';
import 'package:butlery/services/nutrition/nutrition_key.dart';
import 'package:butlery/services/nutrition/nutrition_service.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/ingredients/ingredient_id_resolver.dart';

// Ingredient registry (enriches static KnownIngredients from Firestore)
import 'package:butlery/services/parsing/ingredient_registry_service.dart';
import 'package:butlery/viewmodels/menu/portion_household_reader.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';

/// Content module providing recipe and menu management services.
/// This module handles all content-related functionality and depends on
/// the Core Module for foundational services. It provides:
/// - Recipe management through UnifiedRecipeService
/// - Import functionality for various content types
/// - Menu planning and organization
/// - Search and discovery capabilities
/// - Storage and file management
/// - Offline content synchronization
class ContentModule implements DIModule {
  @override
  String get name => 'Content';

  @override
  List<Type> get dependencies => [CoreModule, TaggingModule]; // Depends on Core Module + TaggingModule (IngredientRepository)

  @override
  List<Type> get provides => [
    RecipeRepository,
    CookEventRepository,
    UnifiedRecipeService,
    UnifiedMenuService,
    PooledMenuRatings,
    ImportManager,
    ParserShadowSampler,
    RecipeCookingService,
    RecipePhotoCopier,
    MenuService,
    WeeklyMenuPlanRepository,
    WeeklyMenuPlanService,
    GroupWeeklyMenuPlanRepository,
    GroupWeeklyMenuPlanService,
    RealtimeGroupMenuModule,
    SearchService,
    ShareService,
    StorageRepository,
    StorageService,
    ImagePickerService,
    ImageUploadService,
    OfflineService,
    BackupService,
    SocialMediaExtractor,
    ExtractionManager,
    ContentDetectorService,
    PermissionService, // Moved from CollaborationModule for proper module ordering
    FirebaseRecipePresenceRepository, // Moved from CollaborationModule for UnifiedRecipeService
    // Import rate limiting
    ImportRateLimiter,
    // LLM services
    LlmService,
    LlmEnhancementService,
    // YouTube import services
    YouTubeImportStrategy,
    // TikTok import pipeline
    TikTokPipeline,
    InstagramPipeline,
    // Recipe parser services
    SiteConfigRepository,
    RecipeParserService,
    // Parser feedback loop + active learning
    ParsedRecipeCache,
    RecipeDiffCalculator,
    ParsingCorrectionRepository,
    ParseCorrectionUploader,
    RemoteWeightLoader,
    IngredientParsingStrategy,
    // On-device BERT NER
    NerModelManager,
    OnnxNerService,
    NeuralIngredientParser,
    // On-device neural line classifier
    LineClassifierModelManager,
    OnnxLineClassifierService,
    NeuralLineClassifier,
    // Cooking-mode substitution suggestions (BUT-202)
    SubstitutionSuggestionService,
    // Allergen-safe substitutes for the recipe page's suggestion row
    SubstitutionSafetyFilter,
    // Ready-made swaps for a dish ("Anpassa")
    DishAdaptations,
    // Köksbutlern: OS TTS readouts
    TtsService,
    // Cooking-mode step timer (BUT-406) + backgrounded-expiry alert (BUT-1242)
    StepTimerService,
    LocalTimerNotificationService,
    // Local "planera veckan" reminder and its per-account choices
    LocalReminderService,
    ReminderSettingsStore,
    // Menu lexicon overlay (BUT-370)
    FirebaseMenuLexiconRepository,
    // Ingredient registry (enriches static KnownIngredients from Firestore)
    IngredientRegistryService,
    // Firebase Storage instance for model loaders
    FirebaseStorage,
    // BUT-907: deleted own recipes, kept 30 days
    TrashRepository,
    TrashService,
    // BUT-681: recipes behind an open link
    RecipeLinkRepository,
    LinkedRecipeService,
    RecipeLinksGate,
    OwnRecipeLinkService,
  ];

  @override
  int get priority => 10; // After Core Module (priority 1)

  @override
  Future<void> configureUserScope(GetIt container) async {
    final app = GetIt.instance;

    container.registerLazySingleton<UnifiedRecipeService>(
      () => UnifiedRecipeService(
        authRepository: app<auth.AuthRepository>() as FirebaseAuthRepository,
        recipeRepository: app<RecipeRepository>(),
        trashRepository: app<TrashRepository>(),
        firestoreRepository: app<FirestoreRepository>(),
        sharedRecipeRepository: app<FirebaseSharedRecipeRepository>(),
        findFriendGroup: (groupId) =>
            container<UnifiedFriendsService>().getCategoryByIdInternal(groupId),
        shareRecipe:
            ({required recipeId, required friendIds, required groupIds}) =>
                container<SocialRecipeCoordinator>().shareRecipeForReading(
                  recipeId: recipeId,
                  friendIds: friendIds,
                  groupIds: groupIds,
                ),
        commentsRepository: app.isRegistered<CommentsRepository>()
            ? app<CommentsRepository>()
            : null,
        blockedUserFilter: app.isRegistered<BlockedUserFilter>()
            ? app<BlockedUserFilter>()
            : null,
        ratingsRepository: app<RatingsRepository>(),
        analyticsService: app<AnalyticsService>(),
        permissionService: app<PermissionService>(),
        userService: app<UserService>(),
        activityFeedService: app<ActivityFeedService>(),
        notificationsRepository: app.isRegistered<NotificationsRepository>()
            ? app<NotificationsRepository>()
            : null,
        getTaggingService: () => container<TaggingService>(),
        getPersonalTagService: () => container<PersonalTagService>(),
        getOfflineService: () => container.isRegistered<OfflineService>()
            ? container<OfflineService>()
            : null,
        getFeatureFlags: () => container.isRegistered<FeatureFlagService>()
            ? container<FeatureFlagService>()
            : null,
        getRealtimeSync: () => container.isRegistered<RealtimeSyncService>()
            ? container<RealtimeSyncService>()
            : null,
        getAuditRepository: () =>
            container.isRegistered<FirebaseAuditRepository>()
            ? container<FirebaseAuditRepository>()
            : null,
        getInvitedRecipes: () =>
            container.isRegistered<InvitedRecipeRepository>()
            ? container<InvitedRecipeRepository>()
            : null,
        getNotificationService: () =>
            container.isRegistered<NotificationService>()
            ? container<NotificationService>()
            : null,
        ingredientIdResolver: app.isRegistered<IngredientIdResolver>()
            ? app<IngredientIdResolver>()
            : null,
        removeRecipientsFromOwnShares: (recipeId, userIds) =>
            app<FirebaseSharedRecipeRepository>().removeRecipientsFromOwnShares(
              recipeId: recipeId,
              userIds: userIds,
            ),
        removeFromWeeklyMenus: (recipeId) async {
          if (!app.isRegistered<WeeklyMenuPlanService>()) return;
          await app<WeeklyMenuPlanService>().removeRecipeFromAllPlans(recipeId);
        },
        getPhotoCopier: () => container<RecipePhotoCopier>(),
      ),
      dispose: (s) => s.dispose(),
    );

    // BUT-2618: a copied recipe gets its own photo files.
    container.registerLazySingleton<RecipePhotoCopier>(
      () => RecipePhotoCopier(
        storage: app<StorageRepository>(),
        client: app<http.Client>(),
        isOnline: () => container.isRegistered<OfflineService>()
            ? container<OfflineService>().isOnline
            : true,
      ),
    );

    container.registerLazySingleton<ImportManager>(
      () => ImportManager(
        container<UnifiedRecipeService>().personal,
        shadowSampler: container<ParserShadowSampler>(),
        links: ImportRegistrations.links(container),
        spokenTextReimport: SpokenTextReimportStrategy(
          llm: container<LlmEnhancementService>(),
        ),
        pastedTextAi: ImportRegistrations.pastedTextAi(container),
      ),
    );

    // BUT-941: native photo-share bridge. No deps; the bootstrap
    // IncomingShareHandler consumes it to route shared photos into import.
    container.registerLazySingleton<IncomingShareService>(
      () => IncomingShareService(),
      dispose: (s) => s.dispose(),
    );

    // RecipeCookingService — owns atomic cook-event logging (event doc +
    // cook-count increment in one batch, BUT-838) and per-session dedup.
    // Depends only on CookEventRepository so it stays testable without a
    // full UnifiedRecipeService graph.
    container.registerLazySingleton<RecipeCookingService>(
      () =>
          RecipeCookingService(cookEventRepository: app<CookEventRepository>()),
      dispose: (s) => s.dispose(),
    );

    container.registerLazySingleton<PooledMenuRatings>(PooledMenuRatings.new);

    container.registerLazySingleton<UnifiedMenuService>(
      () => UnifiedMenuService(
        firestoreRepository: app<FirestoreRepository>(),
        userService: () => app<UserService>(),
        realtimeMenuService: () => app<RealtimeMenuService>(),
        permissionService: () => app<PermissionService>(),
        filterShareRecipients: shareRecipientsFromLocator,
      ),
      dispose: (s) => s.dispose(),
    );

    container.registerLazySingleton<OfflineService>(
      () => OfflineService(
        authRepository: app<auth.AuthRepository>(),
        links: OfflineRegistrations.links(container),
      ),
      dispose: (s) => s.resetForLogout(),
    );
    OfflineRegistrations.wireSyncQueueSource(container);

    // LLM service for recipe extraction (depends on ConsentService — user-scoped)
    container.registerLazySingleton<AiReadingNoStore>(
      () => AiReadingNoStore(
        currentUserId: () => app<PermissionService>().currentUserId,
      ),
    );
    container.registerLazySingleton<GuestImportSession>(
      () => GuestImportSession(
        uid: () => container<AuthService>().currentUser?.uid,
      ),
      dispose: (s) => s.dispose(),
    );

    container.registerLazySingleton<LlmService>(
      () => LlmService(
        rateLimiter: app<ImportRateLimiter>(),
        consentService: container<ConsentService>(),
        guestSession: container<GuestImportSession>(),
        isGuest: () => container<AuthService>().isGuest,
        isSignedIn: () => app<PermissionService>().currentUserId != null,
      ),
    );

    container.registerLazySingleton<ParserShadowSampler>(
      () => ParserShadowSampler(
        consentService: container<ConsentService>(),
        llmService: container<LlmService>(),
        isGuest: () => container<AuthService>().isGuest,
      ),
    );

    // LLM enhancement service for import pipeline integration
    container.registerLazySingleton<LlmEnhancementService>(
      () => LlmEnhancementService(
        llmService: container<LlmService>(),
        rateLimiter: app<ImportRateLimiter>(),
      ),
    );

    // YouTube import strategy for video recipe imports
    container.registerLazySingleton<YouTubeImportStrategy>(
      () => YouTubeImportStrategy(
        videos: FirebaseYouTubeVideoRepository(
          authRepository: app<auth.AuthRepository>(),
        ),
        llmService: container<LlmEnhancementService>(),
        importPage: ImportRegistrations.linkedPage(container),
        guestSession: () => ImportRegistrations.guestSession(container),
        rules: ImportRegistrations.captionRules(container),
      ),
    );

    // TikTok import pipeline for TikTok video recipe imports
    container.registerLazySingleton<TikTokPipeline>(
      () => TikTokPipeline(
        llmService: container<LlmEnhancementService>(),
        pages: HttpContentFetcher(httpClient: app<http.Client>()),
        importPage: ImportRegistrations.linkedPage(container),
        enabled: () => container<FeatureFlagService>().isEnabled(
          FeatureFlags.enableTikTokCaption,
        ),
        rules: ImportRegistrations.captionRules(container),
      ),
    );

    container.registerLazySingleton<InstagramPipeline>(
      () => InstagramPipeline(
        llmService: container<LlmEnhancementService>(),
        fetchPage: ImportRegistrations.instagramPage(),
        enabled: () => container<FeatureFlagService>().isEnabled(
          FeatureFlags.enableInstagramCaption,
        ),
        rules: ImportRegistrations.captionRules(container),
      ),
    );

    // BUT-202 / BUT-2785: substitution suggestions — user-scoped because it
    // depends on IngredientLookupService. Combines the cook's own tracked
    // allergens/diets with the household's diner profiles and valid shares
    // cached in HouseholdChoiceSources so a child or household member is never
    // offered an unsafe substitute, without redundant Firestore reads.
    container.registerLazySingleton<SubstitutionSuggestionService>(
      () => SubstitutionSuggestionService(
        lookupService: app<IngredientLookupService>(),
        safetyFilter: container<SubstitutionSafetyFilter>(),
        avoided: () {
          final profile =
              ServiceLocator.tryGet<UserService>()?.currentUserProfile;
          final own = profile?.allergenPreferences;
          final cachedHousehold =
              ServiceLocator.tryGet<HouseholdChoiceSources>()
                  ?.latestActive
                  ?.avoided;
          return mergeActiveAllergens(own: own, household: cachedHousehold);
        },
        householdAvoided: () async =>
            (await ServiceLocator.tryGet<HouseholdChoiceSources>()
                    ?.ensureActive(includeNames: false))
                ?.avoided,
      ),
    );

    // Same scope as SubstitutionSuggestionService, for the same reason. The
    // uid lets the lookup read the user's own ingredient rows, as tagging does.
    container.registerLazySingleton<SubstitutionSafetyFilter>(
      () => SubstitutionSafetyFilter(
        lookupService: app<IngredientLookupService>(),
        currentUserId: () => app<PermissionService>().currentUserId,
      ),
    );

    container.registerLazySingleton<DishAdaptations>(
      () => DishAdaptations(
        filter: container<SubstitutionSafetyFilter>(),
        gramsPerPiece: (food) async =>
            (await ServiceLocator.tryGet<NutritionService>()?.table())
                ?.curated(NutritionKey.lookupKey(food))
                ?.gramsPerUnit['st'],
      ),
    );

    // BUT-1242: schedules OS-level local notifications for backgrounded timer
    // expiry. Local-only, no Firestore/FCM.
    container.registerLazySingleton<LocalTimerNotificationService>(
      () => LocalTimerNotificationService(),
    );

    // BUT-406: in-memory cooking-mode step timer. Local-only, no repository
    // deps — registered alongside other cooking services for discoverability.
    // BUT-1242: now multi-timer + backgrounded-expiry notifications.
    container.registerLazySingleton<StepTimerService>(
      () =>
          StepTimerService(notifications: app<LocalTimerNotificationService>()),
    );

    // Recipe parser service — depends on LlmService (user-scoped)
    container.registerLazySingleton<RecipeParserService>(() {
      final authRepo = app<auth.AuthRepository>() as FirebaseAuthRepository;
      return RecipeParserService(
        getCurrentUserId: () => authRepo.currentUser?.uid ?? 'anonymous',
        siteConfigRepository: app<SiteConfigRepository>(),
        llmService: container<LlmService>(),
        ingredientStrategy: app<IngredientParsingStrategy>(),
        neuralLineClassifier: app<NeuralLineClassifier>(),
        getFeatureFlags: () => container.isRegistered<FeatureFlagService>()
            ? container<FeatureFlagService>()
            : null,
        knownIngredients: () => app.isRegistered<IngredientRegistryService>()
            ? app<IngredientRegistryService>().allIngredients
            : null,
        cacheDao: () => app<OfflineService>().database.cacheDao,
        parseTracker: () => app<AnalyticsService>().parse,
      );
    }, dispose: (s) => s.close());

    // The cold-start load runs before sign-in, when the ingredients read is
    // still denied, so the list is fetched here instead of during the first
    // save. No-op once the registry is enriched.
    if (app.isRegistered<IngredientRegistryService>()) {
      unawaited(app<IngredientRegistryService>().enrichFromFirestore());
    }
  }

  @override
  Future<void> configure(GetIt container) async {
    try {
      // Recipe repository - depends on Auth from Core Module
      container.registerLazySingleton<RecipeRepository>(
        () => FirebaseRecipeRepository(
          authRepository: container<auth.AuthRepository>(),
        ),
      );

      // BUT-838: per-user cook-event log. Needs the concrete recipe
      // repository so the event doc and the recipe's cookCount bump can
      // commit in one atomic WriteBatch (batch-additive increment helper).
      container.registerLazySingleton<CookEventRepository>(
        () => FirebaseCookEventRepository(
          authRepository: container<auth.AuthRepository>(),
          recipeRepository:
              container<RecipeRepository>() as FirebaseRecipeRepository,
        ),
      );

      TrashRegistrations.register(container);
      RecipeLinkRegistrations.register(container);

      // PermissionService - comprehensive authorization system
      // Moved from CollaborationModule to ContentModule to ensure availability in SocialModule
      // Now includes RecipeRepository for proper ownership validation
      container.registerLazySingleton<PermissionService>(
        () => PermissionService(
          authRepository: container<auth.AuthRepository>(),
          recipeRepository: container<RecipeRepository>(),
          recipeService: () => container<UnifiedRecipeService>(),
          shoppingService: () => container<UnifiedShoppingService>(),
          friendsService: () => container<UnifiedFriendsService>(),
          userService: () => container<UserService>(),
        ),
      );

      // FirebaseRecipePresenceRepository - recipe presence tracking for collaborative editing
      // Moved from CollaborationModule to ContentModule for UnifiedRecipeService availability
      container.registerLazySingleton<FirebaseRecipePresenceRepository>(
        () => FirebaseRecipePresenceRepository(
          firestoreRepository: container<FirestoreRepository>(),
        ),
      );

      // UnifiedRecipeService, ImportManager, UnifiedMenuService, OfflineService:
      // registered in configureUserScope

      // Import rate limiter for cost protection
      container.registerLazySingleton<ImportRateLimiter>(
        () => ImportRateLimiter(
          firestoreRepository: container<FirestoreRepository>(),
          authRepository: container<auth.AuthRepository>(),
        ),
      );

      // LlmService, LlmEnhancementService, YouTubeImportStrategy,
      // TikTokPipeline, InstagramPipeline: registered in configureUserScope
      // (depend on ConsentService which is user-scoped)

      // Site config repository for dynamic CSS selectors from Firestore
      container.registerLazySingleton<SiteConfigRepository>(
        () => SiteConfigRepository(),
      );

      // Admin-dashboard read-only repositories (engagement, ops log, recipe
      // stats). Admin-only aggregate reads, gated by isAdmin() in the rules.
      container.registerLazySingleton<EngagementRepository>(
        () => EngagementRepository(),
      );
      container.registerLazySingleton<RecipeStatsRepository>(
        () => RecipeStatsRepository(),
      );
      container.registerLazySingleton<OpsLogRepository>(
        () => OpsLogRepository(),
      );
      container.registerLazySingleton<SignupAllowlistRepository>(
        () => FirebaseSignupAllowlistRepository(
          authRepository: container<auth.AuthRepository>(),
        ),
      );
      container.registerLazySingleton<ParseEventsRepository>(
        () => ParseEventsRepository(),
      );
      container.registerLazySingleton<AnomalyRepository>(
        () => AnomalyRepository(),
      );
      container.registerLazySingleton<DailySnapshotRepository>(
        () => DailySnapshotRepository(),
      );

      // Metric-registry assembler: fetches admin data per category (lazy) and
      // runs the pure resolvers. Fetchers wrap the existing admin repositories.
      container.registerLazySingleton<MetricsAssembler>(
        () => MetricsAssembler([
          RecipeCategoryFetcher(container<RecipeStatsRepository>()),
          ImportCategoryFetcher(container<SiteConfigRepository>()),
          EngagementCategoryFetcher(container<EngagementRepository>()),
        ], snapshots: container<DailySnapshotRepository>()),
      );

      // Firebase Storage instance for model loaders
      container.registerLazySingleton<FirebaseStorage>(
        () => FirebaseStorage.instance,
      );

      // Remote CRF weight loader for active learning updates
      container.registerLazySingleton<RemoteWeightLoader>(
        () => RemoteWeightLoader(storage: container<FirebaseStorage>()),
      );

      // On-device BERT NER model manager + inference service
      container.registerLazySingleton<NerModelManager>(
        () => NerModelManager(storage: container<FirebaseStorage>()),
      );
      container.registerLazySingleton<OnnxNerService>(
        () => OnnxNerService(),
        dispose: (s) => s.dispose(),
      );
      container.registerLazySingleton<NeuralIngredientParser>(
        () => NeuralIngredientParser(
          nerService: container<OnnxNerService>(),
          modelManager: container<NerModelManager>(),
        ),
      );

      // On-device neural line classifier (same pattern as NER)
      container.registerLazySingleton<LineClassifierModelManager>(
        () => LineClassifierModelManager(storage: container<FirebaseStorage>()),
      );
      container.registerLazySingleton<OnnxLineClassifierService>(
        () => OnnxLineClassifierService(),
        dispose: (s) => s.dispose(),
      );
      container.registerLazySingleton<NeuralLineClassifier>(
        () => NeuralLineClassifier(
          classifierService: container<OnnxLineClassifierService>(),
          modelManager: container<LineClassifierModelManager>(),
        ),
        dispose: (s) => s.dispose(),
      );

      // On-device Swedish speech-to-text (KB-Whisper via whisper.cpp) —
      // voice prompts for menu generation (kb-whisper plan)
      container.registerLazySingleton<WhisperModelManager>(
        () => WhisperModelManager(storage: container<FirebaseStorage>()),
      );
      container.registerLazySingleton<VoiceCaptureService>(
        () =>
            VoiceCaptureService(modelManager: container<WhisperModelManager>()),
        dispose: (s) => s.dispose(),
      );

      // Köksbutlern: OS-native TTS for
      // cooking-mode readouts. No deps — wraps flutter_tts directly.
      container.registerLazySingleton<TtsService>(
        () => TtsService(),
        dispose: (s) => s.dispose(),
      );

      // Shared ingredient parsing strategy (CRF → BERT NER → regex fallback)
      container.registerLazySingleton<IngredientParsingStrategy>(
        () => IngredientParsingStrategy(
          remoteLoader: container<RemoteWeightLoader>(),
          neuralParser: container<NeuralIngredientParser>(),
          registry: () => container.isRegistered<IngredientRegistryService>()
              ? container<IngredientRegistryService>()
              : null,
        ),
      );

      // RecipeParserService: registered in configureUserScope
      // (depends on LlmService → ConsentService, both user-scoped)

      // Ingredient registry — enriches static KnownIngredients from Firestore
      container.registerLazySingleton<IngredientRegistryService>(
        () => IngredientRegistryService(
          ingredientRepository: container<IngredientRepository>(),
        ),
      );

      // Parser feedback loop - tracks user corrections for parser improvement
      // ParsedRecipeCache bridges the gap between import and form editing
      container.registerLazySingleton<ParsedRecipeCache>(
        () => ParsedRecipeCache(),
      );

      container.registerLazySingleton<RecipeDiffCalculator>(
        () => RecipeDiffCalculator(),
      );

      container.registerLazySingleton<ParsingCorrectionRepository>(
        () => ParsingCorrectionRepository(),
      );

      // BUT-595: per-field parse-correction uploader (logParseCorrection
      // callable). Lazy-Functions instance keeps tests Firebase-free.
      container.registerLazySingleton<ParseCorrectionUploader>(
        () => ParseCorrectionUploader(),
      );

      // Menu lexicon: code defaults + Firestore overlay (BUT-370)
      container.registerLazySingleton<FirebaseMenuLexiconRepository>(
        () => FirebaseMenuLexiconRepository(),
      );
      container.registerLazySingleton<LexiconProvider>(
        () => CompositeLexiconProvider(
          code: const CodeLexiconProvider(),
          firestore: FirestoreLexiconProvider(
            repository: container<FirebaseMenuLexiconRepository>(),
          ),
        ),
      );

      // meny-inkop 3d: the usual week's middag and lunchbox days, kept on
      // the device; the uid only keys that local storage.
      container.registerLazySingleton<UsualWeekDays>(
        () => UsualWeekDays(
          currentUserId: () => container.isRegistered<PermissionService>()
              ? container<PermissionService>().currentUserId
              : null,
        ),
      );

      // BUT-2628: what each week was asked to be, kept on the device; the uid
      // only keys that local storage.
      container.registerLazySingleton<WeekWishes>(
        () => WeekWishes(
          currentUserId: () => container.isRegistered<PermissionService>()
              ? container<PermissionService>().currentUserId
              : null,
          loadLexicon: () => container<LexiconProvider>().load(),
          readsWeeks: () => container<MenuService>().readsWeeks ?? false,
        ),
      );

      // Menu service for meal planning
      container.registerLazySingleton<MenuService>(
        () => MenuService(
          lexiconProvider: container<LexiconProvider>(),
          // BUT-2490: the saved weekly rules live on the own profile; read
          // at each parse, resolved lazily (UserService registers later).
          recurringRules: () =>
              container<UserService>().currentUserProfile?.recurringDayRules ??
              const [],
          usualDinnerDays: () => {
            for (final day in container<UsualWeekDays>().dinnerDays)
              day.isoWeekday,
          },
          readsLeftovers: leftoverDinnersEnabled,
          readsParties: partyDinnerEnabled,
          readsWeeks: twoWeekMenuEnabled,
        ),
      );

      WeekPlanRegistrations.register(container);

      // Local reminder to plan next week: app-scoped because it has to cancel
      // on sign-out and account switch, which tear the user scope down.
      container.registerLazySingleton<ReminderSettingsStore>(
        () => const ReminderSettingsStore(),
      );
      container.registerLazySingleton<LocalReminderService>(
        () => LocalReminderService(store: container<ReminderSettingsStore>()),
      );
      // The evening-before "take it out of the freezer" reminder: one pantry
      // read and two week reads a day for someone who switched it on, recipes
      // from memory only.
      container.registerLazySingleton<ThawReminderSync>(
        () => ThawReminderSync(
          reminders: container<LocalReminderService>(),
          store: container<ReminderSettingsStore>(),
          flagOn: () =>
              container.isRegistered<FeatureFlagService>() &&
              container<FeatureFlagService>().isEnabled(
                FeatureFlags.enableThawReminder,
              ),
          planner: ThawReminderPlanner(
            freezerItems: () async {
              final uid = container<UserService>().currentUserProfile?.uid;
              if (uid == null) return null;
              try {
                final items = await container<PantryService>().getAll(uid);
                return [
                  for (final item in items)
                    if (item.location == PantryLocation.freezer)
                      item.ingredientName,
                ];
              } catch (_) {
                return null;
              }
            },
            readWeek: (monday) =>
                container<WeeklyMenuPlanService>().readWeek(monday),
            ingredientNames: (entry) {
              final recipe = container<UnifiedRecipeService>()
                  .libraryRecipeById(entry.recipeId);
              if (recipe == null) return null;
              final cooked = SwappedRows.shown(recipe, entry.variants);
              return [
                for (final i in cooked.structuredIngredients) i.name,
                for (final swap in ShownSwaps.onPortions(
                  recipe,
                  entry.variants,
                ))
                  swap.name,
              ];
            },
          ),
        ),
      );

      // Lazy resolution of UserService: it's registered in SocialModule
      // which loads after ContentModule. Lazy singleton resolves at first
      // get() which happens after all modules are configured.
      container.registerLazySingleton<WeeklyMenuPlanService>(() {
        final service = WeeklyMenuPlanService(
          repository: container<WeeklyMenuPlanRepository>(),
          userService: container<UserService>(),
          recipeById: (id) =>
              container<UnifiedRecipeService>().libraryRecipeById(id),
          nextWeekMarks: OwnNextWeekMarks(
            () => container<UnifiedRecipeService>(),
          ),
        );
        // A week saved with dishes needs no planning reminder.
        if (container.isRegistered<LocalReminderService>()) {
          container<LocalReminderService>().followPlannedWeeks(
            service.plannedWeeks,
            userId: () => container<UserService>().currentUserProfile?.uid,
          );
        }
        // Kärnflöde 8B: the week's shopping list follows saves of the week.
        // Wired here because every save goes through this service.
        container<MenuShoppingListGenerator>().followMenuSaves(
          service.savesForList(ownWeek: false),
          ownSaves: service.savesForList(ownWeek: true),
        );
        return service;
      });

      // BUT-956: menu→shopping generation. Its collaborators are looked up at
      // call time, so registration order is a non-issue.
      container.registerLazySingleton<MenuShoppingListGenerator>(
        () => MenuShoppingListGenerator(
          preferences: container<SharedPreferences>(),
          links: MenuShoppingLinks(
            twoWeekMenu: twoWeekMenuEnabled,
            menuPlans: () => container<WeeklyMenuPlanService>(),
            recipes: () => container<UnifiedRecipeService>(),
            auth: () => container<auth.AuthRepository>(),
            pantry: () => container<PantryService>(),
            shopping: () => container<UnifiedShoppingService>(),
            analytics: () => container.isRegistered<AnalyticsService>()
                ? container<AnalyticsService>()
                : null,
            householdSize: leftoverHouseholdSize,
            portionHousehold: (week) =>
                container<PortionHouseholdReader>().forPlan(week),
          ),
        ),
      );

      container.registerLazySingleton<TwoWeekPairStore>(
        () => TwoWeekPairStore(
          container<SharedPreferences>(),
          () => container<auth.AuthRepository>().currentUserId,
        ),
      );

      // BUT-405: group-scoped weekly menu plans. Coexists with the per-user
      // plan service — 1:1 conversations still use WeeklyMenuPlanService;
      // group conversations route through this one.
      container.registerLazySingleton<GroupWeeklyMenuPlanRepository>(
        () => FirebaseGroupWeeklyMenuPlanRepository(
          authRepository: container<auth.AuthRepository>(),
          auditRepository: container<FirebaseAuditRepository>(),
        ),
      );
      container.registerLazySingleton<GroupWeeklyMenuPlanService>(
        () => GroupWeeklyMenuPlanService(
          repository: container<GroupWeeklyMenuPlanRepository>(),
        ),
      );

      // Live watcher for the group plan doc (content-only, no presence).
      container.registerLazySingleton<RealtimeGroupMenuModule>(
        () => RealtimeGroupMenuModule(
          repository: container<GroupWeeklyMenuPlanRepository>(),
        ),
      );

      // Search service for content discovery
      container.registerLazySingleton<SearchService>(() => SearchService());

      // Share service for content sharing
      container.registerLazySingleton<ShareService>(
        () => ShareService(
          getAnalytics: () => container.isRegistered<AnalyticsService>()
              ? container<AnalyticsService>()
              : null,
          getUserService: () => container.isRegistered<UserService>()
              ? container<UserService>()
              : null,
          getPermissionService: () => container<PermissionService>(),
          generateShortUrl: shortUrlFromLocator,
        ),
      );

      // Storage repository for storage operations
      container.registerLazySingleton<StorageRepository>(
        () => FirebaseStorageRepository(
          authRepository: container<auth.AuthRepository>(),
          auditRepository: container<FirebaseAuditRepository>(),
        ),
      );

      // Storage service for file management
      container.registerLazySingleton<StorageService>(
        () => StorageService(
          repository: container<StorageRepository>(),
          firestoreRepository: container<FirestoreRepository>(),
          offlineService: () => container.isRegistered<OfflineService>()
              ? container<OfflineService>()
              : null,
          permissionService: () => container<PermissionService>(),
        ),
      );

      // Image picker service for photo handling
      container.registerLazySingleton<ImagePickerService>(
        () => ImagePickerService(),
      );

      // Image upload service for upload coordination with retry and progress
      container.registerLazySingleton<ImageUploadService>(() {
        final retryManager = UploadRetryManager();
        // SocialModule registers and starts it. Both services are app-scoped,
        // so the listener needs no removal at logout.
        if (container.isRegistered<ConnectivityMonitoringService>()) {
          retryManager.initializeConnectivityMonitoring(
            container<ConnectivityMonitoringService>(),
          );
        }
        return ImageUploadService(
          storageService: container<StorageService>(),
          retryManager: retryManager,
        );
      });

      // Backup service for recipe data export and import
      container.registerLazySingleton<BackupService>(
        () => BackupService(
          recipeService: ServiceLocator.get<UnifiedRecipeService>,
          tagNames: () => ServiceLocator.get<FirebasePersonalTagRepository>()
              .namesOnServer(),
        ),
      );

      // Social media extractor for content extraction from social platforms
      container.registerLazySingleton<SocialMediaExtractor>(
        () => SocialMediaExtractor(),
      );

      // Extraction manager for multi-platform content extraction pipeline
      container.registerLazySingleton<ExtractionManager>(
        () => ExtractionManager(),
      );

      // Content detector for intelligent content type detection and classification
      container.registerLazySingleton<ContentDetectorService>(
        () => ContentDetectorService(),
      );
    } catch (e) {
      throw DIModuleException(
        name,
        'configuration',
        'Failed to configure content services',
        e,
      );
    }
  }

  @override
  Future<void> initialize() async {
    try {
      final container = GetIt.instance;

      // User-scoped services — only initialize if user session is active
      if (container.isRegistered<OfflineService>()) {
        // Initialize OfflineService FIRST - other services depend on its database
        final offlineService = container<OfflineService>();
        await offlineService.initialize();

        // Initialize UnifiedRecipeService (depends on OfflineService.database)
        final unifiedRecipeService = container<UnifiedRecipeService>();
        await unifiedRecipeService.initialize();

        // Menus are loaded by the picker or the first sharing operation.
        if (container.isRegistered<RecipeParserService>()) {
          await container<RecipeParserService>().init();
        }

        // Here and not only at app start: this also runs after a new sign-in.
        startRetagging();
      }

      // Validate app-scoped services are accessible
      final services = [
        container<MenuService>(),
        container<SearchService>(),
        container<ShareService>(),
        container<StorageService>(),
        container<ImagePickerService>(),
        container<BackupService>(),
      ];

      for (final service in services) {
        service.toString();
      }

      // Register site-specific recipe parsers for URL import
      _registerSiteParsers();
    } catch (e) {
      throw DIModuleException(
        name,
        'initialization',
        'Failed to initialize content services',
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
        'RecipeRepository': container<RecipeRepository>(),
        'MenuService': container<MenuService>(),
        'SearchService': container<SearchService>(),
        'ShareService': container<ShareService>(),
        'StorageService': container<StorageService>(),
        'ImagePickerService': container<ImagePickerService>(),
        'BackupService': container<BackupService>(),
        'SocialMediaExtractor': container<SocialMediaExtractor>(),
        'ExtractionManager': container<ExtractionManager>(),
        'ImportRateLimiter': container<ImportRateLimiter>(),
        'SiteConfigRepository': container<SiteConfigRepository>(),
      };

      // User-scoped services (only after login)
      if (container.isRegistered<UnifiedRecipeService>()) {
        services['UnifiedRecipeService'] = container<UnifiedRecipeService>();
        services['ImportManager'] = container<ImportManager>();
        services['OfflineService'] = container<OfflineService>();
        // LLM + parser services depend on ConsentService (user-scoped)
        services['RecipeParserService'] = container<RecipeParserService>();
        services['LlmService'] = container<LlmService>();
        services['LlmEnhancementService'] = container<LlmEnhancementService>();
        services['YouTubeImportStrategy'] = container<YouTubeImportStrategy>();
        services['TikTokPipeline'] = container<TikTokPipeline>();
        services['InstagramPipeline'] = container<InstagramPipeline>();
      }

      return await areServicesHealthy(services);
    } catch (e) {
      return false;
    }
  }

  /// Register site-specific recipe parsers for URL import.
  /// This method registers parsers for Swedish recipe websites (ICA.se, Arla.se, Koket.se, Recept.se)
  /// that are used by UrlImportStrategy to extract recipes with site-specific enhancements.
  void _registerSiteParsers() {
    // Register Swedish recipe site parsers
    SiteParserRegistry.register(IcaRecipeParser());
    SiteParserRegistry.register(ArlaRecipeParser());
    SiteParserRegistry.register(KoketRecipeParser());
    SiteParserRegistry.register(ReceptRecipeParser());
  }
}

/// Content module factory for easy instantiation.
class ContentModuleFactory {
  /// Create a new ContentModule instance.
  static ContentModule create() => ContentModule();

  /// Create ContentModule with custom configuration.
  static ContentModule createWithConfig({
    bool enableOfflineSync = true,
    bool enableCollaboration = true,
    bool enableImport = true,
  }) {
    // For now, return standard module
    // In future, this could customize the module based on config
    return ContentModule();
  }
}
