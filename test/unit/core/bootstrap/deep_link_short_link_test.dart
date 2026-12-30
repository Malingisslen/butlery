/// BUT-2462: the short link the app hands out when sharing
/// (`https://butlery.se/s/<code>`) opens what it stands for. The long link
/// behind a code is a stranger's input, so anything that is not a share link
/// on our own host ends in the unavailable notice.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/bootstrap/handlers/app_shell_readiness.dart';
import 'package:butlery/core/bootstrap/handlers/deep_link_handler.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as prod_locator;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/services/deep_link_service.dart';
import 'package:butlery/widgets/common/feedback_fab.dart' show appNavigatorKey;

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

void main() {
  const code = 'Ab3dE5gH';
  const recipeId = 'abcdefghij0123456789ab';
  final shortLink = 'https://butlery.se/s/$code';

  late DeepLinkHandler handler;
  late MockDeepLinkRepository deepLinks;
  late MockRecipeRepository recipes;
  late List<RouteSettings> pushed;

  setUp(() async {
    await TestServiceLocator.initialize();
    prod_locator.ServiceLocator.initialize(DIContainer());
    TestServiceLocator.registerMock<AuthRepository>(
      MockFactory.createAuthRepository(
        isAuthenticated: true,
        userId: 'deepLinkUser0123456789ab',
      ),
    );
    deepLinks = MockDeepLinkRepository();
    recipes = MockRecipeRepository();
    TestServiceLocator.registerMock<DeepLinkService>(
      DeepLinkService(
        deepLinkRepository: deepLinks,
        isAuthenticated: () => true,
      ),
    );
    TestServiceLocator.registerMock<RecipeRepository>(recipes);
    when(() => recipes.read(recipeId)).thenAnswer(
      (_) async => RecipeFactory.build(id: recipeId, title: 'Delad gryta'),
    );
    pushed = [];
    handler = DeepLinkHandler()..reset();
    AppShellReadiness.markReady('deepLinkUser0123456789ab');
  });

  tearDown(() async {
    AppShellReadiness.reset();
    await TestServiceLocator.reset();
    prod_locator.ServiceLocator.reset();
  });

  Future<void> open(WidgetTester tester, String link) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: const SizedBox(),
        onGenerateRoute: (settings) {
          pushed.add(settings);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const SizedBox(),
          );
        },
      ),
    );
    final context = tester.element(find.byType(Scaffold).first);
    await tester.runAsync(() => handler.processDeepLink(link, context));
    await tester.pump();
  }

  Finder unavailableNotice() =>
      find.text(AppLocalizationsSv().deepLinkUnavailable);

  testWidgets('a short link to a recipe opens that recipe', (tester) async {
    when(() => deepLinks.getLongUrl(code)).thenAnswer(
      (_) async => 'https://butlery.se/recipe?id=$recipeId&type=recipe',
    );

    await open(tester, shortLink);

    final recipePushes = pushed.where((r) => r.name == Routes.recipeDetail);
    expect(recipePushes, hasLength(1));
    expect(unavailableNotice(), findsNothing);
  });

  testWidgets('an unknown code shows the unavailable notice', (tester) async {
    when(() => deepLinks.getLongUrl(code)).thenAnswer((_) async => null);

    await open(tester, shortLink);

    expect(unavailableNotice(), findsOneWidget);
    expect(pushed.where((r) => r.name == Routes.recipeDetail), isEmpty);
  });

  testWidgets('a code that points outside butlery.se is not followed', (
    tester,
  ) async {
    when(
      () => deepLinks.getLongUrl(code),
    ).thenAnswer((_) async => 'https://evil.example/recipe?id=$recipeId');

    await open(tester, shortLink);

    expect(unavailableNotice(), findsOneWidget);
    verifyNever(() => recipes.read(any()));
  });

  testWidgets('the 7-day expiry runs on the long link behind the code', (
    tester,
  ) async {
    final stale = clock
        .now()
        .subtract(const Duration(days: 8))
        .millisecondsSinceEpoch;
    when(() => deepLinks.getLongUrl(code)).thenAnswer(
      (_) async => 'https://butlery.se/recipe?id=$recipeId&timestamp=$stale',
    );

    await open(tester, shortLink);

    expect(find.text(AppLocalizationsSv().deepLinkExpired), findsOneWidget);
    verifyNever(() => recipes.read(any()));
  });

  group('share links to recipes saved under a UUID v4 id', () {
    // Recipes are saved under `const Uuid().v4()`: 36 characters with hyphens.
    const uuidId = '3f2b8c1e-7a4d-4e9b-9c2a-1d5e6f7a8b9c';
    const sharerUid = 'abcdefghijklmnopqrstuvwxyz12';

    setUp(() {
      when(() => recipes.read(uuidId)).thenAnswer(
        (_) async => RecipeFactory.build(id: uuidId, title: 'Egen gryta'),
      );
      when(
        () => recipes.readSharedRecipe(
          ownerId: any(named: 'ownerId'),
          recipeId: any(named: 'recipeId'),
        ),
      ).thenAnswer(
        (_) async => RecipeFactory.build(id: uuidId, title: 'Delad gryta'),
      );
    });

    testWidgets('a short link carrying a UUID recipe id opens the recipe', (
      tester,
    ) async {
      when(() => deepLinks.getLongUrl(code)).thenAnswer(
        (_) async => 'https://butlery.se/recipe?id=$uuidId&type=recipe',
      );

      await open(tester, shortLink);

      expect(pushed.where((r) => r.name == Routes.recipeDetail), hasLength(1));
      expect(unavailableNotice(), findsNothing);
    });

    testWidgets('a recipe link with an invalid id says it is unavailable', (
      tester,
    ) async {
      await open(tester, 'https://butlery.se/recipe?id=bad%2Fid');

      expect(unavailableNotice(), findsOneWidget);
      expect(pushed.where((r) => r.name == Routes.recipeDetail), isEmpty);
      verifyNever(() => recipes.read(any()));
    });

    testWidgets('a recipe link without an id says it is unavailable', (
      tester,
    ) async {
      await open(tester, 'https://butlery.se/recipe');

      expect(unavailableNotice(), findsOneWidget);
    });

    testWidgets('a link from another user reads the sharer\'s copy', (
      tester,
    ) async {
      await open(
        tester,
        'https://butlery.se/recipe?id=$uuidId&from=$sharerUid',
      );

      verify(
        () => recipes.readSharedRecipe(ownerId: sharerUid, recipeId: uuidId),
      ).called(1);
      verifyNever(() => recipes.read(any()));
      expect(pushed.where((r) => r.name == Routes.recipeDetail), hasLength(1));
    });

    testWidgets('a link from the current user reads their own recipe', (
      tester,
    ) async {
      await open(
        tester,
        'https://butlery.se/recipe?id=$uuidId&from=deepLinkUser0123456789ab',
      );

      verify(() => recipes.read(uuidId)).called(1);
      verifyNever(
        () => recipes.readSharedRecipe(
          ownerId: any(named: 'ownerId'),
          recipeId: any(named: 'recipeId'),
        ),
      );
      expect(pushed.where((r) => r.name == Routes.recipeDetail), hasLength(1));
    });

    testWidgets('a malformed sharer id falls back to the own read', (
      tester,
    ) async {
      await open(
        tester,
        'https://butlery.se/recipe?id=$uuidId&from=bad%2Fowner0123456789',
      );

      verify(() => recipes.read(uuidId)).called(1);
      verifyNever(
        () => recipes.readSharedRecipe(
          ownerId: any(named: 'ownerId'),
          recipeId: any(named: 'recipeId'),
        ),
      );
    });

    testWidgets('a pending link opens from a context above MaterialApp', (
      tester,
    ) async {
      // No navigator is mounted yet, so the link stays pending.
      handler.onLinkWhileRunning('https://butlery.se/recipe?id=$uuidId');
      late BuildContext aboveApp;
      await tester.pumpWidget(
        Builder(
          builder: (context) {
            aboveApp = context;
            return MaterialApp(
              navigatorKey: appNavigatorKey,
              locale: const Locale('sv'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: const Scaffold(body: SizedBox()),
              onGenerateRoute: (settings) {
                pushed.add(settings);
                return MaterialPageRoute<void>(
                  settings: settings,
                  builder: (_) => const SizedBox(),
                );
              },
            );
          },
        ),
      );

      await tester.runAsync(() => handler.processPendingDeepLink(aboveApp));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(pushed.where((r) => r.name == Routes.recipeDetail), hasLength(1));
    });

    testWidgets('a pending link waits while no navigator exists', (
      tester,
    ) async {
      handler.onLinkWhileRunning('https://butlery.se/recipe?id=$uuidId');
      await tester.pumpWidget(const SizedBox());
      final context = tester.element(find.byType(SizedBox));

      await tester.runAsync(() => handler.processPendingDeepLink(context));
      expect(pushed, isEmpty);

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: appNavigatorKey,
          locale: const Locale('sv'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(body: SizedBox()),
          onGenerateRoute: (settings) {
            pushed.add(settings);
            return MaterialPageRoute<void>(
              settings: settings,
              builder: (_) => const SizedBox(),
            );
          },
        ),
      );
      // The app's ready callback calls again with a context above MaterialApp.
      final aboveApp = tester.element(find.byType(MaterialApp));
      await tester.runAsync(() => handler.processPendingDeepLink(aboveApp));
      await tester.pump();

      expect(pushed.where((r) => r.name == Routes.recipeDetail), hasLength(1));
    });
  });

  group('DeepLinkHandler.isValidLinkId', () {
    test('accepts the ids the app mints', () {
      expect(DeepLinkHandler.isValidLinkId('abcdefghij0123456789'), isTrue);
      expect(
        DeepLinkHandler.isValidLinkId('abcdefghijklmnopqrstuvwxyz12'),
        isTrue,
      );
      expect(
        DeepLinkHandler.isValidLinkId('3f2b8c1e-7a4d-4e9b-9c2a-1d5e6f7a8b9c'),
        isTrue,
      );
    });

    test('rejects anything else', () {
      expect(DeepLinkHandler.isValidLinkId(''), isFalse);
      expect(DeepLinkHandler.isValidLinkId('abc'), isFalse);
      expect(DeepLinkHandler.isValidLinkId('a/b' * 8), isFalse);
      expect(DeepLinkHandler.isValidLinkId('a' * 37), isFalse);
      expect(DeepLinkHandler.isValidLinkId('abcdefghij.0123456789'), isFalse);
    });
  });
}
