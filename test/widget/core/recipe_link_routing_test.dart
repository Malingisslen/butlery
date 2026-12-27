// BUT-681: a recipe link reaches its page, waits for the main pages, and is
// never read as a web page to import.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/bootstrap/handlers/deep_link_handler.dart';
import 'package:butlery/core/bootstrap/handlers/incoming_share_handler.dart';
import 'package:butlery/core/bootstrap/handlers/recipe_link_handler.dart';
import 'package:butlery/core/bootstrap/handlers/short_link.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as prod_locator;
import 'package:butlery/core/router/shared_import_route.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/import/incoming_share_service.dart';
import 'package:butlery/widgets/common/feedback_fab.dart' show appNavigatorKey;

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/linked_recipe_answer.dart';
import '../../infrastructure/factories/mock_factory.dart';

class _MockShareService extends Mock implements IncomingShareService {}

const _code = linkedRecipeCode;
const _uid = 'deepLinkUser0123456789ab';
const _web = 'https://butlery.se/r/$_code';
const _app = 'https://app.butlery.se/s/$_code';

void main() {
  group('reading the link', () {
    test('both addresses give the code, with any query', () {
      for (final link in [
        _web,
        _app,
        'https://www.butlery.se/r/$_code',
        '$_web?utm_source=x',
        '$_app/',
        '$_web/bild',
        'https://www.butlery.se/r/$_code/bild?x=1',
      ]) {
        expect(recipeLinkCodeOf(Uri.parse(link)), _code, reason: link);
      }
    });

    test('short codes, invitations and foreign hosts are not recipe links', () {
      for (final link in [
        'https://app.butlery.se/s/Ab3dE5gH',
        'https://butlery.se/s/$_code',
        'https://app.butlery.se/r/$_code',
        'https://butlery.se/invite?id=abc',
        'https://butlery.se/r/$_code/annat',
        'https://butlery.se/r/$_code/bild/mer',
        'https://app.butlery.se/s/$_code/bild',
        'https://evil.example/r/$_code',
        'http://butlery.se/r/$_code',
      ]) {
        expect(recipeLinkCodeOf(Uri.parse(link)), isNull, reason: link);
      }
      expect(shortCodeOf(Uri.parse(_app)), isNull);
      expect(
        shortCodeOf(Uri.parse('https://app.butlery.se/s/Ab3dE5gH')),
        'Ab3dE5gH',
      );
    });

    test('a scheme typed with capitals is the same link', () {
      for (final text in [
        'HTTPS://butlery.se/r/$_code',
        'Http://butlery.se/r/$_code',
        'Kolla HTTPS://butlery.se/r/$_code',
        '$_web/bild',
      ]) {
        final route = routeForSharedText(text)!;
        expect(route.route, Routes.linkedRecipe, reason: text);
        expect(route.arguments, _code, reason: text);
      }
    });

    test('every form of the link is taken out of text kept on the device', () {
      for (final link in [
        _web,
        _app,
        'butlery.se/r/$_code',
        'app.butlery.se/s/$_code',
        'http://www.butlery.se/r/$_code',
        'HTTPS://Butlery.se/r/$_code',
        '$_web?utm_source=x',
      ]) {
        expect(
          withoutRecipeLinks('före $link efter'),
          'före  efter',
          reason: link,
        );
      }
      const other = 'https://app.butlery.se/s/Ab3dE5gH https://butlery.se/om';
      expect(withoutRecipeLinks(other), other);
    });

    test('a pasted or shared link opens the recipe, not the import', () {
      for (final text in [
        _web,
        'butlery.se/r/$_code',
        'Testa den här!\n$_web',
        'Kolla: $_app.',
      ]) {
        final route = routeForSharedText(text)!;
        expect(route.route, Routes.linkedRecipe, reason: text);
        expect(route.arguments, _code, reason: text);
      }
    });

    test('a recipe written out with such a link keeps no link as source', () {
      final route = routeForSharedText('Gryta\n1 kg kött\nKoka.\n$_web')!;

      expect(route.route, Routes.smartImport);
      expect((route.arguments as SmartImportRouteArgs).sourceUrl, isNull);
    });
  });

  group('opening', () {
    late List<RouteSettings> pushed;
    late DeepLinkHandler handler;

    Future<void> setUpAuth({required bool signedIn}) async {
      TestServiceLocator.registerMock<AuthRepository>(
        MockFactory.createAuthRepository(
          isAuthenticated: signedIn,
          userId: _uid,
        ),
      );
    }

    setUp(() async {
      await TestServiceLocator.initialize();
      prod_locator.ServiceLocator.initialize(DIContainer());
      await setUpAuth(signedIn: true);
      pushed = [];
      handler = DeepLinkHandler()..reset();
      IncomingShareHandler().reset();
    });

    tearDown(() async {
      handler.reset();
      IncomingShareHandler().reset();
      await TestServiceLocator.reset();
      prod_locator.ServiceLocator.reset();
    });

    Widget app({Widget home = const Scaffold()}) => MaterialApp(
      navigatorKey: appNavigatorKey,
      onGenerateRoute: (settings) {
        pushed.add(settings);
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const Scaffold(),
        );
      },
      home: home,
    );

    Future<BuildContext> pumpApp(WidgetTester tester) async {
      await tester.pumpWidget(app());
      return tester.element(find.byType(Scaffold).first);
    }

    Iterable<Object?> opened() => pushed
        .where((r) => r.name == Routes.linkedRecipe)
        .map((r) => r.arguments);

    testWidgets('a tapped link opens the page once the app is ready', (
      tester,
    ) async {
      final context = await pumpApp(tester);
      RecipeLinkReadiness.markReady(_uid);

      await tester.runAsync(() => handler.processDeepLink(_app, context));
      await tester.pump();

      expect(opened(), [_code]);
    });

    testWidgets('a broken query does not stop the recipe link', (
      tester,
    ) async {
      final context = await pumpApp(tester);
      RecipeLinkReadiness.markReady(_uid);

      await tester.runAsync(
        () => handler.processDeepLink('$_web?a=%FF', context),
      );
      await tester.pump();

      expect(opened(), [_code]);
    });

    testWidgets('before the main pages it waits, and opens from them', (
      tester,
    ) async {
      final context = await pumpApp(tester);
      await tester.runAsync(() => handler.processDeepLink(_app, context));
      await tester.pump();
      expect(opened(), isEmpty);

      await tester.pumpWidget(
        app(
          home: const RecipeLinkCheckpoint(uid: _uid, child: Scaffold()),
        ),
      );
      await tester.pumpAndSettle();

      expect(opened(), [_code]);
    });

    testWidgets('signed out it waits through sign-in', (tester) async {
      await setUpAuth(signedIn: false);
      final context = await pumpApp(tester);
      await tester.runAsync(() => handler.processDeepLink(_web, context));
      expect(opened(), isEmpty);

      await setUpAuth(signedIn: true);
      await tester.pumpWidget(
        app(
          home: const RecipeLinkCheckpoint(uid: _uid, child: Scaffold()),
        ),
      );
      await tester.pumpAndSettle();

      expect(opened(), [_code]);
    });

    testWidgets('another account being ready does not open it', (tester) async {
      final context = await pumpApp(tester);
      RecipeLinkReadiness.markReady('someone-else');

      await tester.runAsync(() => handler.processDeepLink(_app, context));
      await tester.pump();

      expect(opened(), isEmpty);
    });

    testWidgets('a shared link waits for the main pages too', (tester) async {
      await pumpApp(tester);
      final shares = IncomingShareHandler();
      shares.authResolver = () =>
          prod_locator.ServiceLocator.tryGet<AuthRepository>();
      final service = _MockShareService();
      when(service.getInitialSharedImages).thenAnswer((_) async => []);
      when(service.getInitialSharedText).thenAnswer((_) async => _web);
      when(() => service.mediaStream).thenAnswer((_) => const Stream.empty());
      when(() => service.textStream).thenAnswer((_) => const Stream.empty());
      final navigated = <String>[];
      shares.navigateText = (route) {
        navigated.add(route.route);
        return true;
      };
      await shares.initialize(service: service);

      await shares.processPendingShare();
      expect(navigated, isEmpty);

      RecipeLinkReadiness.markReady(_uid);
      await shares.processPendingShare();
      expect(navigated, [Routes.linkedRecipe]);
    });

    testWidgets('a held link opens from the main pages', (tester) async {
      holdRecipeLink(_code);

      await tester.pumpWidget(
        app(
          home: const RecipeLinkCheckpoint(uid: _uid, child: Scaffold()),
        ),
      );
      await tester.pumpAndSettle();

      expect(opened(), [_code]);
    });

    for (final (name, link) in [
      ('url', 'butlery://import?url=${Uri.encodeComponent(_web)}'),
      ('text', 'butlery://import?text=${Uri.encodeComponent('Kolla $_web')}'),
    ]) {
      testWidgets('an import link with the recipe link as $name waits, then '
          'opens the recipe', (tester) async {
        final context = await pumpApp(tester);
        await tester.runAsync(() => handler.processDeepLink(link, context));
        await tester.pump();
        expect(pushed, isEmpty);

        await tester.pumpWidget(
          app(
            home: const RecipeLinkCheckpoint(uid: _uid, child: Scaffold()),
          ),
        );
        await tester.pumpAndSettle();

        expect(pushed.map((r) => r.name), [Routes.linkedRecipe]);
        expect(opened(), [_code]);
      });
    }
  });
}
