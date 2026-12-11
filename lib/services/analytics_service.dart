/// Analytics service facade for tracking user interactions and app metrics.
///
/// **North Star Metric (P8-14):** "Recipes interacted with per week"
/// Computed from existing events: recipe_viewed, recipe_cooked, recipe_edited.
/// Define as a Firebase Analytics audience or BigQuery query over these events.

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:butlery/repositories/interfaces/analytics_repository.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/services/analytics/analytics_events.dart';
import 'package:butlery/services/analytics/trackers/trackers.dart';
import 'package:butlery/services/analytics/winback_attribution_service.dart';
import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart' as app_logger;

/// Analytics service facade that delegates to specialized tracker modules.
/// **GDPR Compliance**: Checks user consent before logging analytics events
/// as required by GDPR Article 7. Auth/security events (login, logout, account
/// deletion) are exempt from consent requirements as they are necessary for
/// service operation.
class AnalyticsService extends BaseService {
  final AnalyticsRepository _repository;
  ConsentService? _consentService;

  // Tracker modules
  late final RecipeEventsTracker _recipeTracker;
  late final MenuEventsTracker _menuTracker;
  late final ShoppingEventsTracker _shoppingTracker;
  late final SocialEventsTracker _socialTracker;
  late final ImportEventsTracker _importTracker;
  late final ParseEventsTracker _parseTracker;
  late final SystemEventsTracker _systemTracker;

  /// A link rather than the instance because the win-back service itself
  /// holds this service, so neither can be built first.
  final WinbackAttributionService Function() _winbackLink;

  AnalyticsService({
    required AnalyticsRepository repository,
    required WinbackAttributionService Function() winbackAttribution,
  }) : _repository = repository,
       _winbackLink = winbackAttribution {
    _recipeTracker = RecipeEventsTracker(repository: _repository);
    _menuTracker = MenuEventsTracker(repository: _repository);
    _shoppingTracker = ShoppingEventsTracker(repository: _repository);
    _socialTracker = SocialEventsTracker(repository: _repository);
    _importTracker = ImportEventsTracker(
      repository: _repository,
      parentService: this,
    );
    _parseTracker = ParseEventsTracker(repository: _repository);
    _systemTracker = SystemEventsTracker(
      repository: _repository,
      parentService: this,
    );
  }

  @override
  String get serviceName => 'AnalyticsService';

  // Tracker accessors for modular usage
  RecipeEventsTracker get recipe => _recipeTracker;
  MenuEventsTracker get menu => _menuTracker;
  ShoppingEventsTracker get shopping => _shoppingTracker;
  SocialEventsTracker get social => _socialTracker;
  ImportEventsTracker get import => _importTracker;
  ParseEventsTracker get parse => _parseTracker;
  SystemEventsTracker get system => _systemTracker;

  /// Where [tryLog] finds the service. Static because its callers include
  /// static helpers and widgets that hold no service; bound once, at
  /// registration, and read on every call so a re-registered service is the
  /// one that answers.
  static AnalyticsService? Function() _tryLogSource = _noAnalytics;

  static AnalyticsService? _noAnalytics() => null;

  static void bindTryLog(AnalyticsService? Function() source) {
    _tryLogSource = source;
  }

  @visibleForTesting
  static void unbindTryLog() {
    _tryLogSource = _noAnalytics;
  }

  /// BUT-766: fire-and-forget null-guarded analytics emission helper.
  ///
  /// Centralises the `null-guard → logEvent` shape that recurred at 7 call
  /// sites pre-extraction. Resolves [AnalyticsService] through the source
  /// bound at registration, no-ops in degraded mode (nothing bound or
  /// registered), and swallows internal `logEvent` failures so a best-effort
  /// metric never cascades into a user-visible failure.
  ///
  /// Sites that need a different shape (e.g. dedup, async/await on completion,
  /// custom error reaction) should still call [logEvent] directly. Sites
  /// using domain-specific tracker methods (e.g. `logRecipeShared`) are
  /// unaffected.
  static void tryLog(String name, {Map<String, Object>? parameters}) {
    try {
      final analytics = _tryLogSource();
      if (analytics == null) return;
      analytics
          .logEvent(name: name, parameters: parameters)
          .catchError((Object _) {});
    } catch (_) {
      // The source should not throw, but be defensive — a logging helper that
      // throws is worse than one that silently misses an event.
    }
  }

  /// Set consent service for GDPR compliance checking
  void setConsentService(ConsentService consentService) {
    _consentService = consentService;
    _recipeTracker.setConsentService(consentService);
    _menuTracker.setConsentService(consentService);
    _shoppingTracker.setConsentService(consentService);
    _socialTracker.setConsentService(consentService);
    _importTracker.setConsentService(consentService);
    _parseTracker.setConsentService(consentService);
    _systemTracker.setConsentService(consentService);
    app_logger.AppLogger.info(
      '[AnalyticsService] Consent service configured for GDPR compliance',
    );
  }

  Future<bool> _hasAnalyticsConsent() async {
    return ConsentService.checkSafely(
      _consentService,
      ConsentPurpose.analytics,
      logTag: 'AnalyticsService',
    );
  }

  @override
  Future<void> initialize() async {
    await super.initialize();
    await executeServiceOperation(
      () async => await _repository.initialize(),
      operationName: 'Initialize analytics',
      requiresAuth: false,
      requiresNetwork: false,
    );
  }

  /// Get the analytics observer for navigation tracking
  dynamic get observer => _repository.observer;

  /// BUT-786: install/refresh the per-session UUID. Called from `main.dart`
  /// on cold start AND on resume-after-long-background. Pass `null` to clear.
  /// Every subsequent event automatically carries `session_id` via the
  /// repository's sanitize chokepoint — callers don't need to thread it.
  void setSessionId(String? sessionId) {
    _repository.setSessionId(sessionId);
  }

  /// Current session id if installed; `null` until `setSessionId` runs.
  String? get currentSessionId => _repository.currentSessionId;

  /// BUT-803 (PA5): pin the analytics user identifier. Call on auth-state
  /// transitions: pass `user.uid` on signed-in, `null` on signed-out.
  /// GDPR: the underlying SDK only sends this once collection is enabled
  /// post-consent — calling before consent is a no-op on the wire.
  Future<void> setUserId(String? userId) async {
    await _repository.setUserId(userId);
  }

  /// Toggle the underlying analytics SDK's collection flag.
  /// Called from `main._enableCollectionIfConsented()` after the consent
  /// check — not guarded by a consent check here because the caller is the
  /// gate. Exempt from our in-service consent wrapper by design.
  Future<void> setAnalyticsCollectionEnabled(bool enabled) async {
    await _repository.setAnalyticsCollectionEnabled(enabled);
  }

  // Auth events (exempt from consent - necessary for service operation)

  Future<void> logLogin({required String method}) async {
    await _repository.logLogin(loginMethod: method);
  }

  Future<void> logSignUp({required String method}) async {
    await _repository.logSignUp(signUpMethod: method);
  }

  Future<void> logLogout() async {
    await _repository.logLogout();
  }

  Future<void> logAccountDeleted(Map<String, dynamic> parameters) async {
    await executeServiceOperation(
      () async => await _repository.logAccountDeleted(parameters),
      operationName: 'Log account deletion',
      requiresAuth: false,
      requiresNetwork: false,
    );
  }

  // Generic event methods

  Future<void> setUserProperties({
    int? recipeCount,
    bool? hasUsedImport,
    bool? hasSharedRecipe,
    bool? hasCooked,
  }) async {
    if (!await _hasAnalyticsConsent()) return;
    await _repository.setUserProperties(
      recipeCount: recipeCount,
      hasUsedImport: hasUsedImport,
      hasSharedRecipe: hasSharedRecipe,
      hasCooked: hasCooked,
    );
  }

  /// Generic single-property setter for milestone user properties (BUT-618 etc).
  /// Use `setUserProperties` for the typed bulk path; this one is for ad-hoc
  /// activation flags that don't belong on the typed API.
  Future<void> setUserProperty({
    required String name,
    required String? value,
  }) async {
    if (!await _hasAnalyticsConsent()) return;
    await _repository.setUserProperty(name: name, value: value);
  }

  Future<void> logEvent({
    required String name,
    Map<String, Object>? parameters,
  }) async {
    if (!await _hasAnalyticsConsent()) return;
    await executeServiceOperation(
      () async =>
          await _repository.logEvent(name: name, parameters: parameters),
      operationName: 'Log event: $name',
      requiresAuth: false,
      requiresNetwork: false,
    );

    _probeWinbackAttribution(name);
  }

  /// Cached handle to the singleton — resolved on first probe, then
  /// reused. Keeps the analytics hot path off the ServiceLocator map.
  /// `_winbackResolved` is set even on lookup failure so unit tests that
  /// don't register the service don't pay the try/catch cost on every
  /// event.
  WinbackAttributionService? _winbackAttribution;
  bool _winbackResolved = false;

  /// BUT-691: probe an event for win-back conversion attribution.
  ///
  /// Fire-and-forget — we MUST NOT block the event path on a Firestore
  /// round-trip. Self-recursion (winback_converted re-triggering this
  /// probe) is guarded inside the service. Called from `logEvent` AND
  /// the three typed delegates (`logImportSuccess`, `logRecipeCooked`,
  /// `logMenuGenerated`) — those bypass `logEvent` entirely.
  ///
  /// Hot-path optimization: when the service has no win-back context
  /// (the 99% case — user never received a win-back, or already
  /// attributed this session), we skip the call entirely.
  void _probeWinbackAttribution(String eventName) {
    if (!_winbackResolved) {
      try {
        _winbackAttribution = _winbackLink();
      } catch (_) {
        // Service unregistered — typical in unit tests.
      }
      _winbackResolved = true;
    }
    final service = _winbackAttribution;
    if (service == null || !service.hasContext) return;
    // ignore: discarded_futures — intentional fire-and-forget; the
    // service swallows its own errors so this future cannot leak.
    service.attemptAttribution(eventName);
  }

  Future<void> logScreenView({
    required String screenName,
    Map<String, Object>? parameters,
  }) async {
    if (!await _hasAnalyticsConsent()) return;
    await executeServiceOperation(
      () async {
        await _repository.logEvent(
          name: AnalyticsEvents.screenViewed,
          parameters: {'screen_name': screenName, ...?parameters},
        );
      },
      operationName: 'Log screen view',
      requiresAuth: false,
      requiresNetwork: false,
    );
  }

  // Delegate methods for backward compatibility

  Future<void> logImportStarted({
    required String source,
    String? platform,
    String? sessionId,
    String imageFormat = 'unknown',
  }) => _importTracker.logImportStarted(
    source: source,
    platform: platform,
    sessionId: sessionId,
    imageFormat: imageFormat,
  );

  Future<void> logImportSuccess({
    required String source,
    String? platform,
    int? recipeLength,
    String? sessionId,
    String imageFormat = 'unknown',
    String imageFormatSent = 'unknown',
  }) async {
    await _importTracker.logImportSuccess(
      source: source,
      platform: platform,
      recipeLength: recipeLength,
      sessionId: sessionId,
      imageFormat: imageFormat,
      imageFormatSent: imageFormatSent,
    );
    // BUT-691: typed path bypasses `logEvent`, so probe directly here.
    _probeWinbackAttribution(AnalyticsEvents.importSuccess);
  }

  Future<void> logImportCancelled({
    required String source,
    String? sessionId,
  }) => _importTracker.logImportCancelled(source: source, sessionId: sessionId);

  Future<void> logRecipeCreated({
    required String source,
    bool hasImage = false,
  }) => _recipeTracker.logRecipeCreated(source: source, hasImage: hasImage);

  Future<void> logRecipeShared({
    required String method,
    String? recipeId,
    int recipientCount = 0,
  }) => _recipeTracker.logRecipeShared(
    method: method,
    recipeId: recipeId,
    recipientCount: recipientCount,
  );

  Future<void> logRecipeCooked({
    required String recipeId,
    required String mealType,
    bool isFirstTime = true,
    int? daysSinceLastCooked,
  }) async {
    await _recipeTracker.logRecipeCooked(
      recipeId: recipeId,
      mealType: mealType,
      isFirstTime: isFirstTime,
      daysSinceLastCooked: daysSinceLastCooked,
    );
    // BUT-691: typed path bypasses `logEvent`, so probe directly here.
    _probeWinbackAttribution(AnalyticsEvents.recipeCooked);
  }

  Future<void> logRecipeDeleted({
    required String recipeId,
    required String mealType,
    required bool isPersonal,
    required DateTime createdAt,
    int? daysSinceCreated,
  }) => _recipeTracker.logRecipeDeleted(
    recipeId: recipeId,
    mealType: mealType,
    isPersonal: isPersonal,
    createdAt: createdAt,
    daysSinceCreated: daysSinceCreated,
  );

  Future<void> logRecipeViewed({
    required String recipeId,
    required String recipeType,
    String? source,
  }) => _recipeTracker.logRecipeViewed(
    recipeId: recipeId,
    recipeType: recipeType,
    source: source,
  );

  Future<void> logRecipeEdited({
    required String recipeId,
    List<String>? fieldsChanged,
  }) => _recipeTracker.logRecipeEdited(
    recipeId: recipeId,
    fieldsChanged: fieldsChanged,
  );

  Future<void> logRecipeCopied({required String recipeId}) =>
      _recipeTracker.logRecipeCopied(recipeId: recipeId);

  Future<void> logRecipeOriginalTextRead() =>
      _recipeTracker.logRecipeOriginalTextRead();

  Future<void> logRecipeImageUploaded({
    required String recipeId,
    required int imageCount,
    String? uploadSource,
  }) => _recipeTracker.logRecipeImageUploaded(
    recipeId: recipeId,
    imageCount: imageCount,
    uploadSource: uploadSource,
  );

  Future<void> logRecipeSearchPerformed({
    required String searchQuery,
    required int resultsCount,
    List<String>? filtersApplied,
  }) => _recipeTracker.logRecipeSearchPerformed(
    searchQuery: searchQuery,
    resultsCount: resultsCount,
    filtersApplied: filtersApplied,
  );

  /// BUT-1322: household-size preference set/changed/cleared (Settings save).
  Future<void> logHouseholdSizeChanged({int? previousSize, int? newSize}) =>
      _recipeTracker.logHouseholdSizeChanged(
        previousSize: previousSize,
        newSize: newSize,
      );

  /// BUT-1322: portion scaling applied on a recipe surface.
  /// `source`: 'household_default' (auto on open) | 'manual_override'.
  Future<void> logPortionScalingApplied({
    required String recipeId,
    required String source,
    required int fromPortions,
    required int toPortions,
  }) => _recipeTracker.logPortionScalingApplied(
    recipeId: recipeId,
    source: source,
    fromPortions: fromPortions,
    toPortions: toPortions,
  );

  Future<void> logMenuGenerated({
    required int recipeCount,
    required String method,
  }) async {
    await _menuTracker.logMenuGenerated(
      recipeCount: recipeCount,
      method: method,
    );
    // BUT-691: typed path bypasses `logEvent`, so probe directly here.
    _probeWinbackAttribution(AnalyticsEvents.menuGenerated);
  }

  Future<void> logMenuGenerationStarted({int? promptLength}) =>
      _menuTracker.logMenuGenerationStarted(promptLength: promptLength);

  Future<void> logMenuGenerationFailed({
    required String errorCode,
    String? errorMessage,
  }) => _menuTracker.logMenuGenerationFailed(
    errorCode: errorCode,
    errorMessage: errorMessage,
  );

  Future<void> logMenuSaved({
    required String menuId,
    required int recipeCount,
    bool isShared = false,
  }) => _menuTracker.logMenuSaved(
    menuId: menuId,
    recipeCount: recipeCount,
    isShared: isShared,
  );

  Future<void> logMenuLoaded({required String menuId, bool isOwned = true}) =>
      _menuTracker.logMenuLoaded(menuId: menuId, isOwned: isOwned);

  Future<void> logMenuShared({
    required String menuId,
    required int recipientCount,
    String? shareMethod,
  }) => _menuTracker.logMenuShared(
    menuId: menuId,
    recipientCount: recipientCount,
    shareMethod: shareMethod,
  );

  Future<void> logMenuDeleted({required String menuId, String? reason}) =>
      _menuTracker.logMenuDeleted(menuId: menuId, reason: reason);

  Future<void> logShoppingListCreated({
    required String listId,
    required String listType,
    int? initialItemCount,
    String? source,
  }) => _shoppingTracker.logShoppingListCreated(
    listId: listId,
    listType: listType,
    initialItemCount: initialItemCount,
    source: source,
  );

  Future<void> logShoppingListItemAdded({
    required String listId,
    String? source,
    int? itemCount,
  }) => _shoppingTracker.logShoppingListItemAdded(
    listId: listId,
    source: source,
    itemCount: itemCount,
  );

  Future<void> logShoppingListItemChecked({
    required String listId,
    required int itemCount,
  }) => _shoppingTracker.logShoppingListItemChecked(
    listId: listId,
    itemCount: itemCount,
  );

  Future<void> logShoppingListShared({
    required String listId,
    required int recipientCount,
    String? shareMethod,
  }) => _shoppingTracker.logShoppingListShared(
    listId: listId,
    recipientCount: recipientCount,
    shareMethod: shareMethod,
  );

  Future<void> logShoppingListCompleted({
    required String listId,
    required int itemCount,
    int? timeToCompleteMinutes,
  }) => _shoppingTracker.logShoppingListCompleted(
    listId: listId,
    itemCount: itemCount,
    timeToCompleteMinutes: timeToCompleteMinutes,
  );

  Future<void> logFriendRequestSent({
    required String recipientId,
    String? source,
  }) => _socialTracker.logFriendRequestSent(
    recipientId: recipientId,
    source: source,
  );

  Future<void> logFriendRequestAccepted({required String senderId}) =>
      _socialTracker.logFriendRequestAccepted(senderId: senderId);

  Future<void> logCommentCreated({
    required String recipeId,
    required int commentLength,
  }) => _socialTracker.logCommentCreated(
    recipeId: recipeId,
    commentLength: commentLength,
  );

  Future<void> logRecipeRated({
    required String recipeId,
    required int rating,
    int? previousRating,
  }) => _socialTracker.logRecipeRated(
    recipeId: recipeId,
    rating: rating,
    previousRating: previousRating,
  );

  Future<void> logErrorOccurred({
    required String errorCode,
    required String errorType,
    String? userAction,
    String? stackTrace,
  }) => _systemTracker.logErrorOccurred(
    errorCode: errorCode,
    errorType: errorType,
    userAction: userAction,
    stackTrace: stackTrace,
  );

  Future<void> logNetworkError({
    required String endpoint,
    required int statusCode,
    String? errorMessage,
  }) => _systemTracker.logNetworkError(
    endpoint: endpoint,
    statusCode: statusCode,
    errorMessage: errorMessage,
  );

  Future<void> logSlowOperation({
    required String operationName,
    required int durationMs,
    int? thresholdMs,
  }) => _systemTracker.logSlowOperation(
    operationName: operationName,
    durationMs: durationMs,
    thresholdMs: thresholdMs,
  );
}
