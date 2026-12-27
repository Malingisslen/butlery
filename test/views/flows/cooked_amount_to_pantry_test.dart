/// The pantry sheet after a cook takes what was actually cooked (BUT-2693):
/// the amount chosen on the recipe page, or the one changed to in cooking
/// mode. The real recipe page and the real cooking mode run here, because the
/// fault lay in what the one hands the other.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/views/recipe_detail/handlers/cooked_finish_flow.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/batch_size.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/services/cooking/cooking_step_memory.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/voice/tts_service.dart';
import 'package:butlery/services/voice/voice_capture_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/cooking_mode_view.dart';
import 'package:butlery/views/recipe_detail_view.dart';
import 'package:butlery/widgets/common/input/batch_stepper.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../infrastructure/mocks/widget_mocks.dart';
import '../helpers/view_test_helpers.dart';

class _FakeCookSnapService extends Fake implements CookSnapService {
  @override
  Stream<List<CookSnap>> watchCookSnaps(String recipeId, {int limit = 20}) =>
      Stream.value(const <CookSnap>[]);
}

class _MockPantryService extends Mock implements PantryService {}

class _FakeEffects extends Fake implements CookingSessionEffects {
  @override
  void lockLandscape() {}
  @override
  void releaseOrientation() {}
  @override
  void keepScreenAwake({required bool on}) {}
  @override
  void edgeToEdge() {}
}

class _FakeTts extends Fake implements TtsService {
  @override
  bool get isAvailable => false;
  @override
  bool get isSpeaking => false;
  @override
  Future<void> init() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
}

class _FakeCapture extends Fake implements VoiceCaptureService {
  @override
  bool get isRecording => false;
  @override
  Future<void> cancelRecording() async {}
}

class _FakeSubstitutions extends Fake
    implements SubstitutionSuggestionService {}

const _userId = 'test-user-123';

Recipe _recipe({int? portions, String? yieldText}) => Recipe(
  core: RecipeCore(
    id: 'bullar',
    title: 'Kanelbullar',
    description: '',
    ingredients: ['2 dl mjöl'],
    structuredIngredients: [
      RecipeIngredient(amount: 2, unit: 'dl', name: 'mjöl', raw: '2 dl mjöl'),
    ],
    instructions: ['Baka.'],
    mealType: 'Bakning',
    portions: portions,
    yieldText: yieldText,
    createdBy: _userId,
  ),
  type: RecipeType.personal,
);

final _flour = PantryItem(
  id: 'a',
  ingredientName: 'Mjöl',
  quantity: 20,
  unit: 'dl',
  location: PantryLocation.pantry,
  addedAt: DateTime.utc(2026, 1, 1),
);

final _oatFlour = PantryItem(
  id: 'b',
  ingredientName: 'Havremjöl',
  quantity: 20,
  unit: 'dl',
  location: PantryLocation.pantry,
  addedAt: DateTime.utc(2026, 1, 1),
);

void main() {
  final sv = AppLocalizationsSv();
  late StepTimerService timers;
  late MockUnifiedRecipeService recipes;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(RecipeFactory.build(id: 'fallback'));
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
    CookingStepMemory.reset();

    recipes = MockUnifiedRecipeService();
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);

    final cooking = MockRecipeCookingService();
    when(
      () => cooking.markAsCooked(
        any(),
        attendeeMemberIds: any(named: 'attendeeMemberIds'),
        previousLastCookedAt: any(named: 'previousLastCookedAt'),
      ),
    ).thenAnswer((_) async => cookUndoTokenForTest());
    TestServiceLocator.registerMock<RecipeCookingService>(cooking);

    final users = MockUserService();
    when(
      () => users.allergenPreferences,
    ).thenReturn(UserAllergenPreferences.defaults);
    when(() => users.addListener(any())).thenReturn(null);
    when(() => users.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<UserService>(users);

    final social = MockSocialRecipeViewModel();
    when(() => social.initialize()).thenAnswer((_) async {});
    when(() => social.refreshComments(any())).thenAnswer((_) async {});
    when(() => social.topLevelComments).thenReturn(const <RecipeComment>[]);
    TestServiceLocator.registerMock<SocialRecipeViewModel>(social);

    final offline = MockOfflineService();
    when(() => offline.isOnline).thenReturn(true);
    when(() => offline.addListener(any())).thenReturn(null);
    when(() => offline.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<OfflineService>(offline);
    TestServiceLocator.registerMock<CookSnapService>(_FakeCookSnapService());

    final analytics = MockAnalyticsService();
    when(
      () => analytics.logRecipeCooked(
        recipeId: any(named: 'recipeId'),
        mealType: any(named: 'mealType'),
        isFirstTime: any(named: 'isFirstTime'),
      ),
    ).thenAnswer((_) async {});
    TestServiceLocator.registerMock<AnalyticsService>(analytics);

    final pantry = _MockPantryService();
    when(
      () => pantry.getAll(any()),
    ).thenAnswer((_) async => [_flour, _oatFlour]);
    TestServiceLocator.registerMock<PantryService>(pantry);

    TestServiceLocator.registerMock<TtsService>(_FakeTts());
    TestServiceLocator.registerMock<VoiceCaptureService>(_FakeCapture());
    timers = StepTimerService();
    TestServiceLocator.registerMock<StepTimerService>(timers);
    TestServiceLocator.registerMock<SubstitutionSuggestionService>(
      _FakeSubstitutions(),
    );
  });

  tearDown(() async {
    timers.dispose();
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  Route<dynamic>? routes(RouteSettings settings) {
    if (settings.name != Routes.cookingMode) return null;
    final args = settings.arguments! as Map<String, dynamic>;
    return MaterialPageRoute<Object?>(
      settings: settings,
      builder: (_) => CookingModeView(
        recipe: args['recipe'] as Recipe,
        batch: args['batch'] as BatchSize? ?? BatchSize.one,
        weekVariants: args['weekVariants'] as List<EntryVariant>? ?? const [],
        presentServings: args['presentServings'] as int?,
        chosenPortions: args['chosenPortions'] as int?,
        effects: _FakeEffects(),
      ),
    );
  }

  Future<void> open(
    WidgetTester tester,
    Recipe recipe, {
    int? presentServings,
    int? cookedPortions,
  }) async {
    recipes.setRecipeState(recipes: [recipe], isInitialized: true);
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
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
        onGenerateRoute: routes,
        home: RecipeDetailView(
          recipe: recipe,
          presentServings: presentServings,
          cookedPortions: cookedPortions,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> press(WidgetTester tester, Finder finder) async {
    // To the middle: the page's bars cover its top and bottom.
    await Scrollable.maybeOf(tester.element(finder))?.position.ensureVisible(
      tester.renderObject(finder),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> startCooking(WidgetTester tester) => press(
    tester,
    find.byKey(const ValueKey('test-recipe-detail-start-cooking')),
  );

  Future<void> skipDetails(WidgetTester tester) async {
    expect(find.text(sv.cookDetailsTitle), findsOneWidget);
    await tester.tap(find.text(sv.cookDetailsSkip));
    await tester.pumpAndSettle();
    expect(find.text(sv.cookedPantryTitle), findsOneWidget);
  }

  Finder amount(num n) => find.textContaining(RegExp('^$n\\s+dl\$'));

  testWidgets('"Lagat idag" takes the batches chosen on the recipe page', (
    tester,
  ) async {
    await open(tester, _recipe(yieldText: '20 bullar'));
    await press(tester, find.byKey(BatchStepper.moreKey));
    await press(
      tester,
      find.byKey(const ValueKey('test-recipe-detail-mark-cooked')),
    );
    await skipDetails(tester);

    expect(amount(4), findsOneWidget);
    expect(find.textContaining('för 40 bullar'), findsOneWidget);
  });

  testWidgets('"Lagat idag" takes the portions chosen on the recipe page', (
    tester,
  ) async {
    await open(tester, _recipe(portions: 2));
    await press(tester, find.bySemanticsLabel(sv.portionIncrease));
    await press(
      tester,
      find.byKey(const ValueKey('test-recipe-detail-mark-cooked')),
    );
    await skipDetails(tester);

    expect(amount(3), findsOneWidget);
    expect(find.textContaining('för 3 portioner'), findsOneWidget);
  });

  testWidgets('a planned meal nobody changed is cooked for who is eating', (
    tester,
  ) async {
    await open(tester, _recipe(portions: 2), presentServings: 4);
    await startCooking(tester);
    await press(tester, find.text(sv.cookingDone));
    await skipDetails(tester);

    expect(amount(4), findsOneWidget);
    expect(find.textContaining('för 4 portioner'), findsOneWidget);
  });

  group('a dish cooked for two evenings (BUT-2540)', () {
    testWidgets('"Lagat idag" takes the food for both', (tester) async {
      await open(
        tester,
        _recipe(portions: 2),
        presentServings: 2,
        cookedPortions: 5,
      );
      await press(
        tester,
        find.byKey(const ValueKey('test-recipe-detail-mark-cooked')),
      );
      await skipDetails(tester);

      expect(amount(5), findsOneWidget);
      expect(find.textContaining('för 5 portioner'), findsOneWidget);
    });

    testWidgets('cooking mode from the page opens at both, not at those '
        'eating the first evening', (tester) async {
      await open(
        tester,
        _recipe(portions: 2),
        presentServings: 2,
        cookedPortions: 5,
      );
      await startCooking(tester);
      await press(tester, find.text(sv.cookingDone));
      await skipDetails(tester);

      expect(amount(5), findsOneWidget);
    });
  });

  testWidgets('Klart takes the batches chosen on the recipe page', (
    tester,
  ) async {
    await open(tester, _recipe());
    await press(tester, find.byKey(BatchStepper.moreKey));
    await startCooking(tester);
    await press(tester, find.text(sv.cookingDone));
    await skipDetails(tester);

    expect(amount(4), findsOneWidget);
    expect(find.textContaining('för 2 satser'), findsOneWidget);
  });

  testWidgets('Klart takes the portions chosen on the recipe page', (
    tester,
  ) async {
    await open(tester, _recipe(portions: 2));
    await press(tester, find.bySemanticsLabel(sv.portionIncrease));
    await startCooking(tester);
    await press(tester, find.text(sv.cookingDone));
    await skipDetails(tester);

    expect(amount(3), findsOneWidget);
    expect(find.textContaining('för 3 portioner'), findsOneWidget);
  });

  testWidgets('Klart takes the batches changed to in cooking mode', (
    tester,
  ) async {
    await open(tester, _recipe());
    await startCooking(tester);
    await press(tester, find.byKey(BatchStepper.fewerKey));
    await press(tester, find.text(sv.cookingDone));
    await skipDetails(tester);

    expect(amount(1), findsOneWidget);
    expect(find.textContaining('för ½ sats'), findsOneWidget);
  });

  testWidgets('Klart takes the portions changed to in cooking mode', (
    tester,
  ) async {
    await open(tester, _recipe(portions: 2));
    await startCooking(tester);
    await press(tester, find.bySemanticsLabel(sv.portionIncrease));
    await press(tester, find.text(sv.cookingDone));
    await skipDetails(tester);

    expect(amount(3), findsOneWidget);
    expect(find.textContaining('för 3 portioner'), findsOneWidget);
  });

  testWidgets('Klart from a week dish outside the recipe page takes the '
      'swapped food, for both evenings, from the pantry', (tester) async {
    final recipe = _recipe(portions: 2);
    recipes.setRecipeState(recipes: [recipe], isInitialized: true);
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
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
        onGenerateRoute: routes,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => CookedFinishFlow.cook(
                context,
                recipe,
                portions: 4,
                variants: [
                  EntryVariant(
                    kind: EntryVariantKind.swap,
                    ingredientIndex: 0,
                    lineHash: LineChoices.hashOf('2 dl mjöl'),
                    chosen: '2 dl havremjöl',
                  ),
                ],
              ),
              child: const Text('cook'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('cook'));
    await tester.pumpAndSettle();
    await press(tester, find.text(sv.cookingDone));
    await skipDetails(tester);

    expect(
      find.textContaining(RegExp('havremjöl', caseSensitive: false)),
      findsOneWidget,
    );
    expect(find.textContaining(RegExp('^Mjöl')), findsNothing);
    expect(amount(4), findsOneWidget);
  });
}
