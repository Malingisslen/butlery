/// "Kopiera länk" in the share sheet tells the user what happened: a copied
/// link, or that nothing could be shared (no link, or the service threw).
/// Sharing the recipe's text stops at the word filter before the share sheet.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/moderation/content_filter_service.dart';
import 'package:butlery/services/share_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/handlers/recipe_management_handler.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

class _MockShareService extends Mock implements ShareService {}

void main() {
  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(RecipeFactory.build());
  });

  late _MockShareService share;
  late Recipe recipe;

  setUp(() async {
    await TestServiceLocator.initialize();
    share = _MockShareService();
    TestServiceLocator.registerMock<ShareService>(share);
    recipe = RecipeFactory.build(id: 'r-link', title: 'Pannkakor');
  });
  tearDown(() async => TestServiceLocator.reset());

  Future<AppLocalizations> runHandler(
    WidgetTester tester,
    Future<void> Function(BuildContext) handler,
  ) async {
    final recipeService = MockUnifiedRecipeService();
    recipeService.setRecipeState(recipes: [recipe], isInitialized: true);
    final vm = RecipeDetailViewModel(
      recipe: recipe,
      recipeService: recipeService,
      analyticsService: MockAnalyticsService(),
      cookingService: MockRecipeCookingService(),
    );
    addTearDown(vm.dispose);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv', 'SE'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.lightTheme,
        home: ChangeNotifierProvider<RecipeDetailViewModel>.value(
          value: vm,
          child: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => handler(context),
                child: const Text('run'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('run'));
    await tester.pumpAndSettle();
    return AppLocalizations.of(tester.element(find.text('run')));
  }

  Future<AppLocalizations> copyLink(WidgetTester tester) =>
      runHandler(tester, RecipeManagementHandler.copyRecipeLink);

  testWidgets('a copied link says the link was copied', (tester) async {
    when(() => share.copyRecipeLink(any())).thenAnswer((_) async => true);

    final l10n = await copyLink(tester);

    verify(() => share.copyRecipeLink(any(that: isA<Recipe>()))).called(1);
    expect(find.textContaining(l10n.recipeLinkCopied), findsOneWidget);
    expect(find.textContaining(l10n.recipeCouldNotShare), findsNothing);
  });

  testWidgets('no link to copy says the recipe could not be shared', (
    tester,
  ) async {
    when(() => share.copyRecipeLink(any())).thenAnswer((_) async => false);

    final l10n = await copyLink(tester);

    expect(find.textContaining(l10n.recipeCouldNotShare), findsOneWidget);
    expect(find.textContaining(l10n.recipeLinkCopied), findsNothing);
  });

  testWidgets('a failing share service says the recipe could not be shared', (
    tester,
  ) async {
    when(() => share.copyRecipeLink(any())).thenThrow(StateError('boom'));

    final l10n = await copyLink(tester);

    expect(find.textContaining(l10n.recipeCouldNotShare), findsOneWidget);
    expect(find.textContaining(l10n.recipeLinkCopied), findsNothing);
  });

  group('sharing the recipe text (FO-14)', () {
    setUp(() {
      TestServiceLocator.registerSingleton<ContentFilterService>(
        ContentFilterService(),
      );
      when(() => share.shareRecipe(any())).thenAnswer((_) async {});
    });

    testWidgets('a clean recipe reaches the share service', (tester) async {
      final l10n = await runHandler(
        tester,
        RecipeManagementHandler.shareRecipe,
      );

      verify(() => share.shareRecipe(recipe)).called(1);
      expect(find.textContaining(l10n.contentFilterWarning), findsNothing);
    });

    testWidgets('"as text" is passed on to the service without the link', (
      tester,
    ) async {
      when(
        () => share.shareRecipe(any(), withLink: any(named: 'withLink')),
      ).thenAnswer((_) async {});

      await runHandler(
        tester,
        (context) =>
            RecipeManagementHandler.shareRecipe(context, withLink: false),
      );

      verify(() => share.shareRecipe(recipe, withLink: false)).called(1);
    });

    testWidgets('a grossly rude recipe never reaches the share service', (
      tester,
    ) async {
      recipe = RecipeFactory.build(id: 'r-rude', title: 'fuck');

      final l10n = await runHandler(
        tester,
        RecipeManagementHandler.shareRecipe,
      );

      verifyNever(() => share.shareRecipe(any()));
      expect(find.textContaining(l10n.contentFilterWarning), findsOneWidget);
      expect(find.textContaining(l10n.recipeShared), findsNothing);
    });
  });
}
