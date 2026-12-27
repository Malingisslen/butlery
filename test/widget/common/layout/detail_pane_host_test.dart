// BUT-723: DetailPaneHost on a phone, in portrait and on a tablet held in
// landscape. Pages are stand-ins; the app router is not built here.

import 'dart:async';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';
import 'package:butlery/widgets/common/layout/layout_scaffolds.dart';
import 'package:butlery/widgets/common/layout/main_tab_shown.dart';
import 'package:butlery/widgets/common/navigation/adaptive_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

final _sv = AppLocalizationsSv();

Route<dynamic>? _routes(RouteSettings settings) {
  final name = settings.name;
  if (name == '/form') {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => const Scaffold(body: TextField()),
    );
  }
  if (name == '/leaf') {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (context) => Scaffold(
        body: const Text('leaf page'),
        bottomNavigationBar: LayoutScaffolds.detailBottomNav(context),
      ),
    );
  }
  if (name == '/a' || name == '/b' || name == '/inner') {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (context) => Scaffold(
        appBar: AppBar(title: Text('page $name')),
        body: name == '/b' || name == '/inner'
            ? const SizedBox.shrink()
            : TextButton(
                onPressed: () => openDetail(context, '/inner'),
                child: const Text('push inner'),
              ),
      ),
    );
  }
  return null;
}

class _Master extends StatelessWidget {
  const _Master();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        const Text('the list'),
        TextButton(
          onPressed: () => openDetail(context, '/a', selectionKey: 'a'),
          child: const Text('open a'),
        ),
        TextButton(
          onPressed: () => openDetail(context, '/b', selectionKey: 'b'),
          child: const Text('open b'),
        ),
        TextButton(
          onPressed: () => DetailPaneScope.maybeOf(context)?.offerFirst(
            const RouteSettings(name: '/b'),
            key: 'b',
          ),
          child: const Text('offer b'),
        ),
        Builder(
          builder: (context) => Text(
            DetailPaneScope.maybeOf(context)?.isSelected('a') ?? false
                ? 'a marked'
                : 'a unmarked',
          ),
        ),
      ],
    ),
  );
}

Widget _app({Widget? master}) => MaterialApp(
  locale: const Locale('sv'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  theme: AppTheme.lightTheme,
  onGenerateRoute: _routes,
  home: DetailPaneHost(
    master: master ?? const _Master(),
    onGenerateRoute: _routes,
  ),
);

void _size(WidgetTester tester, double w, double h) {
  tester.view.physicalSize = Size(w, h);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

DetailPaneController _controller(WidgetTester tester) =>
    DetailPaneScope.maybeOf(tester.element(find.text('the list')))!;

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

Iterable<String> _labelsUnder(SemanticsNode node) sync* {
  if (node.label.isNotEmpty) yield node.label;
  final children = <SemanticsNode>[];
  node.visitChildren((c) {
    children.add(c);
    return true;
  });
  for (final c in children) {
    yield* _labelsUnder(c);
  }
}

void main() {
  for (final size in const [Size(360, 800), Size(800, 1280)]) {
    testWidgets('${size.width.toInt()} x ${size.height.toInt()}: a tap '
        'pushes a full-screen page', (tester) async {
      _size(tester, size.width, size.height);
      await tester.pumpWidget(_app());

      expect(
        DetailPaneScope.maybeOf(tester.element(find.text('the list'))),
        isNull,
      );

      await _tap(tester, 'open a');

      expect(find.text('page /a'), findsOneWidget);
      expect(find.text('the list'), findsNothing);
    });
  }

  // BUT-2696: turning to portrait must not tear down what the user is in.
  group('turned to portrait', () {
    Future<void> turn(WidgetTester tester, {required bool portrait}) async {
      tester.view.physicalSize = portrait
          ? const Size(800, 1280)
          : const Size(1280, 800);
      await tester.pumpAndSettle();
    }

    testWidgets('a picked page stays alive, full screen, and turning back '
        'puts it beside the list', (tester) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(_app());
      await _tap(tester, 'open a');
      final page = tester.element(find.text('page /a'));

      await turn(tester, portrait: true);
      expect(page.mounted, isTrue);
      expect(find.text('page /a'), findsOneWidget);
      expect(find.text('the list'), findsNothing);
      expect(find.byType(BackButton), findsOneWidget);

      await turn(tester, portrait: false);
      expect(page.mounted, isTrue);
      expect(find.text('the list'), findsOneWidget);
      expect(find.byType(BackButton), findsNothing);
    });

    testWidgets('what a page awaits still finds it mounted', (tester) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(_app());
      await _tap(tester, 'open a');
      final page = tester.element(find.text('page /a'));
      final left = Navigator.of(page, rootNavigator: true).push<void>(
        MaterialPageRoute<void>(builder: (_) => const Text('cooking')),
      );
      await tester.pumpAndSettle();

      await turn(tester, portrait: true);
      Navigator.of(
        tester.element(find.text('cooking')),
        rootNavigator: true,
      ).pop();
      await left;

      expect(page.mounted, isTrue);
    });

    testWidgets('the back arrow and system back both show the list', (
      tester,
    ) async {
      for (final system in const [false, true]) {
        _size(tester, 1280, 800);
        await tester.pumpWidget(_app());
        await _tap(tester, 'open a');
        await turn(tester, portrait: true);

        if (system) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(find.byType(BackButton));
        }
        await tester.pumpAndSettle();

        expect(find.text('the list'), findsOneWidget, reason: '$system');
        expect(find.text('page /a'), findsNothing);

        // The list offers its default again, as on a fresh start.
        await turn(tester, portrait: false);
        expect(_controller(tester).selected, isNull);
        await _tap(tester, 'offer b');
        expect(find.text('page /b'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('a page pushed on the right is popped first', (tester) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(_app());
      await _tap(tester, 'open a');
      await _tap(tester, 'push inner');
      await turn(tester, portrait: true);
      expect(find.text('page /inner'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('page /a'), findsOneWidget);
    });

    // The web and a screen reader tap through semantics, with no pointer.
    testWidgets('a default with something open over it stays, with no touch', (
      tester,
    ) async {
      for (final root in const [true, false]) {
        _size(tester, 1280, 800);
        await tester.pumpWidget(_app());
        await _tap(tester, 'offer b');
        final page = tester.element(find.text('page /b'));
        unawaited(
          Navigator.of(page, rootNavigator: root).push<void>(
            MaterialPageRoute<void>(builder: (_) => const Text('over')),
          ),
        );
        await tester.pumpAndSettle();
        await turn(tester, portrait: true);
        Navigator.of(
          tester.element(find.text('over')),
          rootNavigator: root,
        ).pop();
        await tester.pumpAndSettle();

        expect(page.mounted, isTrue, reason: 'root: $root');
        expect(find.text('page /b'), findsOneWidget, reason: 'root: $root');
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('opening and closing a page from the list in portrait leaves '
        'the default off screen', (tester) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(_app());
      await _tap(tester, 'offer b');
      await turn(tester, portrait: true);

      await _tap(tester, 'open a');
      Navigator.of(tester.element(find.text('page /a'))).pop();
      await tester.pumpAndSettle();

      expect(find.text('the list'), findsOneWidget);
      expect(find.text('page /b'), findsNothing);
    });

    testWidgets('a page replaced while it fills the screen can still be left', (
      tester,
    ) async {
      for (final inside in const [true, false]) {
        _size(tester, 1280, 800);
        await tester.pumpWidget(_app());
        await _tap(tester, 'open a');
        final controller = _controller(tester);
        await turn(tester, portrait: true);
        if (inside) {
          unawaited(
            Navigator.of(
              tester.element(find.text('page /a')),
            ).pushReplacementNamed('/b'),
          );
        } else {
          controller.open(const RouteSettings(name: '/b'), key: 'b');
        }
        await tester.pumpAndSettle();
        expect(find.text('page /b'), findsOneWidget, reason: '$inside');

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('the list'), findsOneWidget, reason: '$inside');
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    // Cooking mode covers every tab at once; only the one looked at keeps.
    testWidgets('a hidden tab does not keep its default when covered', (
      tester,
    ) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('sv'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme,
          home: MainTabShown(
            shown: false,
            child: DetailPaneHost(
              master: const _Master(),
              onGenerateRoute: _routes,
            ),
          ),
        ),
      );
      await _tap(tester, 'offer b');
      final navigator = Navigator.of(
        tester.element(find.text('page /b')),
        rootNavigator: true,
      );
      unawaited(
        navigator.push<void>(
          MaterialPageRoute<void>(builder: (_) => const Text('over')),
        ),
      );
      await tester.pumpAndSettle();
      await turn(tester, portrait: true);
      navigator.pop();
      await tester.pumpAndSettle();

      expect(find.text('the list'), findsOneWidget);
      expect(find.text('page /b'), findsNothing);
    });

    testWidgets('Helskärm ends at the turn, so landscape shows the list', (
      tester,
    ) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(_app());
      await _tap(tester, 'open a');
      _controller(tester).setExpanded(true);
      await tester.pumpAndSettle();

      await turn(tester, portrait: true);
      await turn(tester, portrait: false);

      expect(find.text('page /a'), findsOneWidget);
      expect(find.text('the list'), findsOneWidget);
    });

    testWidgets('a later offer never replaces a default the user touched', (
      tester,
    ) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(_app());
      await _tap(tester, 'offer b');
      final page = tester.element(find.text('page /b'));
      final controller = _controller(tester);
      await tester.tap(find.text('page /b'));
      await turn(tester, portrait: true);

      controller.offerFirst(const RouteSettings(name: '/a'), key: 'a');
      await tester.pumpAndSettle();

      expect(page.mounted, isTrue);
      expect(find.text('page /b'), findsOneWidget);
    });

    testWidgets('a default being typed in stays, with no touch', (
      tester,
    ) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(_app());
      _controller(
        tester,
      ).offerFirst(const RouteSettings(name: '/form'), key: 'f');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'halvskrivet');
      await turn(tester, portrait: true);

      expect(find.text('halvskrivet'), findsOneWidget);
      expect(find.text('the list'), findsNothing);
    });

    testWidgets('an untouched default shows the list, a touched one stays', (
      tester,
    ) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(_app());
      await _tap(tester, 'offer b');
      await turn(tester, portrait: true);
      expect(find.text('the list'), findsOneWidget);
      expect(find.text('page /b'), findsNothing);

      await turn(tester, portrait: false);
      await tester.tap(find.text('page /b'));
      await turn(tester, portrait: true);
      expect(find.text('page /b'), findsOneWidget);
      expect(find.text('the list'), findsNothing);
    });
  });

  group('1280 x 800', () {
    testWidgets('shows list and detail, and a tap swaps the detail', (
      tester,
    ) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(_app());

      await _tap(tester, 'open a');
      expect(find.text('the list'), findsOneWidget);
      expect(find.text('page /a'), findsOneWidget);
      expect(find.text('a marked'), findsOneWidget);

      await _tap(tester, 'open b');
      expect(find.text('the list'), findsOneWidget);
      expect(find.text('page /b'), findsOneWidget);
      expect(find.text('page /a'), findsNothing);
      expect(find.text('a unmarked'), findsOneWidget);
    });

    testWidgets('an empty surface until something is offered or picked', (
      tester,
    ) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(_app());

      expect(find.byType(Navigator), findsOneWidget);
      expect(find.textContaining('page /'), findsNothing);
    });

    testWidgets('an offer shows before any tap and a pick is never replaced', (
      tester,
    ) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(_app());

      await _tap(tester, 'offer b');
      expect(find.text('page /b'), findsOneWidget);

      await _tap(tester, 'open a');
      expect(find.text('page /a'), findsOneWidget);

      await _tap(tester, 'offer b');
      expect(find.text('page /a'), findsOneWidget);
      expect(find.text('page /b'), findsNothing);
    });

    testWidgets('a push from inside the detail stays on the right and '
        'system back pops it there first', (tester) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(_app());
      await _tap(tester, 'open a');

      await _tap(tester, 'push inner');
      expect(find.text('page /inner'), findsOneWidget);
      expect(find.text('the list'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text('page /inner'), findsNothing);
      expect(find.text('page /a'), findsOneWidget);
      expect(find.text('the list'), findsOneWidget);
    });

    testWidgets('on the first page, system back leaves the host', (
      tester,
    ) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('sv'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => DetailPaneHost(
                    master: const _Master(),
                    onGenerateRoute: _routes,
                  ),
                ),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await _tap(tester, 'go');
      await _tap(tester, 'open a');
      expect(find.text('page /a'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text('go'), findsOneWidget);
      expect(find.text('the list'), findsNothing);
    });

    testWidgets('Helskärm hides the list, and back brings it back first', (
      tester,
    ) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(_app());
      await _tap(tester, 'open a');
      await _tap(tester, 'push inner');

      _controller(tester).setExpanded(true);
      await tester.pumpAndSettle();
      expect(find.text('the list'), findsNothing);
      expect(find.text('the list', skipOffstage: false), findsOneWidget);
      expect(find.text('page /inner'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(_controller(tester).expanded, isFalse);
      expect(find.text('the list'), findsOneWidget);
      expect(find.text('page /inner'), findsOneWidget);
    });

    testWidgets('the two sides are separate, labelled semantics containers', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      _size(tester, 1280, 800);
      await tester.pumpWidget(_app());
      await _tap(tester, 'open a');

      final list = tester.getSemantics(
        find.bySemanticsLabel(_sv.a11yDetailPaneList),
      );
      final detail = tester.getSemantics(
        find.bySemanticsLabel(_sv.a11yDetailPaneDetail),
      );

      expect(_labelsUnder(list), contains('the list'));
      expect(_labelsUnder(list), isNot(contains('page /a')));
      expect(_labelsUnder(detail), contains('page /a'));
      expect(_labelsUnder(detail), isNot(contains('the list')));
      handle.dispose();
    });

    testWidgets('a page that pops its only route empties the right side', (
      tester,
    ) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(_app());
      await _tap(tester, 'open a');
      _controller(tester).setExpanded(true);
      await tester.pumpAndSettle();

      // What a save or a delete does: a bare pop on the pane's first page.
      Navigator.of(tester.element(find.text('page /a'))).pop();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('page /a'), findsNothing);
      expect(find.text('the list'), findsOneWidget);
      expect(_controller(tester).selected, isNull);
      expect(_controller(tester).expanded, isFalse);
      expect(find.text('a unmarked'), findsOneWidget);

      await _tap(tester, 'open a');
      expect(find.text('page /a'), findsOneWidget);
    });

    testWidgets('a page that replaces the stack keeps the selection and '
        'shows the new page', (tester) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(_app());
      await _tap(tester, 'open a');
      Navigator.of(
        tester.element(find.text('page /a')),
      ).pushNamedAndRemoveUntil('/b', (_) => false);
      await tester.pumpAndSettle();

      expect(find.text('page /b'), findsOneWidget);
      expect(_controller(tester).selected, isNotNull);
    });

    testWidgets('popping a page pushed on top keeps the selection', (
      tester,
    ) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(_app());
      await _tap(tester, 'open a');
      await _tap(tester, 'push inner');
      Navigator.of(tester.element(find.text('page /inner'))).pop();
      await tester.pumpAndSettle();

      expect(find.text('page /a'), findsOneWidget);
      expect(_controller(tester).isSelected('a'), isTrue);
    });

    testWidgets('a leaf page beside the list draws no bottom row; on its own '
        'it does', (tester) async {
      _size(tester, 1280, 800);
      await tester.pumpWidget(_app());
      _controller(tester).open(const RouteSettings(name: '/leaf'), key: 'l');
      await tester.pumpAndSettle();
      expect(find.text('leaf page'), findsOneWidget);
      expect(find.byType(ButleryBottomNavigation), findsNothing);

      _size(tester, 360, 800);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('sv'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: const Text('leaf page'),
              bottomNavigationBar: LayoutScaffolds.detailBottomNav(context),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ButleryBottomNavigation), findsOneWidget);
    });
  });
}
