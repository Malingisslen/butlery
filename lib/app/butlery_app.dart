/// Butlery application shell — the root [ButleryApp] widget and its state,
/// plus the [ErrorApp] fallback. Extracted from `main.dart` (BUT-530); `main()`
/// and the bootstrap helpers stay in `main.dart`, which re-exports
/// [ButleryApp].
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'package:butlery/core/localization/butlery_material_localizations.dart';
import 'package:butlery/app/auth/auth_wrapper.dart';
import 'package:butlery/app/local_reminder_bootstrap.dart';
import 'package:butlery/app/auth/terms_gate.dart';
import 'package:butlery/app/startup_renewals.dart';
import 'package:butlery/core/bootstrap/application_bootstrap.dart';
import 'package:butlery/core/bootstrap/firebase_env.dart';
import 'package:butlery/core/bootstrap/handlers/app_shell_readiness.dart';
import 'package:butlery/core/bootstrap/handlers/deep_link_handler.dart';
import 'package:butlery/core/bootstrap/handlers/incoming_share_handler.dart';
import 'package:butlery/core/constants/routes.dart' as app_routes;
import 'package:butlery/core/keyboard/app_keyboard_layer.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/observers/consent_aware_analytics_observer.dart';
import 'package:butlery/core/observers/feedback_route_observer.dart';
import 'package:butlery/core/observers/interaction_route_observer.dart';
import 'package:butlery/core/observers/performance_navigator_observer.dart';
import 'package:butlery/core/observers/route_tracker.dart';
import 'package:butlery/core/observers/snackbar_route_observer.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/providers/locale_provider.dart';
import 'package:butlery/core/router/app_router.dart';
import 'package:butlery/core/utils/accessibility_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/firebase/firebase_social_request_repository.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/repositories/interfaces/user_repository.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/account/terms_acceptance.dart';
import 'package:butlery/services/analytics/analytics_events.dart';
import 'package:butlery/services/analytics/user_property_bootstrap.dart';
import 'package:butlery/services/analytics/winback_attribution_service.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/feedback/interaction_logger.dart';
import 'package:butlery/services/import/input_detector.dart';
import 'package:butlery/services/notifications/notification_deep_link_router.dart';
import 'package:butlery/services/notifications/notification_service.dart';
import 'package:butlery/services/notifications/tapped_share_request.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/auth/email_verification_refresh.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/theme_service.dart';
import 'package:butlery/services/unified/modules/social_recipe/opened_copy.dart';
import 'package:butlery/services/unified/modules/social_recipe/social_recipe_coordinator.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/mina_recept/invited_recipe_actions.dart';
import 'package:butlery/widgets/common/feedback_fab.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_expansion_chevron.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/import/clipboard_url_banner.dart';
import 'package:butlery/widgets/maintenance_mode_gate.dart';
import 'package:butlery/widgets/staging_banner.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/butlery_app_focus_ring.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';

/// The app's bottom stays clear of the system navigation bar, and the text
/// scale is clamped once for every descendant (BUT-800).
///
/// The clamp reads the MediaQuery INSIDE the SafeArea. Copied from above it,
/// the bottom padding the SafeArea already used comes back, and every bar that
/// pads for the system bar pads a second time.
@visibleForTesting
Widget appRootInsets(Widget child) => SafeArea(
  top: false,
  left: false,
  right: false,
  child: MediaQuery.withClampedTextScaling(
    maxScaleFactor: AccessibilityUtils.maxTextScale,
    child: child,
  ),
);

/// Fallback shown when bootstrap throws before [ButleryApp] can start. The
/// "Starta om" button calls [onRestart] (wired to `main` in `main.dart`) so
/// this widget doesn't have to import the entry point. The texts are fixed
/// Swedish because the localisations are not loaded when this screen shows;
/// [message] is technical and stays behind "Visa detaljer".
class ErrorApp extends StatelessWidget {
  final String message;
  final VoidCallback onRestart;

  const ErrorApp(this.message, {super.key, required this.onRestart});

  static const String title = 'Butlery kunde inte starta';
  static const String explanation =
      'Något stoppade appen medan den startade. '
      'Starta om den, så försöker vi igen.';
  static const String restartLabel = 'Starta om';
  static const String detailsLabel = 'Visa detaljer';

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Butlery',
      theme: AppTheme.lightTheme,
      home: Builder(
        builder: (context) {
          final cs = Theme.of(context).colorScheme;
          return Scaffold(
            backgroundColor: cs.surface,
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppDimensions.space24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ButleryIcon(
                      ButleryIcons.triangleAlert,
                      size: AppDimensions.iconSizeXxl,
                      color: cs.error,
                    ),
                    const SizedBox(height: AppDimensions.space24),
                    Text(
                      title,
                      style: AppTextStyles.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppDimensions.space8),
                    Text(
                      explanation,
                      style: AppTextStyles.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppDimensions.space24),
                    ActionButtons.primaryButton(
                      context,
                      label: restartLabel,
                      onPressed: onRestart,
                    ),
                    const SizedBox(height: AppDimensions.space16),
                    ExpansionTile(
                      title: const Text(detailsLabel),
                      trailing: const ButleryExpansionChevron(),
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 400),
                          child: SingleChildScrollView(
                            child: SelectableText(
                              message,
                              style: AppTextStyles.captionBase.copyWith(
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class ButleryApp extends StatefulWidget {
  const ButleryApp({super.key, this.initialThemeMode = ThemeMode.system});

  /// BUT-468: theme mode pre-read from SharedPreferences in `main()` before
  /// `runApp`. Used as the MaterialApp's `themeMode` until the async-resolved
  /// `ThemeService` instance lands, eliminating the visible theme-flash on
  /// startup that occurred when the first paint defaulted to system mode.
  final ThemeMode initialThemeMode;

  /// True only once the signed-in user has passed sign-in, provider terms,
  /// email verification, onboarding / age gate, and any blocking terms renewal.
  @visibleForTesting
  static bool canPromptClipboardRecipeUrl({
    required bool termsBlocking,
    required String? uid,
  }) => !termsBlocking && AppShellReadiness.isReady(uid);

  @override
  State<ButleryApp> createState() => _ButleryAppState();
}

class _ButleryAppState extends State<ButleryApp> with WidgetsBindingObserver {
  ConsentAwareAnalyticsObserver? _analyticsObserver;
  final SnackbarRouteObserver _snackbarObserver = SnackbarRouteObserver();
  final PerformanceNavigatorObserver _performanceObserver =
      PerformanceNavigatorObserver();
  InteractionRouteObserver? _interactionObserver;
  DateTime? _sessionStartTime;
  // BUT-786: tracks when we last paused so resume-after-long-background can
  // mint a fresh `session_id` (analytics convention: 30 min idle = new session).
  DateTime? _lastBackgroundedAt;
  static const Duration _sessionIdleResetThreshold = Duration(minutes: 30);
  static const Uuid _sessionIdGen = Uuid();
  // Resolved from DI in initState — same instance that views/services
  // access via ServiceLocator. BUT-801: previously a local field, which
  // meant the settings hub's locale switcher (via ServiceLocator) wrote
  // to a different LocaleProvider than the one MaterialApp listened to.
  late final LocaleProvider _localeProvider;
  ThemeService? _themeService;
  UserPropertyBootstrap? _userPropertyBootstrap;
  LocalReminderBootstrap? _reminderBootstrap;
  String? _lastPromptedClipboardUrl;
  static final _inputDetector = InputDetector();
  final _termsGate = GlobalKey<TermsGateState>();

  /// Asked before the app's navigator is, since this observer was added first.
  @override
  Future<bool> didPopRoute() async =>
      await _termsGate.currentState?.handleBack() ?? false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // ApplicationBootstrap completed before runApp(), so DI is ready here.
    _localeProvider = ApplicationBootstrap().container.get<LocaleProvider>();
    _initializeUI();
    _trackAppOpened();
    _initializeLocale();
    _initializeTheme();
    _initializeConsentRenewalCheck();
  }

  /// Asks about renewed consents at start. Awaits bootstrap
  /// so the services are registered. A failure never blocks the start.
  Future<void> _initializeConsentRenewalCheck() async {
    try {
      final bootstrap = ApplicationBootstrap();
      await bootstrap.initialized;
      if (!bootstrap.isInitialized) return;

      final container = bootstrap.container;
      await askConsentRenewal(
        consentService: container.get<ConsentService>(),
        userService: container.get<UserService>(),
        currentContext: () => appNavigatorKey.currentContext,
      );
    } catch (e) {
      AppLogger.warning('Consent renewal check failed: $e');
    }
  }

  /// Initialize locale provider
  Future<void> _initializeLocale() async {
    await _localeProvider.initialize();
    AppLocale.initialize(_localeProvider.locale);
    _localeProvider.addListener(_onLocaleChanged);
    _userService = ServiceLocator.tryGet<UserService>();
    _userService?.addListener(_fillPreferredLocale);
    _fillPreferredLocale();
    if (mounted) {
      setState(() {});
    }
  }

  UserService? _userService;

  /// Accounts that chose a language before it was stored have none yet. Runs
  /// only once the locale is initialised (the service loads its profile
  /// earlier, while the locale is still the default) and never replaces a
  /// stored choice.
  void _fillPreferredLocale() {
    unawaited(
      _userService?.updatePreferredLocale(
        _localeProvider.locale.languageCode,
        onlyIfUnset: true,
      ),
    );
  }

  /// Handle locale change
  void _onLocaleChanged() {
    AppLocale.updateLocale(_localeProvider.locale);
    // Re-fire `language` user property (BUT-636) so segmentation reflects
    // the user's new locale immediately — fire-and-forget; failures logged.
    _userPropertyBootstrap?.emitLanguage(_localeProvider.locale);
    unawaited(
      ServiceLocator.tryGet<UserService>()?.updatePreferredLocale(
        _localeProvider.locale.languageCode,
      ),
    );
    if (mounted) {
      setState(() {});
    }
  }

  /// Initialize theme service.
  ///
  /// BUT-468: the MaterialApp paints with `widget.initialThemeMode` (pre-read
  /// from SharedPreferences in `main()`) until this resolves. The listener
  /// attached below handles all *subsequent* theme changes (the common
  /// `setThemeMode()` flow). The `setState` skip is purely a one-frame
  /// paint optimization for the steady-state startup case where the
  /// prewarmed value already matches what the service resolved to —
  /// avoids a redundant initial rebuild.
  Future<void> _initializeTheme() async {
    try {
      final bootstrap = ApplicationBootstrap();
      await bootstrap.initialized;

      if (bootstrap.isInitialized) {
        _themeService = bootstrap.container.get<ThemeService>();
        await _themeService?.initialize();
        _themeService?.addListener(_onThemeChanged);
        if (mounted && _themeService?.themeMode != widget.initialThemeMode) {
          setState(() {});
        }
      }
    } catch (e) {
      // Theme initialization failed - use default light theme
    }
  }

  /// Handle theme change
  void _onThemeChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _localeProvider.removeListener(_onLocaleChanged);
    _userService?.removeListener(_fillPreferredLocale);
    _themeService?.removeListener(_onThemeChanged);
    _reminderBootstrap?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    if (state == AppLifecycleState.resumed) {
      _trackAppOpened();
      _checkClipboardForRecipeUrl();
      _reminderBootstrap?.settlePushToken();
      unawaited(refreshEmailVerification(ServiceLocator.tryGet<AuthService>()));
    } else if (state == AppLifecycleState.paused) {
      // App went to background
      _trackAppBackgrounded();
    }
  }

  bool _isReadyForClipboardPrompt() {
    final uid =
        ServiceLocator.tryGet<AuthRepository>()?.currentUser?.uid ??
        ServiceLocator.tryGet<AuthService>()?.currentUser?.uid;
    return ButleryApp.canPromptClipboardRecipeUrl(
      termsBlocking: _termsGate.currentState?.isBlocking ?? false,
      uid: uid,
    );
  }

  /// Check clipboard for recipe URLs on app resume.
  /// Shows a non-intrusive MaterialBanner if a URL is detected.
  Future<void> _checkClipboardForRecipeUrl() async {
    // Never read the clipboard or push SmartImport before the user has cleared
    // sign-in, terms, and the onboarding age gate (BUT-2782).
    if (!_isReadyForClipboardPrompt()) return;
    try {
      // Only check if clipboard has strings (avoids iOS permission banner)
      if (!await Clipboard.hasStrings()) return;

      final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
      final text = clipboardData?.text?.trim();
      if (text == null || text.isEmpty) return;

      // Skip if already prompted for this URL
      if (text == _lastPromptedClipboardUrl) return;

      final detection = _inputDetector.detect(text);
      if (!detection.isUrl) return;

      if (!mounted || !_isReadyForClipboardPrompt()) return;
      _lastPromptedClipboardUrl = text;

      final navContext = appNavigatorKey.currentContext ?? context;
      if (!navContext.mounted) return;
      final l10n = AppLocalizations.of(navContext);

      final messenger = ScaffoldMessenger.maybeOf(navContext);
      if (messenger == null) return;

      ClipboardUrlBanner.show(
        messenger,
        l10n,
        onUse: () {
          if (!mounted || !_isReadyForClipboardPrompt()) return;
          final navigator =
              appNavigatorKey.currentState ??
              (navContext.mounted ? Navigator.maybeOf(navContext) : null);
          navigator?.pushNamed(
            app_routes.Routes.smartImport,
            arguments: text,
          );
        },
      );
    } catch (_) {
      // Clipboard access failed silently
    }
  }

  @override
  void didHaveMemoryPressure() {
    super.didHaveMemoryPressure();
    _handleMemoryPressure();
  }

  /// Handle system memory pressure by clearing the image cache.
  void _handleMemoryPressure() {
    AppLogger.warning(
      'System memory pressure detected - clearing the image cache',
    );

    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  }

  /// Track app opened event with session count
  Future<void> _trackAppOpened() async {
    try {
      // BUT-786 (review C1): defensively await bootstrap before doing any
      // analytics work. Cold start already awaits this in `main()` before
      // `runApp`, so this is a no-op for the cold-start case. But on a
      // fast resume during a still-initializing bootstrap this prevents
      // the SharedPreferences write + session-id mint from running while
      // the analytics chokepoint is missing — keeps `session_count`,
      // `_sessionStartTime`, and `session_id` in lockstep.
      final bootstrap = ApplicationBootstrap();
      await bootstrap.initialized;
      if (!bootstrap.isInitialized) return;

      final prefs = await SharedPreferences.getInstance();
      final sessionCount = (prefs.getInt('session_count') ?? 0) + 1;
      await prefs.setInt('session_count', sessionCount);

      _sessionStartTime = clock.now();

      // BUT-786: install / refresh the analytics session id BEFORE the first
      // event of this resume cycle fires so `app_opened` itself carries it.
      _ensureAnalyticsSessionId();

      final analyticsService = bootstrap.container.get<AnalyticsService>();
      await analyticsService.logEvent(
        name: AnalyticsEvents.appOpened,
        parameters: {
          'session_count': sessionCount,
        },
      );
    } catch (e) {
      AppLogger.error('Failed to track app_opened', e);
    }
  }

  /// Track app backgrounded event with session duration
  Future<void> _trackAppBackgrounded() async {
    // BUT-786: timestamp the pause so the next resume can decide whether to
    // mint a new session id. Recorded outside the try-block so a logging
    // failure can't break the timer.
    _lastBackgroundedAt = clock.now();

    try {
      final bootstrap = ApplicationBootstrap();
      if (bootstrap.isInitialized && _sessionStartTime != null) {
        final sessionDuration = clock
            .now()
            .difference(_sessionStartTime!)
            .inSeconds;

        final analyticsService = bootstrap.container.get<AnalyticsService>();
        await analyticsService.logEvent(
          name: AnalyticsEvents.appBackgrounded,
          parameters: {
            'session_duration_seconds': sessionDuration,
          },
        );
      }
    } catch (e) {
      AppLogger.error('Failed to track app_backgrounded', e);
    }
  }

  /// BUT-786: install/refresh the analytics `session_id` on cold start and
  /// resume. A new id is minted when (a) we don't have one yet, or
  /// (b) the app sat in background for >30min — analytics convention for
  /// "this is effectively a new session". Cheap enough to call on every
  /// resume; the no-op path runs in O(1) without touching DI.
  void _ensureAnalyticsSessionId() {
    try {
      final bootstrap = ApplicationBootstrap();
      if (!bootstrap.isInitialized) return;

      final analytics = bootstrap.container.get<AnalyticsService>();
      final existing = analytics.currentSessionId;
      final pausedAt = _lastBackgroundedAt;
      final now = clock.now();

      final needsNew =
          existing == null ||
          (pausedAt != null &&
              now.difference(pausedAt) >= _sessionIdleResetThreshold);

      if (needsNew) {
        analytics.setSessionId(_sessionIdGen.v4());
      }
      _lastBackgroundedAt = null;
    } catch (e) {
      // Best-effort — analytics shouldn't break the resume path.
      AppLogger.warning('Failed to ensure analytics session id: $e');
    }
  }

  Future<void> _initializeUI() async {
    try {
      // Initialize deep link handling (platform-aware)
      await DeepLinkHandler().initialize();

      // BUT-941: capture any cold-start photo share + subscribe to warm shares.
      await IncomingShareHandler().initialize();

      // Setup analytics observer
      await _setupModularAnalytics();

      if (mounted) {
        setState(() {}); // Trigger rebuild with analytics
      }
    } catch (e) {
      // UI initialization error - non-critical, deep links may not work on all platforms
    }
  }

  Future<void> _setupModularAnalytics() async {
    try {
      // Wait for application to be ready using Completer pattern (no polling)
      final bootstrap = ApplicationBootstrap();
      await bootstrap.initialized;

      if (bootstrap.isInitialized) {
        final analyticsService = bootstrap.container.get<AnalyticsService>();
        final inner = analyticsService.observer as FirebaseAnalyticsObserver?;
        if (inner != null) {
          // Gate screen_view events on analytics consent. The resolver
          // closure keeps us resilient if DI hasn't populated ConsentService
          // yet on the very first navigation.
          _analyticsObserver = ConsentAwareAnalyticsObserver(
            inner: inner,
            consentServiceResolver: () {
              try {
                return bootstrap.container.get<ConsentService>();
              } catch (_) {
                return null;
              }
            },
          );
        }

        // Session-start user properties (BUT-636 / 637 / 639). Routed via
        // AnalyticsService so the existing GDPR consent gate applies — when
        // consent is denied these calls silently no-op. lifecycle_stage uses
        // whatever profile data is loaded; if no UserService session yet
        // (cold start before login), classifier falls back to `new_`.
        _userPropertyBootstrap = bootstrap.container
            .get<UserPropertyBootstrap>();
        UserProfile? profile;
        try {
          profile = bootstrap.container.get<UserService>().currentUserProfile;
        } catch (_) {
          // UserService unavailable at this point — fine, classifier handles null.
        }
        await _userPropertyBootstrap!.emitAtSessionStart(
          locale: _localeProvider.locale,
          profile: profile,
          lastCookAt: null,
          cooksLast14Days: 0,
        );

        // BUT-691: bootstrap win-back conversion attribution. Reads the
        // four `lastWinBack*` bridge fields written server-side by the
        // win-back push CF; if a recent send is detected, slices the FA
        // session via ExperimentAssignment and arms the next-meaningful-
        // action probe in AnalyticsService.logEvent. Fire-and-forget so
        // the cold-start critical path isn't blocked on a Firestore
        // round-trip — events emitted before bootstrap completes simply
        // miss attribution (acceptable: 99% of users never received a
        // win-back; the read returns "no context" anyway).
        try {
          final userId = bootstrap.container.get<UserService>().currentUserId;
          if (userId != null && userId.isNotEmpty) {
            final user = ServiceLocator.tryGet<AuthRepository>()?.currentUser;
            unawaited(
              bootstrap.container.get<WinbackAttributionService>().bootstrap(
                userId: userId,
                lastSignIn: user?.uid == userId
                    ? user?.metadata.lastSignInTime
                    : null,
              ),
            );
          }
        } catch (_) {
          // Non-critical.
        }
      }
    } catch (e) {
      // Analytics setup failed - non-critical
    }
  }

  @override
  Widget build(BuildContext context) {
    return _buildModularApp();
  }

  Widget _buildModularApp() {
    final bootstrap = ApplicationBootstrap();

    if (!bootstrap.isInitialized) {
      return _buildLoadingApp('Startar Butlery …');
    }

    return ApplicationProvider(
      container: bootstrap.container,
      bootstrap: bootstrap,
      child: ApplicationReadyBuilder(
        onReady: _onApplicationReady,
        child: _buildMainApp(),
      ),
    );
  }

  Widget _buildMainApp() {
    // Lazily create once so rebuilds don't allocate a new observer each time
    _interactionObserver ??= InteractionRouteObserver(
      ServiceLocator.get<InteractionLogger>(),
    );

    // Build navigator observers list with performance, snackbar, and optional analytics observers
    final observers = <NavigatorObserver>[
      _performanceObserver, // Track screen performance with Firebase Performance
      _snackbarObserver,
      _interactionObserver!,
      // BUT-521 follow-up: feeds `appRouteTracker.currentRouteName` so the
      // keyboard layer can dedupe shortcut-driven navigation (e.g. Cmd+K).
      appRouteTracker,
      appFeedbackRouteObserver,
      ?_analyticsObserver,
    ];

    return MaterialApp(
      navigatorKey: appNavigatorKey,
      navigatorObservers: observers,
      // PQ-17: the shell's chosen tab survives the OS ending the app in
      // the background (layout_scaffolds.dart, RestorationMixin).
      restorationScopeId: 'butlery',
      title: 'Butlery',
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: _themeService?.themeMode ?? widget.initialThemeMode,
      debugShowCheckedModeBanner: false,
      // Localization configuration
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ButleryMaterialLocalizationsSv.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: _localeProvider.locale,
      home: const InitializationWrapper(),
      onUnknownRoute: AppRouter.handleUnknownRoute,
      onGenerateRoute: AppRouter.generateRoute,
      // Universal fix for Android nav bar overlay + beta feedback FAB overlay
      builder: (context, child) {
        if (child == null) return const SizedBox.shrink();
        // Keyboard layer (BUT-521).
        //
        // Must stay INSIDE this builder. Being here puts it below
        // `DefaultTextEditingShortcuts`, hence nearer a focused field, so it
        // sees editing keys first — `_NavigateBackAction` in
        // `core/keyboard/app_actions.dart` compensates by disabling itself
        // while a text field has focus. Hoisting this above `MaterialApp`
        // inverts that ordering and silently makes the guard pointless.
        return StagingBanner(
          env: FirebaseEnv.current,
          child: ButleryAppFocusRing(
            child: MaintenanceModeGate(
              child: TermsGate(
                key: _termsGate,
                user: () => ServiceLocator.get<UserService>(),
                needsAcceptance: () =>
                    ServiceLocator.get<ConsentService>().needsTermsAcceptance(),
                acceptTerms: (uid) => acceptCurrentTerms(
                  ServiceLocator.get<UserRepository>(),
                  uid,
                ),
                appNavigator: appNavigatorKey,
                insets: appRootInsets,
                child: AppKeyboardLayer(
                  child: appRootInsets(
                    FeedbackAwareScaffoldMessenger(
                      child: Stack(
                        children: [
                          RepaintBoundary(
                            key: feedbackRepaintBoundaryKey,
                            child: child,
                          ),
                          const FeedbackFAB(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLoadingApp(String message) {
    return MaterialApp(
      title: 'Butlery',
      theme: AppTheme.lightTheme,
      home: Builder(
        builder: (context) {
          final cs = Theme.of(context).colorScheme;
          return Scaffold(
            backgroundColor: cs.surface,
            body: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: AppDimensions.iconSizeHero,
                    height: AppDimensions.iconSizeHero,
                    decoration: BoxDecoration(
                      color: cs.primary,
                      borderRadius: BorderRadius.circular(
                        AppDimensions.radiusCard,
                      ),
                    ),
                    child: ButleryIcon(
                      ButleryIcons.utensils,
                      size: AppDimensions.iconSizeHero,
                      color: cs.outlineVariant,
                    ),
                  ),
                  const SizedBox(height: AppDimensions.space24),
                  // Plate line plus text, never a spinner
                  // (B-18).
                  PlateLineMessage(message: message),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _onApplicationReady() async {
    if (!mounted) return;

    // Ensure deep link handler is initialized before processing
    // (_initializeUI is not awaited, so it may still be in progress)
    final handler = DeepLinkHandler();
    if (!handler.isInitialized) {
      await handler.initialize();
    }
    if (mounted) {
      handler.processPendingDeepLink(context);
    }

    // BUT-941: route a pending cold-start photo share into photo import.
    final shareHandler = IncomingShareHandler();
    if (!shareHandler.isInitialized) {
      await shareHandler.initialize();
    }
    if (mounted) {
      shareHandler.processPendingShare();
    }

    // BUT-641: wire notification tap → deep-link router so taps land on
    // the right screen (recipe / friend request / comment / cooking / menu /
    // winback) and `notification_opened` analytics fires for CTR
    // attribution. Replaces the previous inline lambda which had no
    // analytics and crashed on legacy in-flight payloads without `route`.
    final notificationRouter = NotificationDeepLinkRouter(
      navigatorResolver: () => appNavigatorKey.currentState,
      analyticsResolver: () => ServiceLocator.tryGet<AnalyticsService>(),
      currentUserId: () =>
          ServiceLocator.tryGet<AuthRepository>()?.currentUserId,
      // Null for a recipe the current user can't read (e.g. another user's
      // recipe referenced by a stale notification).
      fetchRecipe: (id) => fetchTappedRecipe(
        id,
        library: ServiceLocator.tryGet<UnifiedRecipeService>(),
        read: (id) => ServiceLocator.get<RecipeRepository>().read(id),
      ),
      fetchSentCopy: (id) async => recipeInvitationsOn()
          ? OpenedCopy.byShareId(
              id,
              coordinator: ServiceLocator.get<SocialRecipeCoordinator>(),
              ownRecipe: ServiceLocator.get<RecipeRepository>().read,
            )
          : null,
      fetchShareRequest: (recipeId) => findTappedShareRequest(
        recipeId,
        pendingFor: (id) async {
          // A tap that started the app can run before the block list is in.
          await ServiceLocator.tryGet<FriendsSession>()?.initialize();
          return ServiceLocator.get<FirebaseSocialRequestRepository>()
              .pendingRecipeShareRequestsFor(id);
        },
        isBlocked: (uid) =>
            ServiceLocator.tryGet<FriendsReader>()?.blockedUsers.contains(
              uid,
            ) ??
            false,
        nameOf: (uid) async =>
            (await ServiceLocator.get<ProfileDirectory>().getUserProfile(
              uid,
            ))?.displayName,
      ),
    );
    NotificationService.onNotificationTapped = notificationRouter.handle;
    _reminderBootstrap ??= LocalReminderBootstrap.startFromLocator();
  }
}
