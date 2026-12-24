/// BUT-1819: what the source URL's own tap handler does when a link will not
/// open. No test here opens a real browser.
library;

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/widgets/recipe/recipe_source_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../test_support/base_unit_test.dart';

/// A launcher that accepts everything, standing in for an OS that opens the
/// link. The success control's double.
class _AcceptingUrlLauncher extends UrlLauncherPlatform
    with MockPlatformInterfaceMixin {
  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async => true;
}

/// A launcher that refuses everything, standing in for the OS declining to
/// open a link that is perfectly well-formed. Swapping
/// `UrlLauncherPlatform.instance` is the seam `linkified_text_test.dart`
/// already uses; it bypasses the platform channel, so the answer arrives on
/// the same microtask queue `pump` drains.
///
/// Only `launchUrl` is stubbed: `openExternalLink` has no `canLaunchUrl`
/// pre-check. That was dropped in review — the plugin documents `canLaunchUrl`
/// as answering a PERMISSION question, and `ios/Runner/Info.plist` declares no
/// `LSApplicationQueriesSchemes`, so on iOS it can refuse a link that would
/// have opened.
class _RefusingUrlLauncher extends UrlLauncherPlatform
    with MockPlatformInterfaceMixin {
  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async => false;
}

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  /// Pumps a button that runs [onTap], so the handler gets a real mounted
  /// context with a `ScaffoldMessenger` above it.
  Future<void> pumpTapper(
    WidgetTester tester,
    Future<void> Function(BuildContext) onTap,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => onTap(context),
              child: const Text('tap'),
            ),
          ),
        ),
      ),
    );
  }

  group('launchSourceUrl', () {
    testWidgets('a refused link says so instead of doing nothing', (
      tester,
    ) async {
      // The row's own tap handler. It used to swallow every failure, so a
      // value the row had DRAWN as tappable could be tapped forever with no
      // response — the same shape of lie the render guard removed from the row.
      //
      // The fixture is a REFUSED value: `openExternalLink` returns false at the
      // scheme line, before the plugin, which is the branch the fix added. The
      // OS-refuses-a-VALID-link case is pinned by the test below.
      await pumpTapper(
        tester,
        (context) => RecipeSourceCard.launchSourceUrl(
          context,
          'javascript:alert(1)',
        ),
      );
      await tester.tap(find.text('tap'));
      await tester.pump();

      expect(find.byType(SnackBar), findsOneWidget);
      final l10n = await AppLocalizations.delegate.load(const Locale('sv'));
      expect(find.text(l10n.errorCouldNotOpenLink), findsOneWidget);
    });

    testWidgets('a valid link the OS refuses also says so', (tester) async {
      // The case that matters most in practice, and the one an earlier version
      // of this file wrote off as untestable: the row DREW this as a link
      // because `isSafeExternalUrl` accepts it, the user taps it, and the OS
      // declines. Before the fix that was silence. Reaching it needs a
      // launcher that answers false rather than one that is absent — the
      // platform-instance seam, not a channel mock.
      final original = UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance = _RefusingUrlLauncher();
      addTearDown(() => UrlLauncherPlatform.instance = original);

      await pumpTapper(
        tester,
        (context) => RecipeSourceCard.launchSourceUrl(
          context,
          'https://ica.se/recept/pannkakor',
        ),
      );
      await tester.tap(find.text('tap'));
      await tester.pump();

      final l10n = await AppLocalizations.delegate.load(const Locale('sv'));
      expect(find.text(l10n.errorCouldNotOpenLink), findsOneWidget);
    });
  });

  group('the success control', () {
    testWidgets('a link that DOES open says nothing', (tester) async {
      // Without this, every test in the file asserts that a message appears,
      // and the mutant "show `errorCouldNotOpenLink` unconditionally" survives
      // all of them. This is also the only test that proves `launchSourceUrl`
      // consults the launcher at all on the happy path rather than short-
      // circuiting to a message.
      final original = UrlLauncherPlatform.instance;
      UrlLauncherPlatform.instance = _AcceptingUrlLauncher();
      addTearDown(() => UrlLauncherPlatform.instance = original);

      await pumpTapper(
        tester,
        (context) => RecipeSourceCard.launchSourceUrl(
          context,
          'https://ica.se/recept/pannkakor',
        ),
      );
      await tester.tap(find.text('tap'));
      await tester.pump();

      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
