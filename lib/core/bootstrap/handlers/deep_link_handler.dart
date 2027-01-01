/// Deep link handling for the application.
/// This handler manages all deep link processing including friend invitations,
/// recipe sharing, menu sharing, and shopping list sharing. Extracted from
/// the main.dart to provide clean separation of concerns.
library;

import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:butlery/core/bootstrap/handlers/app_shell_readiness.dart';
import 'package:butlery/core/bootstrap/handlers/recipe_link_handler.dart';
import 'package:butlery/core/bootstrap/handlers/short_link.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/router/deferred_module_loader.dart';
import 'package:butlery/core/router/shared_import_route.dart';
import 'package:butlery/core/utils/external_link.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/auth/password_reset_link.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/firebase/firebase_shared_menu_repository.dart';
import 'package:butlery/repositories/interfaces/acquisition_repository.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/analytics/acquisition_milestone.dart';
import 'package:butlery/services/analytics/pending_acquisition.dart';
import 'package:butlery/services/analytics/analytics_events.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/deep_link_service.dart';
import 'package:butlery/widgets/common/feedback_fab.dart' show appNavigatorKey;

/// Deep link handler for processing incoming shared content.
/// Handles various types of deep links including:
/// - Friend invitations (/invite)
/// - Recipe sharing (/recipe)
/// - Menu sharing (/menu)
/// - Shopping list sharing (/shopping)
/// Provides both initialization-time handling and runtime processing.
class DeepLinkHandler {
  static final DeepLinkHandler _instance = DeepLinkHandler._internal();
  factory DeepLinkHandler() => _instance;
  DeepLinkHandler._internal();

  bool _isInitialized = false;
  String? _pendingDeepLink;
  StreamSubscription<String>? _runningLinks;

  // Only a repeat inside [_replayWindow] is swallowed, so tapping the same
  // link again later still opens it whether or not the platform replayed it.
  String? _lastResetCode;
  DateTime? _lastResetAt;
  static const _replayWindow = Duration(seconds: 5);
  String? _startLink;
  DateTime? _startedAt;

  /// Whether the deep link handler has been initialized.
  bool get isInitialized => _isInitialized;

  /// Initialize deep link handling.
  /// This should be called during app startup to set up deep link processing.
  /// It will handle any deep links that were received during app launch.
  Future<void> initialize() async {
    if (_isInitialized) {
      return;
    }

    try {
      // Web takes a different path: read deep-link parameters from the
      // browser URL (web share target writes them as query params).
      if (kIsWeb) {
        // On web, read the browser URL for deep link parameters
        final uri = Uri.base;
        // Handle web share target: shared content arrives as query params
        final sharedUrl = uri.queryParameters['url'];
        final sharedText = uri.queryParameters['text'];
        if (sharedUrl != null && sharedUrl.isNotEmpty) {
          _pendingDeepLink =
              'butlery://import?url=${Uri.encodeComponent(sharedUrl)}';
        } else if (sharedText != null && sharedText.isNotEmpty) {
          // BUT-2241: text without a link goes to the text import instead of
          // being dropped; [_handleImportLink] decides which.
          _pendingDeepLink =
              'butlery://import?text=${Uri.encodeComponent(sharedText)}';
        } else if (uri.path.length > 1 || uri.queryParameters.isNotEmpty) {
          _pendingDeepLink = uri.toString();
        }
        _isInitialized = true;
        return;
      }

      // `getInitialLinkString` (not `getInitialLink`) avoids Uri.parse
      // normalization and preserves the prior `receivedIntent.data` String
      // contract verbatim.
      if (!kIsWeb) {
        _pendingDeepLink = await AppLinks().getInitialLinkString();
        _startLink = _pendingDeepLink;
        _startedAt = clock.now();
        _runningLinks ??= AppLinks().stringLinkStream.listen(
          onLinkWhileRunning,
        );
      }

      _isInitialized = true;
    } catch (e) {
      // Don't rethrow - app should continue even if deep links fail
      _isInitialized = true;
    }
  }

  /// Keeps [link] until [processPendingDeepLink].
  void holdLink(String link) => _pendingDeepLink = link;

  /// Process any pending deep link with the provided context.
  /// This should be called once the app is fully initialized and has
  /// a valid navigation context available.
  Future<void> processPendingDeepLink(BuildContext context) async {
    final link = _pendingDeepLink;
    if (link == null) return;
    // The app's ready callback passes a context above MaterialApp, where
    // Navigator.of and context.l10n throw. Such a context routes through the
    // navigator's own, as [onLinkWhileRunning] does, and the link is kept until
    // that exists.
    final navigatorContext = Navigator.maybeOf(context) != null
        ? context
        : appNavigatorKey.currentContext;
    if (navigatorContext == null) return;
    // Cleared before processing: a signed-out user's link is parked again
    // inside processDeepLink and must survive until login.
    _pendingDeepLink = null;
    await processDeepLink(link, navigatorContext);
  }

  /// Whether a `butlery://` custom-scheme URI should be dropped because its
  /// host segment is not a recognised routing discriminator.
  ///
  /// Custom-scheme links use the host as a router key: `butlery://butlery.app/...`
  /// for canonical links and `butlery://import?url=...` for the web Share-Target
  /// import loop. Only UNKNOWN hosts are blocked; non-`butlery` schemes and the
  /// host-less `butlery:/import` form are left alone (handled by the path
  /// routing below).
  ///
  /// BUT-1411: `import` was missing from the recognised set, so the web
  /// Share-Target deep link (`butlery://import?url=...`) was silently dropped
  /// before it could reach the import branch — breaking the primary import
  /// funnel. Extracted as a static so the guard is unit-testable.
  @visibleForTesting
  static bool isBlockedCustomSchemeHost(Uri uri) {
    if (uri.scheme != 'butlery') return false;
    if (uri.host.isEmpty) return false;
    const recognisedHosts = {'butlery.app', 'butlery.se', 'import'};
    return !recognisedHosts.contains(uri.host);
  }

  /// Whether [uri] is a time-limited share link (recipe/menu/shopping) that has
  /// passed its 7-day expiry.
  ///
  /// BUT-1587: recipe, menu and shopping share links all carry a `timestamp`
  /// (ms since epoch) and expire after 7 days. This centralises the expiry
  /// decision so [processDeepLink] can gate all three at one dispatch point.
  ///
  /// Fail-open on an ABSENT or non-numeric `timestamp` is deliberate: expiry is
  /// staleness hygiene, not access control (the underlying reads stay gated by
  /// Firestore `memberPermissions`), so an unparseable timestamp cannot widen
  /// access — and failing closed would break every legacy link that predates
  /// timestamps. Invite/profile/import are intentionally out of scope: profile
  /// and import carry no timestamp, and invite expiry was never in scope for
  /// this or BUT-1540. Extracted as a static so the guard is unit-testable.
  @visibleForTesting
  static bool isExpiredShareLink(Uri uri) {
    const expiringPaths = {'/recipe', '/menu', '/shopping'};
    final path = uri.path;
    if (!expiringPaths.any((p) => path.startsWith(p))) return false;
    final linkTimestamp = int.tryParse(
      uri.queryParameters['timestamp'].orEmpty(),
    );
    return DeepLinkService.isTimestampExpired(linkTimestamp);
  }

  /// Surface a short Butler-voice notice when a deep link cannot be opened —
  /// either it has expired or the target content is gone/inaccessible (BUT-1587).
  /// Replaces this handler's previous silent-return convention for those two
  /// user-facing dead ends. A context without a messenger ancestor degrades to
  /// the old silent behaviour instead of throwing.
  ///
  /// P6-U05: the notice is a failure snackbar whose only action is "Stäng"
  /// (content-style-guide.md:97). PQ-13 = A (2026-09-23):
  /// the app has no way to ask for a new link, and it never offers what it
  /// cannot do, so the text itself says who to ask.
  /// The request button is BUT-2143.
  @visibleForTesting
  static void showDeepLinkNotice(BuildContext context, String message) {
    if (!context.mounted) return;
    if (ScaffoldMessenger.maybeOf(context) == null) return;
    SnackBarUtils.showFailure(context, what: message);
  }

  void _showDeepLinkNotice(BuildContext context, String message) =>
      showDeepLinkNotice(context, message);

  /// A link that arrives while the app is already open or in the background,
  /// which is how an iPhone delivers a tapped universal link to an app that
  /// was already started. Every link takes the same route as a cold start.
  @visibleForTesting
  void onLinkWhileRunning(String link) {
    if (_isReplayOfStartLink(link)) return;
    final context = appNavigatorKey.currentContext;
    if (context == null) {
      _pendingDeepLink = link;
      return;
    }
    unawaited(processDeepLink(link, context));
  }

  @visibleForTesting
  void debugSeedStartLink(String link, DateTime startedAt) {
    _startLink = link;
    _startedAt = startedAt;
  }

  bool _isReplayOfStartLink(String link) => isReplayOfStartLink(
    link: link,
    startLink: _startLink,
    startedAt: _startedAt,
    now: clock.now(),
  );

  // Mail action links have their own guard in [handleAuthActionLink].
  @visibleForTesting
  static bool isReplayOfStartLink({
    required String link,
    required String? startLink,
    required DateTime? startedAt,
    required DateTime now,
  }) =>
      startedAt != null &&
      link == startLink &&
      PasswordResetLink.firebaseActionUrl(link) == null &&
      now.difference(startedAt) < _replayWindow;

  /// Handles a Firebase mail action link, signed in or not: a reset link
  /// opens "Välj nytt lösenord"; any other action (verify or change e-mail)
  /// goes to Firebase's own page, which stays their flow (BUT-2171 A).
  /// False when [link] is not a mail action link.
  @visibleForTesting
  bool handleAuthActionLink(String link, BuildContext context) {
    final reset = PasswordResetLink.parse(link);
    if (reset != null) {
      final now = clock.now();
      final last = _lastResetAt;
      if (reset.code == _lastResetCode &&
          last != null &&
          now.difference(last) < _replayWindow) {
        _lastResetCode = null;
        return true;
      }
      _lastResetCode = reset.code;
      _lastResetAt = now;
      final navigator =
          appNavigatorKey.currentState ?? Navigator.maybeOf(context);
      unawaited(
        navigator?.pushNamed(Routes.setNewPassword, arguments: reset.code),
      );
      return true;
    }
    final action = PasswordResetLink.firebaseActionUrl(link);
    if (action == null) return false;
    unawaited(openExternalLink(action));
    return true;
  }

  /// Process a deep link URL and navigate to the appropriate view.
  Future<void> processDeepLink(String deepLinkUrl, BuildContext context) async {
    try {
      if (handleAuthActionLink(deepLinkUrl, context)) return;

      // Auth gate: require authentication before processing deep links
      final authRepo = ServiceLocator.get<AuthRepository>();
      final user = authRepo.currentUser;
      // BUT-2406: a signed-out link's channel is held in memory until the
      // person is registered and has consented. A signed-in user's link is
      // recorded for that user below, so it must not wait for the next one.
      if (user == null) {
        _rememberChannel(deepLinkUrl);
        _pendingDeepLink = deepLinkUrl;
        return;
      }

      // Gate ALL deep links (not only /r/) until the user has cleared provider
      // terms, email verification, onboarding / age gate, and any blocking
      // terms renewal so no route can push over AuthWrapper (BUT-2782).
      if (!AppShellReadiness.isReady(user.uid)) {
        _pendingDeepLink = deepLinkUrl;
        return;
      }

      final uri = Uri.parse(deepLinkUrl);

      // Host validation for custom scheme — drop only UNRECOGNISED hosts.
      if (isBlockedCustomSchemeHost(uri)) {
        return;
      }

      final path = uri.path;

      // Ahead of everything that reads the query: a recipe link has no use
      // for it, and a broken one throws.
      var recipeCode = recipeLinkCodeOf(uri);
      if (recipeCode == null &&
          (path.startsWith('/import') || uri.host == 'import')) {
        final query = uri.queryParameters;
        recipeCode = recipeLinkCodeIn(
          importLinkIn((query['url'] ?? query['text']).orEmpty()),
        );
      }
      if (recipeCode != null) {
        final navigator =
            appNavigatorKey.currentState ?? Navigator.maybeOf(context);
        if (navigator != null) openLinkedRecipe(navigator, recipeCode);
        return;
      }

      final params = uri.queryParameters;

      // P8-21: Campaign attribution from UTM parameters
      _trackCampaignAttribution(params);

      if (!context.mounted) {
        return;
      }

      if (shortCodeOf(uri) != null) {
        final longUrl = await resolveShortLink(
          uri,
          resolve: (code) async =>
              ServiceLocator.tryGet<DeepLinkService>()?.resolveShortUrl(code),
        );
        if (!context.mounted) return;
        if (longUrl == null) {
          _showDeepLinkNotice(context, context.l10n.deepLinkUnavailable);
          return;
        }
        return processDeepLink(longUrl, context);
      }

      // BUT-1587: single expiry gate for the time-limited share links
      // (recipe/menu/shopping). Each carries a `timestamp` and expires after
      // 7 days; centralising the check here at the dispatch point replaces the
      // recipe-only inline check added by BUT-1540 and extends the same rule to
      // menu + shopping links. Rather than fail silently (the old convention),
      // an expired link now surfaces a short Butler-voice notice.
      if (isExpiredShareLink(uri)) {
        AppLogger.info('Ignoring expired deep link (older than 7 days)');
        _showDeepLinkNotice(context, context.l10n.deepLinkExpired);
        return;
      }

      if (path.startsWith('/invite')) {
        await _handleInvitationLink(params, context);
      } else if (path.startsWith('/recipe')) {
        await _handleRecipeLink(params, context);
      } else if (path.startsWith('/menu')) {
        await _handleMenuLink(params, context);
      } else if (path.startsWith('/shopping')) {
        await _handleShoppingLink(params, context);
      } else if (path.startsWith('/profile')) {
        _handleProfileLink(params, context);
      } else if (path.startsWith('/import') ||
          (uri.scheme == 'butlery' && uri.host == 'import')) {
        _handleImportLink(params, context);
      }
    } catch (e) {
      // The type only: the error may quote the link, and a recipe link's
      // code opens the recipe.
      AppLogger.warning('Deep link processing failed: ${e.runtimeType}');
      if (context.mounted) {
        _showDeepLinkNotice(context, context.l10n.deepLinkUnavailable);
      }
    }
  }

  void _rememberChannel(String deepLinkUrl) {
    try {
      final params = Uri.parse(deepLinkUrl).queryParameters;
      PendingAcquisition.rememberIfAbsent(
        AcquisitionChannel.from(params['utm_source'], params['utm_medium']),
      );
    } catch (_) {
      // A malformed link carries no channel.
      return;
    }
  }

  /// P8-21: Track UTM campaign attribution from deep links.
  ///
  /// BUT-612: also persists first-arrival UTM as Firebase user properties
  /// AND mirrors to Firestore (users/{uid}/acquisition/current).
  /// First-write-wins — later UTM clicks log the `campaign_click` event but do
  /// not overwrite attribution.
  void _trackCampaignAttribution(Map<String, String> params) {
    final utmSource = params['utm_source'];
    if (utmSource == null || utmSource.isEmpty) return;

    final utmMedium = params['utm_medium'].orEmpty();
    final utmCampaign = params['utm_campaign'].orEmpty();

    try {
      final analytics = ServiceLocator.tryGet<AnalyticsService>();
      analytics?.logEvent(
        name: AnalyticsEvents.campaignClick,
        parameters: {
          'utm_source': utmSource,
          'utm_medium': utmMedium,
          'utm_campaign': utmCampaign,
        },
      );

      // BUT-612: persist as user properties + Firestore subdoc.
      // Fire-and-forget — never block deep-link routing on attribution work.
      final repo = ServiceLocator.tryGet<AcquisitionRepository>();
      final authRepo = ServiceLocator.tryGet<AuthRepository>();
      AcquisitionMilestone.recordIfFirst(
        analytics: analytics,
        repository: repo,
        consentService: ServiceLocator.tryGet<ConsentService>(),
        userId: authRepo?.currentUserId,
        isGuest: authRepo?.currentUser?.isAnonymous ?? false,
        utmSource: utmSource,
        utmMedium: utmMedium,
        utmCampaign: utmCampaign,
      );
    } catch (e) {
      // Campaign tracking not critical
    }
  }

  /// Validate that an ID looks like a document ID the app mints: a Firestore
  /// auto-id or uid (20-28 characters) or a UUID v4 (36, with hyphens), which
  /// is what recipes are saved under.
  @visibleForTesting
  static bool isValidLinkId(String id) =>
      RegExp(r'^[a-zA-Z0-9-]{20,36}$').hasMatch(id);

  /// Handle friend invitation deep links.
  Future<void> _handleInvitationLink(
    Map<String, String> params,
    BuildContext context,
  ) async {
    final invitationId = params['id'];
    final fromUserId = params['from'];
    final type = params['type'];

    if (invitationId != null &&
        fromUserId != null &&
        isValidLinkId(invitationId) &&
        isValidLinkId(fromUserId)) {
      // Pre-load social module before navigation
      await _ensureSocialModuleLoaded();

      // Navigate to appropriate view based on invitation type
      if (context.mounted) {
        if (type == 'friend') {
          // Navigate to friend requests view
          Navigator.of(context).pushNamed(Routes.friendRequests);
        } else {
          // Default to friends list for unknown invitation types
          Navigator.of(context).pushNamed(Routes.friends);
        }
      }
    } else {
      _showDeepLinkNotice(context, context.l10n.deepLinkUnavailable);
    }
  }

  /// Handle recipe sharing deep links.
  Future<void> _handleRecipeLink(
    Map<String, String> params,
    BuildContext context,
  ) async {
    final recipeId = params['id'];

    if (recipeId != null && isValidLinkId(recipeId)) {
      // BUT-1587: expiry is now enforced once at the processDeepLink dispatch
      // point (see [isExpiredShareLink]), so no per-handler timestamp check.

      // Fetch full Recipe object — router expects Recipe, not String ID
      final recipeRepo = ServiceLocator.get<RecipeRepository>();
      final ownerId = params['from'];
      final currentUserId =
          ServiceLocator.get<AuthRepository>().currentUser?.uid;
      // A link names its sharer in `from`; a recipient reads the sharer's copy,
      // which the rules allow only when the recipe is shared with them.
      final recipe =
          ownerId != null && ownerId != currentUserId && isValidLinkId(ownerId)
          ? await recipeRepo.readSharedRecipe(
              ownerId: ownerId,
              recipeId: recipeId,
            )
          : await recipeRepo.read(recipeId);
      if (!context.mounted) return;
      if (recipe != null) {
        Navigator.of(context).pushNamed(
          Routes.recipeDetail,
          arguments: recipe,
        );
      } else {
        // Link is valid but the recipe is gone or not shared with this user.
        _showDeepLinkNotice(context, context.l10n.deepLinkUnavailable);
      }
    } else {
      _showDeepLinkNotice(context, context.l10n.deepLinkUnavailable);
    }
  }

  /// Handle menu sharing deep links.
  Future<void> _handleMenuLink(
    Map<String, String> params,
    BuildContext context,
  ) async {
    final menuId = params['id'];

    if (menuId != null && isValidLinkId(menuId)) {
      await _ensureSocialModuleLoaded();

      // Fetch full SharedMenu object — router expects SharedMenu, not String ID
      final menuRepo = ServiceLocator.get<FirebaseSharedMenuRepository>();
      final menu = await menuRepo.getSharedMenu(menuId);
      if (!context.mounted) return;
      if (menu != null) {
        Navigator.of(context).pushNamed(Routes.menuPreview, arguments: menu);
      } else {
        // Link is valid but the shared menu is gone or no longer accessible;
        // as for a recipe above, the read cannot tell which.
        _showDeepLinkNotice(context, context.l10n.deepLinkUnavailable);
      }
    } else {
      _showDeepLinkNotice(context, context.l10n.deepLinkUnavailable);
    }
  }

  /// Handle shopping list sharing deep links.
  Future<void> _handleShoppingLink(
    Map<String, String> params,
    BuildContext context,
  ) async {
    final listId = params['id'];

    if (listId != null && isValidLinkId(listId)) {
      // Pre-load social module before navigation
      await _ensureSocialModuleLoaded();

      if (context.mounted) {
        // Navigate to collaborative shopping view
        Navigator.of(
          context,
        ).pushNamed(Routes.collaborativeShopping, arguments: listId);
      }
    } else {
      _showDeepLinkNotice(context, context.l10n.deepLinkUnavailable);
    }
  }

  /// Pre-load social module for deep link navigation
  Future<void> _ensureSocialModuleLoaded() async {
    if (DeferredModuleLoader.isRegistered('social') &&
        !DeferredModuleLoader.isLoaded('social')) {
      try {
        await DeferredModuleLoader.ensureLoaded('social');
      } catch (e) {
        AppLogger.warning('Failed to pre-load social module for deep link: $e');
      }
    }
  }

  /// Handle public profile deep link — navigate to public profile view.
  void _handleProfileLink(
    Map<String, String> params,
    BuildContext context,
  ) {
    final userId = params['id'];
    if (userId != null && isValidLinkId(userId)) {
      if (context.mounted) {
        Navigator.of(
          context,
        ).pushNamed(Routes.publicProfile, arguments: userId);
      }
    } else {
      _showDeepLinkNotice(context, context.l10n.deepLinkUnavailable);
    }
  }

  /// Handle an import link. Any page can build one, so it only prefills and
  /// never spends the user's imports by itself.
  void _handleImportLink(
    Map<String, String> params,
    BuildContext context,
  ) {
    final url = params['url'].orEmpty().trim();
    final route = url.isNotEmpty
        ? (
            route: Routes.smartImport,
            arguments: SmartImportRouteArgs(url, autoStart: false),
          )
        : routeForSharedText(params['text'].orEmpty(), autoStart: false);
    if (route != null) {
      Navigator.of(context).pushNamed(route.route, arguments: route.arguments);
    }
  }

  /// Reset the handler state (for testing).
  void reset() {
    _isInitialized = false;
    _pendingDeepLink = null;
    AppShellReadiness.reset();
    _lastResetCode = null;
    _lastResetAt = null;
    _startLink = null;
    _startedAt = null;
    unawaited(_runningLinks?.cancel());
    _runningLinks = null;
  }

  /// Get debug information about the handler state.
  Map<String, dynamic> get debugInfo => kDebugMode
      ? {
          'initialized': _isInitialized,
          'has_pending_link': _pendingDeepLink != null,
        }
      : {};
}
