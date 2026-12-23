/// Messaging module for direct messaging and notifications.
/// This module handles all messaging-related functionality including:
/// - Direct messaging between users
/// - Group conversations
/// - Push notifications via FCM
/// - Message status tracking
/// - Typing indicators
/// Depends on Core Module and Social Module for foundational services.
library;

import 'package:get_it/get_it.dart';
import 'package:meta/meta.dart';

// Core interfaces
import 'package:butlery/core/di/attribution_from_locator.dart';
import 'package:butlery/core/di/interfaces/di_module.dart';
import 'package:butlery/core/di/interfaces/service_health.dart';

// Dependencies from Core Module
import 'package:butlery/repositories/interfaces/auth_repository.dart';

// Dependencies from Social Module (for notifications)
import 'package:butlery/repositories/interfaces/notifications_repository.dart';
import 'package:butlery/repositories/firebase/firebase_notifications_repository.dart';
import 'package:butlery/repositories/interfaces/notification_history_repository.dart';
import 'package:butlery/repositories/firebase/firebase_notification_history_repository.dart';
import 'package:butlery/repositories/interfaces/notification_batch_repository.dart';
import 'package:butlery/repositories/firebase/firebase_notification_batch_repository.dart';
import 'package:butlery/repositories/interfaces/notification_analytics_repository.dart';
import 'package:butlery/repositories/firebase/firebase_notification_analytics_repository.dart';
import 'package:butlery/repositories/interfaces/device_repository.dart';
import 'package:butlery/repositories/firebase/firebase_device_repository.dart';

// Messaging repositories and interfaces
import 'package:butlery/repositories/interfaces/messaging_repository.dart';
import 'package:butlery/repositories/firebase/firebase_messaging_repository.dart';
import 'package:butlery/repositories/firebase/firebase_chat_group_repository.dart';
import 'package:butlery/repositories/interfaces/chat_group_repository.dart';

// Messaging services
import 'package:butlery/services/messaging_service.dart';
import 'package:butlery/services/messaging/household_poll_resolution.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/messaging/message_reactions_service.dart';
import 'package:butlery/services/presence_service.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:butlery/services/notifications/notification_service.dart';
import 'package:butlery/services/notifications/notification_permission_service.dart';
import 'package:butlery/services/notifications/fcm_service.dart';
import 'package:butlery/services/notifications/push_token_ownership.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/social/blocking/blocked_user_filter.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/menu/group_weekly_menu_plan_service.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/repositories/firebase/firebase_shared_menu_repository.dart';

// Firestore repository
import 'package:butlery/repositories/firestore_repository.dart';

// Import dependency modules
import 'package:butlery/core/di/modules/core_module.dart';
import 'package:butlery/core/di/modules/social_module.dart';

/// Messaging module providing direct messaging and notification services.
/// This module handles all messaging functionality and depends on both
/// Core and Social modules. It provides:
/// - Direct messaging between users
/// - Group conversation management
/// - Message status tracking and delivery
/// - Typing indicators and real-time features
/// - Push notification integration
/// - Message history and synchronization
class MessagingModule implements DIModule {
  @override
  String get name => 'Messaging';

  @override
  List<Type> get dependencies => [CoreModule, SocialModule];

  @override
  List<Type> get provides => [
    MessagingRepository,
    // BUT-1838: registered below and consumed by three ViewModels, so it
    // belongs in the declared surface — this list is what the DI health check
    // verifies, and a registration missing from it is a resolution failure
    // nothing warns about until a screen opens.
    ChatGroupRepository,
    MessagingService,
    MessageReactionsService,
    PresenceService,
    NotificationsRepository, // Also provides notifications repository
    NotificationHistoryRepository,
    NotificationBatchRepository,
    NotificationAnalyticsRepository,
    DeviceRepository,
    NotificationService,
    NotificationPermissionService,
    FCMService,
    PushTokenOwnership,
  ];

  @override
  int get priority => 30; // After Core (1), Content (10), and Social (20)

  /// Where a menu poll in a household's chat lands (BUT-2561); null when the
  /// week scope or the household store is not registered.
  @visibleForTesting
  static HouseholdPollTarget? householdPollTarget() {
    final scope = ServiceLocator.tryGet<HouseholdWeekScope>();
    final households = ServiceLocator.tryGet<HouseholdRepository>();
    if (scope == null || households == null) return null;
    return HouseholdPollTarget(
      householdIdFor: scope.householdIdFor,
      membersOf: (householdId) async =>
          (await households.read(householdId))?.memberUserIds.toSet(),
      closerIsAdult: () =>
          ServiceLocator.tryGet<UserService>()
              ?.currentUserProfile
              ?.isAccountAdult ??
          false,
    );
  }

  @override
  Future<void> configureUserScope(GetIt container) async {
    final appScope = GetIt.instance;

    container.registerLazySingleton<MessagingService>(
      () => MessagingService(
        messagingRepository: appScope<MessagingRepository>(),
        chatGroupRepository: appScope<ChatGroupRepository>(),
        authRepository: appScope<AuthRepository>(),
        reactionsService: appScope<MessageReactionsService>(),
        getNotificationService: () => container<NotificationService>(),
        blockFilter: ServiceLocator.tryGet<BlockedUserFilter>,
        weeklyPlanService: ServiceLocator.tryGet<WeeklyMenuPlanService>,
        groupPlanService: ServiceLocator.tryGet<GroupWeeklyMenuPlanService>,
        recipeService: ServiceLocator.tryGet<UnifiedRecipeService>,
        attribution: attributionSourceFromLocator(),
        householdTarget: householdPollTarget,
      ),
    );

    container.registerLazySingleton<PresenceService>(
      () => PresenceService(
        firestoreRepository: appScope<FirestoreRepository>(),
        authRepository: appScope<AuthRepository>(),
        database: FirebaseDatabase.instance,
      ),
      dispose: (s) => s.dispose(),
    );

    container.registerLazySingleton<NotificationService>(
      () => NotificationService(
        notificationsRepository: appScope<NotificationsRepository>(),
        authRepository: appScope<AuthRepository>(),
        historyRepository: appScope<NotificationHistoryRepository>(),
        deviceRepository: appScope<DeviceRepository>(),
        analyticsRepository: appScope<NotificationAnalyticsRepository>(),
        fcmService: appScope<FCMService>(),
        tokenOwnership: appScope<PushTokenOwnership>(),
        getConsentService: () => container.isRegistered<ConsentService>()
            ? container<ConsentService>()
            : null,
      ),
      dispose: (s) => s.resetForLogout(),
    );
  }

  @override
  Future<void> configure(GetIt container) async {
    try {
      // Messaging repository for direct messages and conversations
      container.registerLazySingleton<MessagingRepository>(
        () => FirebaseMessagingRepository(),
      );

      // BUT-1838: chat groups. Read-only from the app; every membership change
      // goes through a Cloud Function, which is what keeps the
      // minor-membership gate unbypassable.
      container.registerLazySingleton<ChatGroupRepository>(
        () => FirebaseChatGroupRepository(
          authRepository: container<AuthRepository>(),
        ),
      );

      // Notifications repository (if not already registered by Social Module)
      if (!container.isRegistered<NotificationsRepository>()) {
        container.registerLazySingleton<NotificationsRepository>(
          () => FirebaseNotificationsRepository(
            authRepository: container<AuthRepository>(),
          ),
        );
      }
      // MessageReactionsService - handles emoji reactions on messages
      container.registerLazySingleton<MessageReactionsService>(
        () => MessageReactionsService(
          firestoreRepository: container<FirestoreRepository>(),
          authRepository: container<AuthRepository>(),
        ),
      );

      // MessagingService, PresenceService, NotificationService: registered in configureUserScope

      // Notification history repository for dedup and delivery tracking
      container.registerLazySingleton<NotificationHistoryRepository>(
        () => FirebaseNotificationHistoryRepository(
          authRepository: container<AuthRepository>(),
        ),
      );

      // Device repository for FCM token and device management
      container.registerLazySingleton<DeviceRepository>(
        () => FirebaseDeviceRepository(
          authRepository: container<AuthRepository>(),
        ),
      );

      // Notification batch repository for batch aggregation
      container.registerLazySingleton<NotificationBatchRepository>(
        () => FirebaseNotificationBatchRepository(
          authRepository: container<AuthRepository>(),
        ),
      );

      // BUT-504: notification analytics persistence (delivery + engagement),
      // extracted so NotificationAnalyticsManager no longer holds Firestore.
      container.registerLazySingleton<NotificationAnalyticsRepository>(
        () => FirebaseNotificationAnalyticsRepository(
          firestore: container<FirestoreRepository>().firestore,
        ),
      );

      // NotificationService: registered in configureUserScope

      // BUT-414: Android 13+ POST_NOTIFICATIONS runtime permission gate.
      // App-scoped because it holds no user state — it only wraps the plugin.
      container.registerLazySingleton<NotificationPermissionService>(
        () => NotificationPermissionService(),
      );

      // App-scoped: it settles what one account left when the next signs in.
      container.registerLazySingleton<PushTokenOwnership>(
        () => PushTokenOwnership(),
      );

      // BUT-782: FCMService is app-scoped (Firebase Messaging singleton +
      // notification channels are app-level). User-scoped callbacks +
      // ConsentService are passed via initialize() from NotificationService.
      container.registerLazySingleton<FCMService>(
        () => FCMService(
          tokenOwnership: container<PushTokenOwnership>(),
          getUserService: () => container.isRegistered<UserService>()
              ? container<UserService>()
              : null,
          getRecipeRepository: () => container<RecipeRepository>(),
          getSharedMenuRepository: () =>
              container<FirebaseSharedMenuRepository>(),
          getRecipeService: () => container<UnifiedRecipeService>(),
          getPermissionService: () => container<PermissionService>(),
        ),
        dispose: (s) => s.dispose(),
      );
    } catch (e) {
      throw DIModuleException(
        name,
        'configuration',
        'Failed to configure messaging services',
        e,
      );
    }
  }

  @override
  Future<void> initialize() async {
    try {
      final container = GetIt.instance;

      // Validate app-scoped services
      final messagingRepository = container<MessagingRepository>();
      messagingRepository.toString();
      final reactionsService = container<MessageReactionsService>();
      reactionsService.toString();

      // User-scoped services — only initialize if available (persisted session)
      if (container.isRegistered<MessagingService>()) {
        container<MessagingService>().toString();
      }

      if (container.isRegistered<PresenceService>()) {
        final presenceService = container<PresenceService>();
        await presenceService.initialize();
      }

      if (container.isRegistered<NotificationService>()) {
        try {
          final notificationService = container<NotificationService>();
          await notificationService.initialize();
        } catch (e) {
          // NotificationService initialization may fail (e.g. FCM not available on web)
          // but should not block app startup
        }
      }
    } catch (e) {
      throw DIModuleException(
        name,
        'initialization',
        'Failed to initialize messaging services',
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
        'MessagingRepository': container<MessagingRepository>(),
        'MessageReactionsService': container<MessageReactionsService>(),
      };

      // User-scoped services (only after login)
      if (container.isRegistered<MessagingService>()) {
        services['MessagingService'] = container<MessagingService>();
      }
      if (container.isRegistered<PresenceService>()) {
        services['PresenceService'] = container<PresenceService>();
      }
      if (container.isRegistered<NotificationsRepository>()) {
        services['NotificationsRepository'] =
            container<NotificationsRepository>();
      }
      if (container.isRegistered<NotificationService>()) {
        services['NotificationService'] = container<NotificationService>();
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

/// Messaging module factory for easy instantiation.
class MessagingModuleFactory {
  /// Create a new MessagingModule instance.
  static MessagingModule create() => MessagingModule();

  /// Create MessagingModule with custom configuration.
  static MessagingModule createWithConfig({
    bool enablePushNotifications = true,
    bool enableTypingIndicators = true,
    bool enableMessageStatus = true,
    bool enableGroupMessaging = true,
  }) {
    // For now, return standard module
    // In future, this could customize the module based on config
    return MessagingModule();
  }
}
