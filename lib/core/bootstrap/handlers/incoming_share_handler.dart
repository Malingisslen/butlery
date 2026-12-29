/// BUT-941: routes shared photos (from the OS share sheet) into the existing
/// photo-import flow.
///
/// Mirrors [DeepLinkHandler]'s lifecycle: capture any cold-start share at
/// startup, then route it once a navigation context + authenticated user are
/// available. Warm-start shares (app already running) route immediately.
///
/// Both the cold- and warm-start paths route through the global navigator key
/// (not a caller-supplied context) so the two paths behave identically — a
/// share is held pending whenever auth or a live navigator isn't ready yet,
/// and drained on the next [processPendingShare].
///
/// BUT-2241: a shared text (a link, or recipe text) follows the same
/// lifecycle and lands where [routeForSharedText] says.
///
/// Deliberately separate from [DeepLinkHandler]: that handler owns URI
/// deep-links; this one owns what the OS share sheet hands over.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:butlery/core/bootstrap/handlers/app_shell_readiness.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/router/shared_import_route.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/import/incoming_share_service.dart';
import 'package:butlery/widgets/common/feedback_fab.dart' show appNavigatorKey;

class IncomingShareHandler {
  static final IncomingShareHandler _instance =
      IncomingShareHandler._internal();
  factory IncomingShareHandler() => _instance;
  IncomingShareHandler._internal();

  bool _isInitialized = false;
  Future<void>? _initializing;
  List<String>? _pendingPaths;
  String? _pendingText;
  StreamSubscription<List<String>>? _warmSub;
  StreamSubscription<String>? _warmTextSub;

  bool get isInitialized => _isInitialized;

  /// Test seam: resolves the auth repository. Defaults to the service locator.
  @visibleForTesting
  AuthRepository? Function() authResolver = () =>
      ServiceLocator.tryGet<AuthRepository>();

  /// Test seam: performs the navigation. Defaults to the global navigator key.
  /// Returns false when no live navigator is available (share stays pending).
  @visibleForTesting
  bool Function(List<String> paths) navigate = _defaultNavigate;

  static bool _defaultNavigate(List<String> paths) =>
      _push(Routes.photoImport, paths);

  /// Test seam: navigation for a shared text. Same contract as [navigate].
  @visibleForTesting
  bool Function(SharedImportRoute route) navigateText = _defaultNavigateText;

  static bool _defaultNavigateText(SharedImportRoute route) =>
      _push(route.route, route.arguments);

  static bool _push(String route, Object arguments) {
    final context = appNavigatorKey.currentContext;
    if (context == null || !context.mounted) return false;
    Navigator.of(context).pushNamed(route, arguments: arguments);
    return true;
  }

  /// Capture the cold-start share and subscribe to warm-start shares.
  ///
  /// [service] is injectable for tests; production resolves it from the
  /// service locator.
  ///
  /// Startup can call this again while an earlier call is still awaiting the
  /// native side, which hands the launch share over only once, so every call
  /// shares the first run: a second run would read nothing and overwrite the
  /// share the first one got.
  Future<void> initialize({IncomingShareService? service}) =>
      _initializing ??= _initialize(service);

  Future<void> _initialize(IncomingShareService? service) async {
    try {
      service ??= ServiceLocator.tryGet<IncomingShareService>();
      if (service != null) {
        _pendingPaths = await service.getInitialSharedImages();
        _pendingText = await service.getInitialSharedText();
        _warmSub ??= service.mediaStream.listen(_onWarmShare);
        _warmTextSub ??= service.textStream.listen(_onWarmText);
      }
    } catch (e) {
      // Never let share wiring break startup.
      AppLogger.warning('IncomingShareHandler.initialize failed: $e');
    } finally {
      _isInitialized = true;
    }
  }

  /// Route a pending share once a navigator + auth are ready. No-op when
  /// nothing is pending.
  Future<void> processPendingShare() async {
    final text = _pendingText;
    if (text != null && _routeText(text)) {
      _pendingText = null;
    }
    final paths = _pendingPaths;
    if (paths == null || paths.isEmpty) return;
    if (_route(paths)) {
      _pendingPaths = null;
    }
  }

  void _onWarmText(String text) {
    // A newer share replaces one still waiting: the user means the latest.
    _pendingText = _routeText(text) ? null : text;
  }

  /// False keeps the text pending, as [_route] does. A blank text is
  /// consumed: there is nothing to route.
  bool _routeText(String text) {
    final route = routeForSharedText(text);
    if (route == null) return true;
    final user = authResolver()?.currentUser;
    // Wait until the user has cleared sign-in, provider terms, onboarding /
    // age gate, and any blocking terms renewal so shares never push over
    // AuthWrapper (BUT-2782).
    if (user == null || !AppShellReadiness.isReady(user.uid)) {
      return false;
    }
    return navigateText(route);
  }

  void _onWarmShare(List<String> paths) {
    if (paths.isEmpty) return;
    // Hold the share if it can't route yet (no auth / gates pending / no live
    // navigator) — the next processPendingShare drains it. Merge with any
    // already-pending share (e.g. a cold-start capture not yet drained) so an
    // earlier batch is never silently dropped; the import caps the combined
    // set itself.
    if (!_route(paths)) {
      _pendingPaths = [...?_pendingPaths, ...paths];
    }
  }

  /// Auth- and gate-readiness-checked navigation to the photo-import screen.
  /// Returns false (keeping the share pending) when auth or startup gates
  /// aren't ready — same gate as [DeepLinkHandler.processDeepLink] — or when
  /// no live navigator exists.
  bool _route(List<String> paths) {
    final user = authResolver()?.currentUser;
    if (user == null || !AppShellReadiness.isReady(user.uid)) {
      return false;
    }
    return navigate(paths);
  }

  /// Reset for testing.
  @visibleForTesting
  void reset() {
    _isInitialized = false;
    _initializing = null;
    _pendingPaths = null;
    _pendingText = null;
    _warmSub?.cancel();
    _warmSub = null;
    _warmTextSub?.cancel();
    _warmTextSub = null;
    authResolver = () => ServiceLocator.tryGet<AuthRepository>();
    navigate = _defaultNavigate;
    navigateText = _defaultNavigateText;
  }
}
