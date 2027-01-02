// lib/widgets/common/layout/layout_scaffolds.dart
//
// BUT-188: IndexedStack for tab state preservation
// PQ-17: the shell's four tabs Hem · Meny · Inköp · Mer and the separate
// plus.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:butlery/widgets/import/background_import_bar.dart';
import 'package:butlery/views/mina_recept_view.dart';
import 'package:butlery/views/more/more_view.dart';
import 'package:butlery/views/veckomeny_view.dart';
import 'package:butlery/views/unified_shopping_view.dart';
import 'package:butlery/widgets/common/navigation/adaptive_navigation.dart';
import 'package:butlery/widgets/common/pwa_install_banner.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';
import 'package:butlery/widgets/common/layout/main_tab_shown.dart';
import 'package:butlery/core/router/app_router.dart';
import 'package:butlery/widgets/common/sessions_revoked_notice_dialog.dart';
import 'package:butlery/widgets/whats_new/whats_new_sheet.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/core/keyboard/app_actions.dart'
    show AppActions, mainTabSwitchRequest;

/// Layout scaffold components for main navigation.
/// This module provides the main menu with bottom navigation.
class LayoutScaffolds {
  /// Hem: the greeting and the recipe library
  /// Today the library.
  static const int homeTab = 0;

  /// Meny (the week menu; the label is "Meny", beslut B-17).
  static const int menuTab = 1;

  /// Inköp (the shopping list).
  static const int shoppingTab = 2;

  /// Mer.
  static const int moreTab = 3;

  static const int _tabCount = 4;

  /// Main layout with bottom navigation and IndexedStack for tab persistence.
  ///
  /// [initialIndex] sets the tab shown on first build (e.g. from deep link).
  ///
  /// [tabBuilder] replaces the four tab views, for tests only.
  static Widget mainMenu({
    int? initialIndex,
    PreferredSizeWidget? appBar,
    Widget Function(int tab)? tabBuilder,
  }) {
    return _MainMenuLayout(
      initialIndex: initialIndex ?? homeTab,
      appBar: appBar,
      tabBuilder: tabBuilder,
    );
  }

  /// BUT-1526: standard bottom navigation for detail/leaf views (settings,
  /// legal, notifications, FAQ) so the four main destinations and the plus
  /// stay one tap away. Stack-based `pushNamed` so Back returns to the detail
  /// view.
  ///
  /// `currentIndex` is null on purpose — none of these leaf views is one of the
  /// four main tabs, so nothing should render as selected.
  ///
  /// Beside a list on a tablet (BUT-723) the shell's rail is already on
  /// screen, so the page draws no row of its own.
  ///
  /// Nor does a page read while signed out, such as the terms from the
  /// sign-in page: every tab would lead back to the sign-in.
  static Widget detailBottomNav(BuildContext context) {
    if (DetailPane.isInside(context)) return const SizedBox.shrink();
    if (ServiceLocator.tryGet<AuthService>()?.isAuthenticated == false) {
      // Scaffold takes the bottom inset from the body when this slot is filled.
      return const SafeArea(top: false, child: SizedBox.shrink());
    }
    final items = ButleryAdaptiveNavigation.getNavigationItems(context);
    return ButleryBottomNavigation(
      currentIndex: null,
      items: items,
      onTap: (index) => items[index].route == Routes.home
          ? AppActions.returnToHome(Navigator.of(context, rootNavigator: true))
          : Navigator.pushNamed(context, items[index].route),
    );
  }
}

/// The shell: IndexedStack keeps each tab's scroll position and filters
/// "tills appen stängs", and the chosen tab survives
/// the OS killing the app (state restoration).
class _MainMenuLayout extends StatefulWidget {
  final int initialIndex;
  final PreferredSizeWidget? appBar;
  final Widget Function(int tab)? tabBuilder;

  const _MainMenuLayout({
    required this.initialIndex,
    this.appBar,
    this.tabBuilder,
  });

  @override
  State<_MainMenuLayout> createState() => _MainMenuLayoutState();
}

class _MainMenuLayoutState extends State<_MainMenuLayout>
    with RestorationMixin {
  late final RestorableInt _selected = RestorableInt(
    _clamp(widget.initialIndex),
  );

  /// The tab views, built lazily on first visit and kept (BUT-188, BUT-2801).
  final List<Widget?> _tabs = List.filled(LayoutScaffolds._tabCount, null);
  late final Set<int> _visitedTabs = {_selected.value};
  // Tabs whose right side fills the screen in portrait (BUT-2696); system
  // back closes that page instead of leaving the tab.
  final Set<int> _paneHoldsBack = {};

  static int _clamp(int index) => index.clamp(0, LayoutScaffolds._tabCount - 1);

  int get _selectedIndex => _selected.value;

  @override
  String? get restorationId => 'main_shell';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_selected, 'selected_tab');
    _visitedTabs.add(_selected.value);
  }

  @override
  void initState() {
    super.initState();
    // BUT-521: react to keyboard shortcut (Ctrl/Cmd+1-3) tab switches.
    mainTabSwitchRequest.addListener(_onTabSwitchRequest);
    AppActions.mainMenuOpened();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(showWhatsNewIfDue(context));
      if (mounted) unawaited(showSessionsRevokedNoticeIfDue(context));
    });
  }

  @override
  void dispose() {
    mainTabSwitchRequest.removeListener(_onTabSwitchRequest);
    AppActions.mainMenuClosed();
    _selected.dispose();
    super.dispose();
  }

  void _select(int index) {
    final next = _clamp(index);
    if (next == _selectedIndex) return;
    setState(() {
      _visitedTabs.add(next);
      _selected.value = next;
    });
  }

  void _onTabSwitchRequest() {
    if (!mounted) return;
    _select(mainTabSwitchRequest.value);
  }

  Widget _buildTab(int index) {
    final custom = widget.tabBuilder;
    _tabs[index] ??= _hearBack(
      index,
      custom != null
          ? custom(index)
          : switch (index) {
              LayoutScaffolds.homeTab => _withDetailPane(
                const MinaReceptView(),
              ),
              LayoutScaffolds.menuTab => _withDetailPane(
                const VeckomenyView(),
              ),
              LayoutScaffolds.shoppingTab => const UnifiedShoppingView(),
              LayoutScaffolds.moreTab => _withDetailPane(const MoreView()),
              _ => const SizedBox.shrink(),
            },
    );
    return _tabs[index]!;
  }

  Widget _hearBack(int index, Widget tab) =>
      NotificationListener<DetailPaneHoldsBack>(
        onNotification: (note) {
          note.holds ? _paneHoldsBack.add(index) : _paneHoldsBack.remove(index);
          return true;
        },
        child: tab,
      );

  // BUT-723: list and chosen item side by side on a tablet in landscape.
  Widget _withDetailPane(Widget tab) => DetailPaneHost(
    master: tab,
    onGenerateRoute: AppRouter.generateRoute,
  );

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _selectedIndex == LayoutScaffolds.homeTab,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop &&
            !_paneHoldsBack.contains(_selectedIndex) &&
            _selectedIndex != LayoutScaffolds.homeTab) {
          _select(LayoutScaffolds.homeTab);
          // BUT-521: keep notifier in sync with local state so the next
          // shortcut to tab 0 isn't deduped as a no-op.
          mainTabSwitchRequest.value = LayoutScaffolds.homeTab;
        }
      },
      child: AdaptiveNavigationScaffold(
        currentIndex: _selectedIndex,
        items: ButleryAdaptiveNavigation.getNavigationItems(context),
        appBar: widget.appBar,
        onNavigationChanged: (index) {
          _select(index);
          // BUT-521: keep notifier in sync with local state so a subsequent
          // Cmd/Ctrl+1-3 to the same index isn't deduped as a no-op.
          mainTabSwitchRequest.value = index;
        },
        body: Column(
          children: [
            // Self-hides on non-web (stub returns canPromptInstall=false)
            // and on web until the 3-session install-prompt heuristic fires.
            const PwaInstallBanner(),
            Expanded(
              child: IndexedStack(
                index: _selectedIndex,
                children: List.generate(
                  LayoutScaffolds._tabCount,
                  (index) => _visitedTabs.contains(index)
                      ? MainTabShown(
                          shown: index == _selectedIndex,
                          child: _buildTab(index),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ),
            // BUT-2484: only here, so forms and cooking mode never show it.
            const BackgroundImportBar(),
          ],
        ),
      ),
    );
  }
}
