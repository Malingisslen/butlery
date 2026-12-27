/// Core module for foundational services.
/// This module handles the core application infrastructure including:
/// - Authentication services and repositories
/// - Local storage and persistence
/// - Analytics and monitoring
/// - Database repositories
/// This is the foundation module that other modules depend on.
library;

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

// Core interfaces
import 'package:butlery/core/di/interfaces/di_module.dart';
import 'package:butlery/core/di/interfaces/service_health.dart';
import 'package:butlery/core/di/modules/offline_registrations.dart';

// Repositories and interfaces
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/ocr_extraction_service.dart';
import 'package:butlery/services/tagging/ingredient_change_pr_service.dart';
import 'package:butlery/repositories/firebase/firebase_auth_repository.dart';
import 'package:butlery/repositories/interfaces/analytics_repository.dart';
import 'package:butlery/repositories/firebase/firebase_analytics_repository.dart';
import 'package:butlery/repositories/noop/noop_analytics_repository.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/interfaces/feedback_repository.dart';
import 'package:butlery/repositories/firebase/firebase_feedback_repository.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_change_request_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_change_request_repository.dart';
import 'package:butlery/repositories/interfaces/food_correction_repository.dart';
import 'package:butlery/repositories/firebase/firebase_food_correction_repository.dart';
import 'package:butlery/repositories/firebase/firebase_consent_repository.dart';
import 'package:butlery/repositories/firebase/firebase_data_export_repository.dart';
import 'package:butlery/repositories/interfaces/acquisition_repository.dart';
import 'package:butlery/repositories/firebase/firebase_acquisition_repository.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/persistence/auto_save_manager.dart';
import 'package:butlery/repositories/firestore_repository.dart';

// Core services
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/core/bootstrap/firestore_cache_wipe.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/auth/auth_mfa_service.dart';
import 'package:butlery/services/auth/session_revocation_service.dart';
import 'package:butlery/services/auth/sign_in_pass_request.dart';
import 'package:butlery/services/auth/password_reset_service.dart';
import 'package:butlery/services/auth/provider_sign_in_platform.dart';
import 'package:butlery/services/auth/provider_sign_in_service.dart';
import 'package:butlery/services/auth/sign_in_failure_reporter.dart';
import 'package:butlery/services/auth/guest_auth_service.dart';
import 'package:butlery/services/guest/guest_start_coordinator.dart';
import 'package:butlery/services/onboarding/starter_recipe_seeder.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/analytics/experiment_assignment.dart';
import 'package:butlery/services/analytics/user_property_bootstrap.dart';
import 'package:butlery/services/analytics/winback_attribution_service.dart';
import 'package:butlery/services/in_app_review_service.dart';
import 'package:butlery/services/theme_service.dart';
// Core providers
import 'package:butlery/core/providers/locale_provider.dart';

// Account/GDPR services
import 'package:butlery/services/account/account_deletion_service.dart';
import 'package:butlery/services/account/pending_retention_notice_store.dart';
import 'package:butlery/services/account/age_verification_service.dart';
import 'package:butlery/services/social/profile_searchability_service.dart';
import 'package:butlery/services/analytics/usage_tally_service.dart';
import 'package:butlery/services/account/data_export_service.dart';
import 'package:butlery/core/di/account_services_from_locator.dart';
import 'package:butlery/services/account/consent_service.dart';

// Feature flags
import 'package:butlery/services/feature_flags/feature_flag_service.dart';

// Beta feedback
import 'package:butlery/services/feedback/interaction_logger.dart';
import 'package:butlery/services/feedback/feedback_service.dart';

// Onboarding (BUT-743 — DI-injected; no FirebaseFirestore.instance reads)
import 'package:butlery/services/onboarding/onboarding_progress_service.dart';

// Security (SSL pinning factory for the shared HTTP client)
import 'package:butlery/services/security/pinned_http_client_factory.dart';

// PWA
import 'package:butlery/services/pwa_install_service.dart';
import 'package:butlery/repositories/interfaces/user_repository.dart';
import 'package:butlery/services/account/terms_acceptance.dart';

// Firebase dependencies

/// Core module providing foundational application services.
/// This module is the foundation of the dependency injection system and
/// must be initialized before all other modules. It provides:
/// - SharedPreferences for local storage
/// - Authentication repository and service
/// - Firestore repository for database access
/// - Persistence service for caching
/// - Analytics service for monitoring
class CoreModule implements DIModule {
  @override
  String get name => 'Core';

  @override
  List<Type> get dependencies => []; // No dependencies - foundation module

  @override
  List<Type> get provides {
    final services = <Type>[
      SharedPreferences,
      AuthRepository,
      AuthService,
      FirebaseAuditRepository,
      FirebaseConsentRepository,
      AcquisitionRepository,
      FirestoreRepository,
      PersistenceService,
      // Analytics services are available on all platforms (NoOp on web)
      AnalyticsRepository,
      AnalyticsService,
      ExperimentAssignment,
      WinbackAttributionService,
      InAppReviewService,
      AccountDeletionService,
      PendingRetentionNoticeStore,
      AgeVerificationService,
      GuestAuthService,
      GuestStartCoordinator,
      ProfileSearchabilityService,
      UsageTallyService,
      DataExportService,
      ConsentService,
      // Core providers
      LocaleProvider,
      ThemeService,
      // Feature flags
      FeatureFlagService,
      // Beta feedback
      FeedbackRepository,
      IngredientChangeRequestRepository,
      IngredientChangePrService,
      FoodCorrectionRepository,
      InteractionLogger,
      FeedbackService,
      // Auth MFA
      AuthMfaService,
      ProviderSignInService,
      PasswordResetService,
      // Onboarding progress (BUT-743)
      OnboardingProgressService,
    ];

    return services;
  }

  @override
  int get priority => 1; // Highest priority - initialize first

  @override
  Future<void> configureUserScope(GetIt container) async {
    final app = GetIt.instance;

    container.registerLazySingleton<ConsentService>(
      () => ConsentService(
        authRepository: app<AuthRepository>(),
        consentRepository: app<FirebaseConsentRepository>(),
      ),
      dispose: (s) => s.clearConsentCache(),
    );
  }

  @override
  Future<void> configure(GetIt container) async {
    try {
      // SharedPreferences must be registered first as many services depend on it
      final sharedPreferences = await SharedPreferences.getInstance();
      container.registerSingleton<SharedPreferences>(sharedPreferences);

      // Shared HTTP client for import pipeline and external API calls.
      // Reusing one client enables HTTP keep-alive connection pooling —
      // BUT-735: previously [HttpContentFetcher] allocated a fresh pinned
      // client per import (TLS handshake + DNS each call). This singleton
      // is now PinnedHttpClient-wrapped (BUT-427) so pinning still applies
      // to every consumer; pinning is a no-op for hosts without configured
      // pins.
      container.registerSingleton<http.Client>(
        PinnedHttpClientFactory.create(),
        dispose: (client) => client.close(),
      );

      // LocaleProvider for app language management
      container.registerSingleton<LocaleProvider>(LocaleProvider());

      // ThemeService for dark/light mode management
      container.registerSingleton<ThemeService>(ThemeService());

      // Feature flags for gradual rollouts and kill switches
      container.registerSingleton<FeatureFlagService>(FeatureFlagService());
      OCRExtractionService.bindFeatureFlags(
        () => container.isRegistered<FeatureFlagService>()
            ? container<FeatureFlagService>()
            : null,
      );

      // Core repositories form the foundation of the data access layer
      container.registerSingleton<AuthRepository>(
        FirebaseAuthRepository(
          requestSignInPass: () => requestSignInPass(
            FirebaseFunctions.instanceFor(region: 'europe-west1'),
          ),
        ),
      );

      // Audit repository (persistent audit logging)
      container.registerLazySingleton<FirebaseAuditRepository>(
        () => FirebaseAuditRepository(),
      );

      // Consent repository for GDPR Article 7 compliance (consent management)
      container.registerLazySingleton<FirebaseConsentRepository>(
        () => FirebaseConsentRepository(
          authRepository: container<AuthRepository>(),
          auditRepository: container<FirebaseAuditRepository>(),
        ),
      );

      // BUT-612: Acquisition attribution repository — first-write-wins
      // mirror of the campaign_click UTM data for server-side cohorting.
      container.registerLazySingleton<AcquisitionRepository>(
        () => FirebaseAcquisitionRepository(
          authRepository: container<AuthRepository>(),
          auditRepository: container<FirebaseAuditRepository>(),
        ),
      );

      // FirestoreRepository provides centralized Firestore access
      container.registerSingleton<FirestoreRepository>(FirestoreRepository());

      // Analytics repository for analytics operations
      // IMPORTANT: Must be registered BEFORE AuthService (which depends on it)
      // Uses FirebaseAnalyticsRepository on native platforms, NoOpAnalyticsRepository on web
      // Register appropriate repository based on platform
      container.registerSingleton<AnalyticsRepository>(
        kIsWeb ? NoOpAnalyticsRepository() : FirebaseAnalyticsRepository(),
      );

      // Analytics service for monitoring and tracking (available on all platforms)
      container.registerSingleton<AnalyticsService>(
        AnalyticsService(
          repository: container<AnalyticsRepository>(),
          winbackAttribution: () => container<WinbackAttributionService>(),
        ),
      );
      AnalyticsService.bindTryLog(
        () => container.isRegistered<AnalyticsService>()
            ? container<AnalyticsService>()
            : null,
      );

      // BUT-639/830: lifecycle-stage emitter. Single instance shared by
      // session-start bootstrap (main.dart) and post-cook hooks (recipe-detail
      // VM) — see `UserPropertyBootstrap.emitLifecycle` for the contract.
      // Lazy because cold-start bootstrap reaches for it after consent.
      container.registerLazySingleton<UserPropertyBootstrap>(
        () => UserPropertyBootstrap(container<AnalyticsService>()),
      );

      // BUT-657: Experiment assignment helper. Stamps `exp_<name>` user
      // properties + emits `experiment_assigned` once per session. Lazy
      // because the only current consumer is win-back attribution at
      // session-start.
      container.registerLazySingleton<ExperimentAssignment>(
        () => ExperimentAssignment(container<AnalyticsService>()),
      );

      // BUT-691: Win-back conversion attribution. Reads `lastWinBack*`
      // bridge fields from the user doc at session start, slices the
      // session via ExperimentAssignment, and emits `winback_converted`
      // on the first meaningful action within 7 days. Lazy — bootstrap
      // happens once after login from main.dart.
      container.registerLazySingleton<WinbackAttributionService>(
        () => WinbackAttributionService(
          analytics: container<AnalyticsService>(),
          experimentAssignment: container<ExperimentAssignment>(),
          firestoreRepository: container<FirestoreRepository>(),
        ),
      );

      // BUT-678: in-app review prompt service (App Store / Play Store).
      // Lazy — only constructed when first rating is submitted.
      container.registerLazySingleton<InAppReviewService>(
        () => InAppReviewService(
          analytics: container<AnalyticsService>(),
        ),
      );

      // "Fortsätt med Google / Apple" (BUT-916, BUT-549): the provider SDKs
      // behind one seam, handed to AuthService, which delegates to it.
      container.registerSingleton<ProviderSignInService>(
        ProviderSignInService(
          authRepository: container<AuthRepository>(),
          platform: DeviceProviderSignInPlatform(),
          failureReporter: SignInFailureReporter.viaFunctions(
            FirebaseFunctions.instanceFor(region: 'europe-west1'),
          ),
        ),
      );

      // Authentication service is critical and needed by many other services
      // Note: Depends on AnalyticsService (available on all platforms)
      container.registerSingleton<AuthService>(
        AuthService(
          authRepository: container<AuthRepository>(),
          analyticsService: container<AnalyticsService>(),
          providerSignIn: container<ProviderSignInService>(),
          firestoreWritesSettled: () => FirestoreCacheWipe.writesSettled(
            () => container<FirestoreRepository>().firestore
                .waitForPendingWrites(),
          ),
          readCacheCleaner: (userId) async {
            if (!container.isRegistered<OfflineService>()) return;
            final offline = container<OfflineService>();
            if (!offline.isInitialized) return;
            OfflineRegistrations.stopLibraryCompletion(container);
            await offline.database.cacheDao.clearUserReadCaches(userId);
          },
        ),
        dispose: (s) => s.dispose(),
      );
      AutoSaveManager.defaultOwnerIdProvider = () =>
          container<AuthService>().currentUserId;

      // MFA service (extracted from AuthService for file size compliance)
      container.registerLazySingleton<AuthMfaService>(
        () => AuthMfaService(
          analyticsService: container<AnalyticsService>(),
          authRepository: container<AuthRepository>(),
          // P6-U09: the backup-code callables (mfa-backup-codes.ts).
          functions: FirebaseFunctions.instanceFor(region: 'europe-west1'),
        ),
      );

      // BUT-2481: "Logga ut från alla enheter".
      container.registerLazySingleton<SessionRevocationService>(
        () => SessionRevocationService(
          authRepository: container<AuthRepository>(),
          signOutAfterFailure: container<AuthService>().forceSignOut,
          functions: FirebaseFunctions.instanceFor(region: 'europe-west1'),
        ),
      );

      // Sets a new password from a reset link, signed out (BUT-2170).
      container.registerLazySingleton<PasswordResetService>(
        () => PasswordResetService(
          authRepository: container<AuthRepository>(),
        ),
      );

      // Persistence service for local data storage and caching
      container.registerLazySingleton<PersistenceService>(
        () => PersistenceService(
          currentUserId: () => container<AuthRepository>().currentUserId,
        ),
      );

      // Holds the Art. 12(4) retention notice on this device until it has been
      // read, so a killed or backgrounded app does not cost the one moment it
      // can be shown.
      container.registerLazySingleton<PendingRetentionNoticeStore>(
        () => PendingRetentionNoticeStore(),
      );

      // Account deletion service for GDPR Article 17 (Right to Erasure).
      // BUT-788: now a thin wrapper around the `requestAccountDeletion`
      // Cloud Function. Pre-CF deps:
      // OfflineService (local cache cleanup). Post-CF: AuthService signs out.
      container.registerLazySingleton<AccountDeletionService>(
        // BUT-1025: singleton access lives in the DI module (allow-listed),
        // not in the service. Region pin matches the CF deployment.
        () => buildAccountDeletionService(
          container,
          FirebaseFunctions.instanceFor(region: 'europe-west1'),
        ),
      );

      // BUT-1386 (ADR-0002): age-verification service wrapping the
      // `verifySignupAge` callable. The CF is now the authority for the age
      // gate and the sole writer of birthYear. Region pin matches the CF
      // deployment (mirrors AccountDeletionService's instanceFor wiring).
      container.registerLazySingleton<AgeVerificationService>(() {
        return AgeVerificationService(
          authService: container<AuthService>(),
          functions: FirebaseFunctions.instanceFor(region: 'europe-west1'),
        );
      });

      // BUT-920: guest sign-in and upgrade, and the guest start that runs
      // across the sign-in swapping the screen tree. The seeder resolves the
      // user-scoped recipe service only when it runs, after the sign-in has
      // pushed that scope.
      container.registerLazySingleton<GuestAuthService>(
        () => GuestAuthService(
          authRepository: container<AuthRepository>(),
          authService: container<AuthService>(),
          analyticsService: container<AnalyticsService>(),
          recordTerms: (uid) =>
              recordTermsAcceptance(container<UserRepository>(), uid),
        ),
      );
      container.registerLazySingleton<GuestStartCoordinator>(
        () => GuestStartCoordinator(
          guestAuth: () => container<GuestAuthService>(),
          authService: container<AuthService>(),
          ageVerification: () => container<AgeVerificationService>(),
          eraseGuest: () async {
            final result = await container<AccountDeletionService>()
                .deleteUserAccount(
                  reason: 'guest_start_failed',
                  timeout: AccountDeletionService.stuckGuestTimeout,
                );
            return result['cfCompleted'] == true;
          },
          seedStarterRecipes: (uid) => StarterRecipeSeeder(
            recipeService: GetIt.instance<UnifiedRecipeService>(),
            analytics: container<AnalyticsService>(),
          ).seed(uid: uid),
        ),
      );

      // BUT-1629: wrapper for the `setProfileSearchability` callable — the one
      // server-side path a minor can use to opt into people-search (the rules
      // hard-deny blocks every client write of isSearchable:true for a minor).
      // Region pin matches the CF deployment.
      container.registerLazySingleton<ProfileSearchabilityService>(() {
        return ProfileSearchabilityService(
          functions: FirebaseFunctions.instanceFor(region: 'europe-west1'),
        );
      });

      container.registerLazySingleton<UsageTallyService>(
        () => UsageTallyService(
          functions: () =>
              FirebaseFunctions.instanceFor(region: 'europe-west1'),
          hasConsent: () => hasAnalyticsConsent(container),
        ),
      );

      // BUT-501: residual-Firestore gateway for the data-export pipeline.
      // Used by every export manager that still touches collections without
      // a typed repository.
      container.registerLazySingleton<FirebaseDataExportRepository>(
        () => FirebaseDataExportRepository(
          firestore: container<FirestoreRepository>().firestore,
          authRepository: container<AuthRepository>(),
        ),
      );

      // Data export service for GDPR Article 20 (Right to Data Portability)
      container.registerLazySingleton<DataExportService>(
        () => buildDataExportService(
          container,
          FirebaseFunctions.instanceFor(region: 'europe-west1'),
        ),
      );

      // Consent service for GDPR Article 7 (Consent Management)
      // ConsentService: registered in configureUserScope

      // PWA install service (web only, lazy)
      container.registerLazySingleton<PwaInstallService>(
        () => PwaInstallService(
          persistence: () => container<PersistenceService>(),
        ),
      );

      // Beta feedback services
      container.registerLazySingleton<FeedbackRepository>(
        () => FirebaseFeedbackRepository(
          authRepository: container<AuthRepository>(),
          auditRepository: container<FirebaseAuditRepository>(),
        ),
      );
      container.registerLazySingleton<IngredientChangeRequestRepository>(
        () => FirebaseIngredientChangeRequestRepository(
          authRepository: container<AuthRepository>(),
          auditRepository: container<FirebaseAuditRepository>(),
        ),
      );
      container.registerLazySingleton<IngredientChangePrService>(
        () => IngredientChangePrService(
          functions: FirebaseFunctions.instanceFor(region: 'europe-west1'),
        ),
      );
      container.registerLazySingleton<FoodCorrectionRepository>(
        () => FirebaseFoodCorrectionRepository(
          authRepository: container<AuthRepository>(),
          functions: FirebaseFunctions.instanceFor(region: 'europe-west1'),
        ),
      );
      container.registerLazySingleton<InteractionLogger>(
        () => InteractionLogger(),
      );
      container.registerLazySingleton<FeedbackService>(
        () => FeedbackService(
          interactionLogger: container<InteractionLogger>(),
          feedbackRepository: container<FeedbackRepository>(),
          authRepository: container<AuthRepository>(),
        ),
      );

      // BUT-743: Onboarding progress service. Lazy because the cold-start
      // resume gate is the first consumer — no point constructing earlier.
      // Routed through FirestoreRepository so the residual
      // FirebaseFirestore.instance call-sites in main.dart and OnboardingView
      // can be removed.
      container.registerLazySingleton<OnboardingProgressService>(
        () => OnboardingProgressService(
          firestore: container<FirestoreRepository>().firestore,
          analytics: container.isRegistered<AnalyticsService>()
              ? container<AnalyticsService>()
              : null,
        ),
      );
    } catch (e) {
      throw DIModuleException(
        name,
        'configuration',
        'Failed to configure core services',
        e,
      );
    }
  }

  @override
  Future<void> initialize() async {
    try {
      // Get services from container
      final persistenceService = GetIt.instance<PersistenceService>();

      // Initialize PersistenceService first (Hive dependency)
      // Note: PersistenceService may not have explicit initialize method
      // Validate it's accessible instead
      persistenceService.toString(); // Basic validation

      // Initialize AnalyticsService and wire consent for GDPR compliance
      if (GetIt.instance.isRegistered<AnalyticsService>()) {
        final analyticsService = GetIt.instance<AnalyticsService>();
        await analyticsService.initialize();

        // Wire ConsentService so analytics respects user consent
        if (GetIt.instance.isRegistered<ConsentService>()) {
          final consentService = GetIt.instance<ConsentService>();
          analyticsService.setConsentService(consentService);
        }
      }
    } catch (e) {
      throw DIModuleException(
        name,
        'initialization',
        'Failed to initialize core services',
        e,
      );
    }
  }

  @override
  Future<bool> healthCheck() async {
    try {
      final container = GetIt.instance;

      // Check that all core services are registered and accessible
      final services = <String, dynamic>{
        'SharedPreferences': container<SharedPreferences>(),
        'AuthRepository': container<AuthRepository>(),
        'AuthService': container<AuthService>(),
        'FirestoreRepository': container<FirestoreRepository>(),
        'PersistenceService': container<PersistenceService>(),
      };

      // Add analytics services if they're registered (may not be available on web)
      if (container.isRegistered<AnalyticsRepository>()) {
        services['AnalyticsRepository'] = container<AnalyticsRepository>();
      }
      if (container.isRegistered<AnalyticsService>()) {
        services['AnalyticsService'] = container<AnalyticsService>();
      }

      return await areServicesHealthy(services);
    } catch (e) {
      return false;
    }
  }
}

/// Core module factory for easy instantiation.
class CoreModuleFactory {
  /// Create a new CoreModule instance.
  static CoreModule create() => CoreModule();

  /// Create CoreModule with custom configuration.
  static CoreModule createWithConfig({
    bool enableAnalytics = true,
    bool enablePersistence = true,
  }) {
    // For now, return standard module
    // In future, this could customize the module based on config
    return CoreModule();
  }
}
