// Receptsidan skiva 4, PR 1b: the red suggestion row sits under an ingredient
// of the owner's own recipe, and a tap writes the swapped line (amount kept)
// to that ingredient's index.

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/cooking/substitution_safety_filter.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/recipe/ingredient_substitution_sheet.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_content.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../views/helpers/view_test_helpers.dart';

class _MockFilter extends Mock implements SubstitutionSafetyFilter {}

class _MockSuggestions extends Mock implements SubstitutionSuggestionService {}

const _oat = IngredientSubstitution(name: 'havregrädde', ratio: 1);

late MockUnifiedRecipeService _service;

Future<void> _pump(
  WidgetTester tester, {
  required Recipe recipe,
  Set<String>? allergens = const {'mjölk'},
  bool writeSucceeds = true,
  String userId = 'test_user',
}) async {
  tester.view.physicalSize = const Size(420, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  _service = MockUnifiedRecipeService()
    ..setRecipeState(recipes: [recipe], isInitialized: true);
  when(
    () => _service.updateIngredient(any(), any(), any()),
  ).thenAnswer((_) async => writeSucceeds);
  TestServiceLocator.registerMock<UnifiedRecipeService>(_service);
  // RecipeFactory's recipes are created by 'test_user'.
  TestServiceLocator.registerMock<PermissionService>(
    MockFactory.createPermissionService(currentUserId: userId),
  );
  final cooking = MockFactory.createRecipeCookingService();
  TestServiceLocator.registerMock<RecipeCookingService>(cooking);

  final filter = _MockFilter();
  when(
    () => filter.containedKeys(
      ingredientName: any(named: 'ingredientName'),
      allergenKeys: any(named: 'allergenKeys'),
    ),
  ).thenAnswer(
    (_) async =>
        const IngredientAllergenContains({'mjölk'}, lineIdentified: true),
  );
  when(
    () => filter.safeFor(
      candidates: any(named: 'candidates'),
      allergenKeys: any(named: 'allergenKeys'),
    ),
  ).thenAnswer((_) async => const [_oat]);
  final suggestions = _MockSuggestions();
  when(() => suggestions.suggestFor(any())).thenAnswer((_) async => [_oat]);
  TestServiceLocator.registerMock<SubstitutionSafetyFilter>(filter);
  TestServiceLocator.registerMock<SubstitutionSuggestionService>(suggestions);

  final viewModel = RecipeDetailViewModel(
    recipe: recipe,
    recipeService: _service,
    cookingService: cooking,
  );
  addTearDown(viewModel.dispose);

  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      locale: const Locale('sv', 'SE'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(
        body: SingleChildScrollView(
          child: RecipeDetailContent(
            viewModel: viewModel,
            scaledIngredients: recipe.ingredients,
            currentPortions: 4,
            onPortionChanged: (_, _) {},
            userAllergenPrefs: allergens,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  Recipe own() => RecipeFactory.build(
    id: 'swap-1',
    ingredients: ['500 g köttfärs', '2 dl grädde'],
  );

  testWidgets('an own recipe shows the red row under each ingredient', (
    tester,
  ) async {
    final recipe = own();
    expect(recipe.isPersonal, isTrue);
    await _pump(tester, recipe: recipe);

    expect(find.textContaining('Innehåller mjölk. Byt till'), findsNWidgets(2));
  });

  testWidgets('a tap writes the swapped line at that ingredient index', (
    tester,
  ) async {
    await _pump(tester, recipe: own());

    await tester.tap(find.textContaining('Byt till').last);
    await tester.pumpAndSettle();

    verify(
      () => _service.updateIngredient('swap-1', 1, '2 dl havregrädde'),
    ).called(1);
  });

  testWidgets(
    'under a heading the swap still writes the flat ingredient index',
    (
      tester,
    ) async {
      final base = own();
      final sectioned = base.copyWith(
        structuredIngredients: const [
          RecipeIngredient(
            amount: 500,
            unit: 'g',
            name: 'köttfärs',
            raw: '500 g köttfärs',
            section: 'Sås',
          ),
          RecipeIngredient(
            amount: 2,
            unit: 'dl',
            name: 'grädde',
            raw: '2 dl grädde',
            section: 'Sås',
          ),
        ],
      );
      await _pump(tester, recipe: sectioned);
      expect(
        find.textContaining(RegExp('sås', caseSensitive: false)),
        findsOneWidget,
      );

      await tester.tap(find.textContaining('Byt till').first);
      await tester.pumpAndSettle();

      verify(
        () => _service.updateIngredient('swap-1', 0, '500 g havregrädde'),
      ).called(1);
    },
  );

  testWidgets('the confirmation offers Ångra, which restores the line', (
    tester,
  ) async {
    await _pump(tester, recipe: own());
    when(
      () => _service.restoreIngredient(any(), any(), any(), any()),
    ).thenAnswer((_) async => true);
    await tester.tap(find.textContaining('Byt till').last);
    await tester.pumpAndSettle();
    // The mock does not write, so put the saved line where Ångra reads it.
    _service.applyRecipeWriteToState(
      own().copyWith(ingredients: ['500 g köttfärs', '2 dl havregrädde']),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    verify(
      () => _service.restoreIngredient('swap-1', 1, '2 dl grädde', any()),
    ).called(1);
  });

  testWidgets('an Ångra that cannot restore says so', (tester) async {
    await _pump(tester, recipe: own());
    when(
      () => _service.restoreIngredient(any(), any(), any(), any()),
    ).thenAnswer((_) async => false);
    await tester.tap(find.textContaining('Byt till').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Bytet kunde inte ångras'),
      findsOneWidget,
    );
  });

  testWidgets('a line a swap would garble gets no row', (tester) async {
    await _pump(
      tester,
      recipe: RecipeFactory.build(
        id: 'swap-3',
        ingredients: ['saften av 1 citron', '2 dl grädde'],
      ),
    );

    expect(find.textContaining('Byt till'), findsOneWidget);
  });

  testWidgets('a write that throws tells the user', (tester) async {
    await _pump(tester, recipe: own());
    when(
      () => _service.updateIngredient(any(), any(), any()),
    ).thenAnswer((_) async => throw Exception('unavailable'));

    await tester.tap(find.textContaining('Byt till').first);
    await tester.pumpAndSettle();

    expect(find.text('Ingrediensen gick inte att byta'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('another person\'s recipe offers no swap', (tester) async {
    final shared = RecipeFactory.buildShared(id: 'swap-2');
    expect(shared.isPersonal, isFalse);
    await _pump(tester, recipe: shared);

    expect(find.textContaining('Byt till'), findsNothing);
  });

  testWidgets('a recipe another account created offers no swap', (
    tester,
  ) async {
    await _pump(tester, recipe: own(), userId: 'someone-else');

    expect(find.textContaining('Byt till'), findsNothing);
  });

  testWidgets('no tracked allergens, no row', (tester) async {
    await _pump(tester, recipe: own(), allergens: const {});
    expect(find.textContaining('Byt till'), findsNothing);
  });

  testWidgets('allergen preferences not loaded, no row and no crash', (
    tester,
  ) async {
    await _pump(tester, recipe: own(), allergens: null);
    expect(find.textContaining('Byt till'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a refused write tells the user and keeps the row', (
    tester,
  ) async {
    await _pump(tester, recipe: own(), writeSucceeds: false);

    await tester.tap(find.textContaining('Byt till').first);
    await tester.pumpAndSettle();

    expect(find.text('Ingrediensen gick inte att byta'), findsWidgets);
    expect(find.textContaining('Byt till'), findsNWidgets(2));
  });

  group('changing an ingredient is a long-press on its row', () {
    final sheet = find.byType(IngredientSubstitutionSheet);

    testWidgets('long-press opens the substitution sheet, a tap only ticks', (
      tester,
    ) async {
      // No allergen rows, so a swap icon here would be the removed
      // per-row glyph.
      await _pump(tester, recipe: own(), allergens: const {});
      expect(find.byIcon(ButleryIcons.swapHorizontal), findsNothing);

      await tester.tap(find.textContaining('köttfärs'));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);

      await tester.longPress(find.textContaining('köttfärs'));
      await tester.pumpAndSettle();
      expect(sheet, findsOneWidget);
    });

    testWidgets('screen readers reach the same flow as a custom action', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, recipe: own());

      final row = tester.getSemantics(
        find.bySemanticsLabel(RegExp('^Bocka av')).first,
      );
      final actions = row.getSemanticsData().customSemanticsActionIds;
      expect(actions, isNotNull);
      expect(
        actions!.map(CustomSemanticsAction.getAction).map((a) => a?.label),
        contains('Visa substitut'),
      );
      handle.dispose();
    });
  });
}
