/// UI module for ViewModel registration and UI-related services.
/// This module handles all UI-related services including ViewModels,
/// navigation, and UI state management. It registers all ViewModels
/// comprehensively to avoid runtime registration errors.
library;

import 'package:get_it/get_it.dart';

// Core interfaces
import 'package:butlery/core/di/interfaces/di_module.dart';

// All ViewModels
import 'package:butlery/viewmodels/menu/household_choice_sources.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/portion_household_reader.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/import/document_scan_service.dart';
import 'package:butlery/viewmodels/auth_viewmodel.dart';
import 'package:butlery/viewmodels/password_reset_viewmodel.dart';
import 'package:butlery/services/auth/password_reset_service.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/viewmodels/unified_recipe_viewmodel.dart';
import 'package:butlery/viewmodels/user_profile_viewmodel.dart';
import 'package:butlery/viewmodels/profile/profile_viewmodel.dart';
import 'package:butlery/viewmodels/account/pending_deletion_viewmodel.dart';
import 'package:butlery/services/account/pending_retention_notice_store.dart';
import 'package:butlery/viewmodels/conversations_viewmodel.dart';
import 'package:butlery/viewmodels/create_group_viewmodel.dart';
import 'package:butlery/viewmodels/group_invitations_viewmodel.dart';
import 'package:butlery/viewmodels/list_invitations_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/viewmodels/text_import_viewmodel.dart';
import 'package:butlery/viewmodels/import/background_import.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';
import 'package:butlery/viewmodels/photo_import_viewmodel.dart';
import 'package:butlery/viewmodels/archive_import_viewmodel.dart';
import 'package:butlery/viewmodels/friends_viewmodel.dart';
import 'package:butlery/viewmodels/shared_content/shared_content_coordinator_viewmodel.dart';
import 'package:butlery/viewmodels/shared_content/shared_menu_viewmodel.dart';
import 'package:butlery/viewmodels/shared_content/shared_recipe_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/viewmodels/realtime_menu_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/widgets/menu/calendar/read_household_roster.dart';
import 'package:butlery/viewmodels/menu/menu_generator.dart';
import 'package:butlery/viewmodels/universal_share_dialog_viewmodel.dart';
import 'package:butlery/viewmodels/cookbook_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/viewmodels/onboarding_viewmodel.dart';
import 'package:butlery/viewmodels/settings/my_content_decisions_viewmodel.dart';
import 'package:butlery/viewmodels/settings/my_reports_viewmodel.dart';
import 'package:butlery/viewmodels/social/activity_feed_viewmodel.dart';
import 'package:butlery/viewmodels/pantry/pantry_viewmodel.dart';
import 'package:butlery/viewmodels/ingredient_search_viewmodel.dart';

// Services dependencies
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/ingredient_match_service.dart';
import 'package:butlery/services/unified/unified_friends_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/unified/modules/social_recipe/social_recipe_coordinator.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/shopping/two_week_pair_store.dart';
import 'package:butlery/services/messaging_service.dart';
import 'package:butlery/repositories/interfaces/chat_group_repository.dart';
import 'package:butlery/services/image_picker_service.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/heirloom_bridge.dart';
import 'package:butlery/services/import/heirloom_uploader.dart';
import 'package:butlery/repositories/interfaces/storage_repository.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/account/account_deletion_service.dart';
import 'package:butlery/services/realtime/realtime_menu_service.dart';
import 'package:butlery/services/onboarding/onboarding_progress_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/moderation/report_outcomes_service.dart';
import 'package:butlery/services/moderation/report_service.dart';

// Dependencies from other modules
import 'package:butlery/core/di/modules/core_module.dart';
import 'package:butlery/core/di/modules/content_module.dart';
import 'package:butlery/core/di/modules/pantry_module.dart';
import 'package:butlery/core/di/modules/social_module.dart';
import 'package:butlery/core/di/modules/collaboration_module.dart';
import 'package:butlery/core/di/modules/messaging_module.dart';

/// UI module providing ViewModels and UI services.
/// This module registers all ViewModels that can be registered in DI.
/// ViewModels requiring instance-specific data (like RecipeDetailViewModel)
/// must be created manually in views.
class UIModule implements DIModule, HasFactoryTypes {
  @override
  String get name => 'UI';

  @override
  List<Type> get dependencies => [
    CoreModule,
    ContentModule,
    PantryModule,
    SocialModule,
    CollaborationModule,
    MessagingModule,
  ];

  @override
  List<Type> get provides => [
    // Core ViewModels
    AuthViewModel,
    PasswordResetViewModel,
    UserProfileViewModel,
    ProfileViewModel,
    PendingDeletionViewModel,

    // Recipe ViewModels
    RecipeListViewModel,
    UnifiedRecipeViewModel,
    SocialRecipeViewModel,
    RecipeFormViewModel,

    // Menu ViewModels
    MenuViewModel,
    RealtimeMenuViewModel,
    WeeklyMenuPlanViewModel,

    // Shopping ViewModels
    UnifiedShoppingViewModel,

    // Pantry ViewModel
    PantryViewModel,

    // Ingredient Search ViewModel
    IngredientSearchViewModel,

    // Social ViewModels
    FriendsViewModel,
    ActivityFeedViewModel,
    SharedContentCoordinatorViewModel,
    SharedMenuViewModel,
    SharedRecipeViewModel,
    CreateGroupViewModel,
    GroupInvitationsViewModel,
    ListInvitationsViewModel,
    // Import ViewModels
    BackgroundImport,
    TextImportViewModel,
    PhotoImportViewModel,
    ArchiveImportViewModel,

    // Communication ViewModels
    ConversationsViewModel,

    // Other ViewModels
    CollaborativeStatusViewModel,
    UniversalShareDialogViewModel,

    // Tagging ViewModels (singleton - maintains Firestore stream)
    PersonalTagViewModel,
    CookbookViewModel,

    // Onboarding ViewModel
    OnboardingViewModel,

    // Settings ViewModels
    MyReportsViewModel,
    MyContentDecisionsViewModel,
  ];

  /// Singletons registered in [configureUserScope]; every other type in
  /// [provides] is a `registerFactory` registration that health checks must
  /// verify with `isRegistered` instead of instantiating.
  static const Set<Type> _userScopedSingletons = {
    PersonalTagViewModel,
    CookbookViewModel,
    BackgroundImport,
  };

  @override
  Set<Type> get factoryTypes =>
      provides.where((t) => !_userScopedSingletons.contains(t)).toSet();

  @override
  int get priority => 100; // UI has lowest priority, runs after all other modules

  @override
  Future<void> configureUserScope(GetIt container) async {
    container.registerLazySingleton<PersonalTagViewModel>(
      () => PersonalTagViewModel(),
      dispose: (s) => s.dispose(),
    );
    container.registerLazySingleton<CookbookViewModel>(
      () => CookbookViewModel(),
      dispose: (s) => s.dispose(),
    );
    // In the user scope, so every sign-out stops a running import (BUT-2484).
    container.registerLazySingleton<BackgroundImport>(
      () => BackgroundImport(
        createViewModel: () => SmartImportViewModel(
          importManager: container<ImportManager>(),
        ),
      ),
      dispose: (s) => s.dispose(),
    );
  }

  @override
  Future<void> configure(GetIt container) async {
    try {
      // BUT-953 / BUT-2280: HeirloomBridge — singleton handoff slot between
      // PhotoImportView and the recipe form that saves the parsed recipe.
      container.registerLazySingleton<HeirloomBridge>(() => HeirloomBridge());
      container.registerLazySingleton<HeirloomUploader>(
        () => HeirloomUploader(
          storage: container<StorageRepository>(),
          permission: container<PermissionService>(),
        ),
      );

      // Auth ViewModel - Auth service dependency
      container.registerFactory<AuthViewModel>(
        () => AuthViewModel(
          authService: container<AuthService>(),
        ),
      );

      container.registerFactory<PasswordResetViewModel>(
        () => PasswordResetViewModel(
          resetService: container<PasswordResetService>(),
          authService: container<AuthService>(),
        ),
      );

      // User Profile ViewModel - Multiple services
      container.registerFactory<UserProfileViewModel>(
        () => UserProfileViewModel(
          container<UserService>(),
          container<ImagePickerService>(),
        ),
      );

      // Profile ViewModel - Auth, User, and Account Deletion services
      container.registerFactory<ProfileViewModel>(
        () => ProfileViewModel(
          authService: container<AuthService>(),
          userService: container<UserService>(),
          accountDeletionService: container<AccountDeletionService>(),
        ),
      );
      container.registerFactory<PendingDeletionViewModel>(
        () => PendingDeletionViewModel(
          accountDeletionService: container<AccountDeletionService>(),
          profileViewModel: container<ProfileViewModel>(),
          noticeStore: container<PendingRetentionNoticeStore>(),
        ),
      );
      // Recipe List ViewModel
      container.registerFactory<RecipeListViewModel>(
        () => RecipeListViewModel(
          recipeService: container<UnifiedRecipeService>(),
        ),
      );

      // Unified Recipe ViewModel - Zero dependencies (creates internal ViewModels)
      container.registerFactory<UnifiedRecipeViewModel>(
        () => UnifiedRecipeViewModel(),
      );

      // Social Recipe ViewModel - requires UnifiedFriendsService, UnifiedRecipeService, and UserService
      container.registerFactory<SocialRecipeViewModel>(
        () => SocialRecipeViewModel(
          friendsService: container<UnifiedFriendsService>(),
          recipeService: container<UnifiedRecipeService>(),
          userService: container<UserService>(),
        ),
      );

      // Recipe Form ViewModel - Optional services
      container.registerFactory<RecipeFormViewModel>(
        () => RecipeFormViewModel(),
      );
      // Menu ViewModel - Factory for proper lifecycle management
      container.registerFactory<MenuViewModel>(
        () => MenuViewModel(),
      );

      // Realtime Menu ViewModel - requires specific services
      container.registerFactory<RealtimeMenuViewModel>(
        () => RealtimeMenuViewModel(
          menuService: container<RealtimeMenuService>(),
          authService: container<AuthService>(),
        ),
      );

      container.registerLazySingleton<HouseholdChoiceSources>(
        () => HouseholdChoiceSources(),
      );

      container.registerLazySingleton<PortionHouseholdReader>(
        () => PortionHouseholdReader(
          ownProfile: () => container<UserService>().currentUserProfile,
          sources: container<HouseholdChoiceSources>(),
        ),
      );

      container.registerFactory<WeeklyMenuPlanViewModel>(
        () => WeeklyMenuPlanViewModel(
          householdChoices: container<HouseholdChoiceSources>(),
          portionHousehold: container<PortionHouseholdReader>(),
          service: container<WeeklyMenuPlanService>(),
          revisions: container<WeeklyMenuPlanService>().revisions,
          recipeService: container<UnifiedRecipeService>(),
          shoppingListGenerator: container<MenuShoppingListGenerator>(),
          weekPairs: container<TwoWeekPairStore>(),
          // BUT-2345: the overflow tray is restored through the
          // allergen-safe household pool, like the weekly-menu draft.
          safePool: () => MenuGenerator.readHouseholdSafePool(
            menuService: container<MenuService>(),
            recipeService: container<UnifiedRecipeService>(),
            userService: container<UserService>(),
          ),
          // BUT-2362: placement by who is home, and the calendar's marks.
          allergenScope: (plan) => MealAllergenScope.resolve(
            userService: container<UserService>(),
            plan: plan,
          ),
          allergenScopeOn: () =>
              MealAllergenScope.isOn(container<UserService>()),
          // BUT-2490: a dish on a fixed day it does not suit is marked.
          fixedDayRules: () =>
              container<UserService>().currentUserProfile?.recurringDayRules ??
              const [],
          fixedDayLexicon: () => container<LexiconProvider>().load(),
          // Hushållet del 5b: trips laid over the household week in memory.
          householdTrips: container.isRegistered<HouseholdTripService>()
              ? container<HouseholdTripService>()
              : null,
          tripRoster: () async => [
            for (final m in await readHouseholdRoster() ?? const []) m.memberId,
          ],
          weekWish: container.isRegistered<WeekWishes>()
              ? container<WeekWishes>().of
              : null,
        ),
      );
      // Unified Shopping ViewModel - Zero dependencies
      container.registerFactory<UnifiedShoppingViewModel>(
        () => UnifiedShoppingViewModel(),
      );

      // Friends ViewModel
      container.registerFactory<FriendsViewModel>(
        () => FriendsViewModel(
          friendsService: container<UnifiedFriendsService>(),
          userService: container<UserService>(),
        ),
      );

      // Activity Feed ViewModel
      container.registerFactory<ActivityFeedViewModel>(
        () => ActivityFeedViewModel(),
      );

      // Pantry ViewModel — depends on PantryService (user-scoped) and
      // IngredientRepository (app-scoped). Factory so each view gets a
      // fresh instance with its own debounce/search state.
      container.registerFactory<PantryViewModel>(
        () => PantryViewModel(
          pantryService: container<PantryService>(),
          ingredientRepository: container<IngredientRepository>(),
        ),
      );

      // Ingredient Search ViewModel — depends on IngredientMatchService
      // (user-scoped) and IngredientRepository (app-scoped). Factory so
      // each view gets a fresh instance with its own state.
      container.registerFactory<IngredientSearchViewModel>(
        () => IngredientSearchViewModel(
          matchService: container<IngredientMatchService>(),
          ingredientRepository: container<IngredientRepository>(),
          recipeService: container<UnifiedRecipeService>(),
        ),
      );

      // Shared Content Coordinator ViewModel - modular architecture
      container.registerFactory<SharedContentCoordinatorViewModel>(
        () => SharedContentCoordinatorViewModel(
          // ViewModels created internally if not provided
        ),
      );

      // The group page and a received copy each open one share on their own.
      container.registerFactory<SharedRecipeViewModel>(
        () => SharedRecipeViewModel(),
      );

      // Shared Menu ViewModel - Week 2 Task 1 Completion
      container.registerFactory<SharedMenuViewModel>(
        () => SharedMenuViewModel(),
      );

      // Create Group ViewModel
      container.registerFactory<CreateGroupViewModel>(
        () => CreateGroupViewModel(),
      );

      // Group Invitations ViewModel
      container.registerFactory<GroupInvitationsViewModel>(
        () => GroupInvitationsViewModel(
          friendsService: container<UnifiedFriendsService>(),
        ),
      );

      // List Invitations ViewModel
      container.registerFactory<ListInvitationsViewModel>(
        () => ListInvitationsViewModel(
          operations:
              container<UnifiedFriendsService>().invitations.listInvitations,
        ),
      );

      // Text Import ViewModel
      container.registerFactory<TextImportViewModel>(
        () => TextImportViewModel(
          importManager: container<ImportManager>(),
        ),
      );

      // Photo Import ViewModel
      container.registerLazySingleton<DocumentScanService>(
        () => DocumentScanService.withFlags(
          container.isRegistered<FeatureFlagService>()
              ? container<FeatureFlagService>()
              : null,
        ),
      );
      container.registerFactory<PhotoImportViewModel>(
        () => PhotoImportViewModel(
          importManager: container<ImportManager>(),
          documentScanner: container<DocumentScanService>(),
        ),
      );

      // Archive Import ViewModel
      container.registerFactory<ArchiveImportViewModel>(
        () => ArchiveImportViewModel(),
      );
      // Conversations ViewModel
      container.registerFactory<ConversationsViewModel>(
        () => ConversationsViewModel(
          messagingService: container<MessagingService>(),
          chatGroupRepository: container<ChatGroupRepository>(),
        ),
      );
      // Collaborative Status ViewModel
      container.registerFactory<CollaborativeStatusViewModel>(
        () => CollaborativeStatusViewModel(),
      );

      // Universal Share Dialog ViewModel - requires social coordinator and shopping services
      container.registerFactory<UniversalShareDialogViewModel>(
        () => UniversalShareDialogViewModel(
          socialRecipeCoordinator: container<SocialRecipeCoordinator>(),
          shoppingService: container<UnifiedShoppingService>(),
        ),
      );

      // Personal Tag ViewModel - Singleton (holds Firestore stream)
      // PersonalTagViewModel: registered in configureUserScope

      // Onboarding ViewModel — BUT-744 single source of truth.
      // Wires the progress service (BUT-743) so the wizard can persist
      // step-completion writes; userId is captured from PermissionService when
      // available so step writes don't have to thread it through every call.
      container.registerFactory<OnboardingViewModel>(
        () => OnboardingViewModel(
          progressService: container.isRegistered<OnboardingProgressService>()
              ? container<OnboardingProgressService>()
              : null,
          userId: container.isRegistered<PermissionService>()
              ? container<PermissionService>().currentUserId
              : null,
        ),
      );

      // BUT-537: My Reports ViewModel — surfaces the user's submitted
      // moderation reports for Google Play UGC appeal-policy compliance.
      container.registerFactory<MyReportsViewModel>(
        () => MyReportsViewModel(
          reportService: container<ReportService>(),
          reportOutcomesService: container<ReportOutcomesService>(),
        ),
      );

      container.registerFactory<MyContentDecisionsViewModel>(
        () => MyContentDecisionsViewModel(
          reportOutcomesService: container<ReportOutcomesService>(),
        ),
      );
    } catch (e) {
      throw DIModuleException(
        name,
        'configuration',
        'Failed to configure ViewModels: $e',
        e,
      );
    }
  }

  @override
  Future<void> initialize() async {
    // PersonalTagViewModel initializes lazily after user login (not during bootstrap).
    // Views call initialize() in their initState when auth context is available.
  }

  @override
  Future<bool> healthCheck() async {
    try {
      final container = GetIt.instance;

      // Verify that all ViewModels are registered
      final viewModelTypes = provides;

      for (final type in viewModelTypes) {
        if (!container.isRegistered(type: type)) {
          return false;
        }
      }

      return true;
    } catch (e) {
      return false;
    }
  }
}

/// UI module factory for easy instantiation.
class UIModuleFactory {
  /// Create a new UIModule instance.
  static UIModule create() => UIModule();
}

/// Note: ViewModels requiring instance-specific data cannot be registered in DI:
/// - RecipeDetailViewModel (needs Recipe instance)
/// - ChatViewModel (needs conversationId)
/// - CollaborativeShoppingViewModel (needs listId)
/// - AddMembersToGroupViewModel (needs groupId)
/// - RecipeSelectionViewModel (needs targetFriend)
/// These must be created manually in views with required data.
