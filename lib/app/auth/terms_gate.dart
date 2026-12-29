import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:butlery/core/bootstrap/handlers/app_shell_readiness.dart';
import 'package:butlery/core/bootstrap/handlers/deep_link_handler.dart';
import 'package:butlery/core/bootstrap/handlers/incoming_share_handler.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/router/app_router.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/widgets/consent/terms_renewal_page.dart';

/// Lays [TermsRenewalPage] over the whole app while the signed-in person has
/// not accepted the current terms.
///
/// It sits in `MaterialApp.builder`, beside the app's navigator and not in it:
/// a deep link, a notification or a share that opens a page meanwhile opens it
/// underneath, and the page is there once the terms are accepted.
///
/// [TermsCheckpoint] decides when to ask. A check that cannot be read lets the
/// person in, and is made again at the next start.
class TermsGate extends StatefulWidget {
  const TermsGate({
    required this.user,
    required this.needsAcceptance,
    required this.acceptTerms,
    required this.appNavigator,
    required this.child,
    this.insets,
    super.key,
  });

  final OwnProfileReader Function() user;

  /// Whether the signed-in person lacks an acceptance of the current terms.
  final Future<bool> Function() needsAcceptance;

  /// Saves the acceptance for a uid. Throws when nothing was saved.
  final Future<void> Function(String uid) acceptTerms;

  /// The app's own navigator, which stands on the sign-in page after a
  /// sign-out from here.
  final GlobalKey<NavigatorState> appNavigator;

  /// Wraps the page as the app's own pages are wrapped.
  final Widget Function(Widget page)? insets;

  final Widget child;

  static TermsGateState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<TermsGateState>();

  @override
  State<TermsGate> createState() => TermsGateState();
}

class TermsGateState extends State<TermsGate> {
  final _pages = GlobalKey<NavigatorState>();
  OwnProfileReader? _user;
  String? _blocked;
  String? _checking;

  bool get isBlocking => _blocked != null;

  /// Asks [uid] about the terms if they have to. Called by [TermsCheckpoint].
  Future<void> check(String uid) async {
    if (_blocked == uid || _checking == uid) return;
    final user = _listenToUser();
    _checking = uid;
    try {
      final needed = await widget.needsAcceptance();
      if (!mounted || !needed || user.currentUserId != uid) return;
      AppShellReadiness.setTermsBlocking(uid, blocking: true);
      setState(() => _blocked = uid);
    } catch (e) {
      AppLogger.warning('Terms check skipped: $e');
    } finally {
      if (_checking == uid) _checking = null;
    }
  }

  /// Android's back while the page shows: back within the page, otherwise out
  /// of the app. Never to the pages underneath.
  Future<bool> handleBack() async {
    if (!isBlocking) return false;
    final handled = await _pages.currentState?.maybePop() ?? false;
    if (!handled) await SystemNavigator.pop();
    return true;
  }

  OwnProfileReader _listenToUser() =>
      _user ??= widget.user()..addListener(_onUserChanged);

  void _onUserChanged() {
    if (!isBlocking || _user?.currentUserId == _blocked) return;
    _open();
    // The page's own navigator is gone with it, so the sign-out it started
    // cannot lead anywhere.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _user?.currentUserId != null) return;
      widget.appNavigator.currentState?.pushNamedAndRemoveUntil(
        Routes.auth,
        (_) => false,
      );
    });
  }

  Future<void> _accept() async {
    final uid = _blocked;
    if (uid == null) return;
    await widget.acceptTerms(uid);
    if (mounted && _blocked == uid) _open();
  }

  void _open() {
    final uid = _blocked;
    setState(() => _blocked = null);
    if (uid != null) {
      AppShellReadiness.setTermsBlocking(uid, blocking: false);
      if (AppShellReadiness.isReady(uid)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !AppShellReadiness.isReady(uid)) return;
          final navContext = widget.appNavigator.currentContext;
          if (navContext != null) {
            unawaited(DeepLinkHandler().processPendingDeepLink(navContext));
          }
          unawaited(IncomingShareHandler().processPendingShare());
        });
      }
    }
    // The page's navigator told Android whether it could go back; that answer
    // must not outlive it.
    const NavigationNotification(canHandlePop: true).dispatch(context);
  }

  // The page reaches the legal texts, nothing else. A sign-out that failed asks
  // for the sign-in page while the person is still signed in: signing in again
  // from there would open the app inside the gate.
  Route<dynamic>? _pageRoute(RouteSettings settings) {
    final name = settings.name;
    if (name == Navigator.defaultRouteName || name == Routes.auth) {
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => TermsRenewalPage(onAccept: _accept),
      );
    }
    const allowed = {
      Routes.termsOfService,
      Routes.privacyPolicy,
      Routes.communityGuidelines,
    };
    return allowed.contains(name)
        ? AppRouter.generateRoute(settings)
        : AppRouter.handleUnknownRoute(settings);
  }

  @override
  void dispose() {
    if (_blocked != null) {
      AppShellReadiness.setTermsBlocking(_blocked!, blocking: false);
    }
    _user?.removeListener(_onUserChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final insets = widget.insets ?? (page) => page;
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: isBlocking,
          child: ExcludeFocus(excluding: isBlocking, child: widget.child),
        ),
        if (isBlocking)
          insets(
            ScaffoldMessenger(
              key: ValueKey(_blocked),
              // The app's hero controller belongs to the app's navigator.
              child: HeroControllerScope.none(
                // Without nodes of its own the page's semantics are rebuilt
                // when a focus ring joins it, and on the web a text field
                // then loses the focus after its first letter.
                child: Semantics(
                  container: true,
                  explicitChildNodes: true,
                  child: Navigator(key: _pages, onGenerateRoute: _pageRoute),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Stands around the signed-in app and has [TermsGate] ask about the terms.
///
/// `AuthWrapper` draws it only when nothing else is left to answer: an account
/// waiting for deletion, a new Google or Apple account on its own terms page
/// and a new account in the introduction never get here.
class TermsCheckpoint extends StatefulWidget {
  const TermsCheckpoint({required this.uid, required this.child, super.key});

  final String uid;
  final Widget child;

  @override
  State<TermsCheckpoint> createState() => _TermsCheckpointState();
}

class _TermsCheckpointState extends State<TermsCheckpoint> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) TermsGate.maybeOf(context)?.check(widget.uid);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
