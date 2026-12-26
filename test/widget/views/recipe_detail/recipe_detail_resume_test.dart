/// LA-08 and LA-10: the resume row and the empty-steps footer on the recipe
/// page.
library;

import 'package:shared_preferences/shared_preferences.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/services/cooking/cooking_step_memory.dart';
import 'package:butlery/views/recipe_detail/recipe_action_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/models/recipe/batch_size.dart';
import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/recipe_detail_view.dart';
import 'package:butlery/widgets/common/input/batch_stepper.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/mocks/widget_mocks.dart';
import '../../../views/helpers/view_test_helpers.dart';
import '../../menu/adapt/adapt_harness.dart';

class _FakeCookSnapService extends Fake implements CookSnapService {
  int watchCount = 0;

  /// Streams handed out in order; once used up, an empty gallery.
  final List<Stream<List<CookSnap>>> queued = [];

  @override
  Stream<List<CookSnap>> watchCookSnaps(String recipeId, {int limit = 20}) {
    watchCount++;
    return queued.isEmpty
        ? Stream.value(const <CookSnap>[])
        : queued.removeAt(0);
  }
}

class _MockFlags extends Mock implements FeatureFlagService {}

const _me = 'test-user-123';
const _other = 'friend-user-456';

void main() {
  late MockUnifiedRecipeService recipeService;
  late MockUserService userService;
  late _FakeCookSnapService cookSnaps;
  late MockPersonalRecipeOperations personal;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(RecipeFactory.build(id: 'fallback'));
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
    recipeService = MockUnifiedRecipeService();
    personal = MockPersonalRecipeOperations();
    when(
      () => personal.addUnifiedRecipe(any()),
    ).thenAnswer((_) async => RecipeOperationResult.success());
    when(
      () => recipeService.fetchFriendRecipe(
        ownerId: any(named: 'ownerId'),
        recipeId: any(named: 'recipeId'),
      ),
    ).thenAnswer((_) async => null);
    TestServiceLocator.registerMock<RecipeCookingService>(
      MockFactory.createRecipeCookingService(),
    );
    userService = MockUserService();
    when(
      () => userService.allergenPreferences,
    ).thenReturn(UserAllergenPreferences.defaults);
    when(() => userService.addListener(any())).thenReturn(null);
    when(() => userService.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<UserService>(userService);
    final socialVm = MockSocialRecipeViewModel();
    when(() => socialVm.initialize()).thenAnswer((_) async {});
    when(() => socialVm.refreshComments(any())).thenAnswer((_) async {});
    when(() => socialVm.topLevelComments).thenReturn(const <RecipeComment>[]);
    TestServiceLocator.registerMock<SocialRecipeViewModel>(socialVm);
    final offline = MockOfflineService();
    when(() => offline.isOnline).thenReturn(true);
    when(() => offline.addListener(any())).thenReturn(null);
    when(() => offline.removeListener(any())).thenReturn(null);
    TestServiceLocator.registerMock<OfflineService>(offline);
    cookSnaps = _FakeCookSnapService();
    TestServiceLocator.registerMock<CookSnapService>(cookSnaps);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  String? pushedRoute;
  Object? pushedArgs;

  Future<void> pump(
    WidgetTester tester,
    Recipe recipe, {
    Size size = const Size(420, 900),
    List<EntryVariant>? weekVariants,
    bool publicCopy = false,
    bool householdRecipe = false,
  }) async {
    pushedRoute = null;
    recipeService.setRecipeState(
      recipes: [recipe],
      isInitialized: true,
      personalOperations: personal,
    );
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipeService);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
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
        home: RecipeDetailView(
          recipe: recipe,
          weekVariants: weekVariants,
          publicCopy: publicCopy,
          householdRecipe: householdRecipe,
        ),
        onGenerateRoute: (settings) {
          pushedRoute = settings.name;
          pushedArgs = settings.arguments;
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const SizedBox(),
          );
        },
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  const resumeKey = ValueKey('test-recipe-detail-resume');
  final steps = ['Hacka', 'Stek', 'Koka', 'Smaka av'];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CookingStepMemory.reset();
  });

  tearDown(CookingStepMemory.reset);

  Recipe own({List<String>? instructions}) => RecipeFactory.build(
    id: 'r-resume',
    title: 'Krämig svamppasta',
    createdBy: _me,
    imageUrls: [],
    instructions: instructions ?? steps,
  );

  testWidgets('LA-08: a remembered step shows the row and Fortsätt laga opens '
      'cooking mode', (tester) async {
    CookingStepMemory.remember('r-resume', 2);
    await pump(tester, own());

    expect(find.text('Du var på steg 3 av 4'), findsOneWidget);
    await tester.tap(find.byKey(resumeKey));
    await tester.pump();
    expect(pushedRoute, Routes.cookingMode);
    expect((pushedArgs! as Map)['recipe'], isA<Recipe>());
  });

  testWidgets('cooking mode opened from a week dish gets the dish\'s swaps', (
    tester,
  ) async {
    const variants = [
      EntryVariant(
        kind: EntryVariantKind.swap,
        ingredientIndex: 0,
        lineHash: '0123456789abcdef',
        chosen: '2 dl havredryck',
      ),
    ];
    CookingStepMemory.remember('r-resume', 2);
    await pump(tester, own(), weekVariants: variants);

    await tester.tap(find.byKey(resumeKey));
    await tester.pump();

    expect(pushedRoute, Routes.cookingMode);
    expect((pushedArgs! as Map)['weekVariants'], variants);
  });

  group('"Anpassa receptet" outside a week', () {
    void flag({required bool on}) {
      final flags = _MockFlags();
      when(() => flags.isEnabled(any())).thenReturn(on);
      TestServiceLocator.registerMock<FeatureFlagService>(flags);
      TestServiceLocator.registerMock<DishAdaptations>(FakeAdaptations());
      TestServiceLocator.registerMock<OwnProfileReader>(userService);
    }

    Future<void> openMenu(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('test-recipe-detail-more')));
      await tester.pumpAndSettle();
    }

    const entry = ValueKey('test-recipe-detail-adapt');

    testWidgets('cooks with the swap, and the page is as written after', (
      tester,
    ) async {
      flag(on: true);
      await pump(tester, dish(createdBy: _me), size: const Size(420, 2400));
      await openMenu(tester);
      await tester.tap(find.byKey(entry));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('adapt-use-mjölk')));
      await tester.pumpAndSettle();

      expect(pushedRoute, Routes.cookingMode);
      final cooked = (pushedArgs! as Map)['weekVariants'] as List<EntryVariant>;
      expect(cooked.single.chosen, '2 dl havregrädde');

      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      expect(find.textContaining('vispgrädde'), findsWidgets);
      expect(find.textContaining('havregrädde'), findsNothing);
    });

    for (final (from, publicCopy, household) in [
      ('their profile', true, false),
      ('the household week', false, true),
    ]) {
      testWidgets('a version saved from $from leaves their photo behind', (
        tester,
      ) async {
        flag(on: true);
        final theirs = dish(
          createdBy: _other,
        ).copyWith(imageUrls: const ['https://x/friend/p.jpg']);
        await pump(
          tester,
          theirs,
          size: const Size(420, 2400),
          publicCopy: publicCopy,
          householdRecipe: household,
        );
        await openMenu(tester);
        await tester.tap(find.byKey(entry));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Spara som eget recept'));
        await tester.pumpAndSettle();

        final copy =
            verify(
                  () => personal.addUnifiedRecipe(captureAny()),
                ).captured.single
                as Recipe;
        expect(copy.imageUrls, isEmpty);
        expect(
          copy.core.origin?.copiedFromRecipeId,
          publicCopy ? theirs.id : isNull,
        );
      });
    }

    testWidgets('is not in the menu with the flag off', (tester) async {
      flag(on: false);
      await pump(tester, dish(createdBy: _me), size: const Size(420, 2400));
      await openMenu(tester);

      expect(find.text('Redigera'), findsOneWidget);
      expect(find.byKey(entry), findsNothing);
    });
  });

  testWidgets('R-87: cooking mode opens at the batches chosen on the page', (
    tester,
  ) async {
    CookingStepMemory.remember('r-resume', 2);
    await pump(
      tester,
      own().copyWith(
        portions: null,
        yieldText: '20 bullar',
        ingredients: ['2 dl mjölk'],
      ),
      size: const Size(420, 2400),
    );

    await tester.ensureVisible(find.byKey(BatchStepper.moreKey));
    await tester.tap(find.byKey(BatchStepper.moreKey));
    await tester.pump();
    expect(find.text('40 bullar'), findsOneWidget);
    expect(
      find.textContaining('4 dl', findRichText: true),
      findsWidgets,
    );

    await tester.ensureVisible(find.byKey(resumeKey));
    await tester.tap(find.byKey(resumeKey));
    await tester.pump();
    expect((pushedArgs! as Map)['batch'], BatchSize.two);
  });

  testWidgets('LA-08: a step saved on the device before the app closed is '
      'offered', (tester) async {
    SharedPreferences.setMockInitialValues({
      CookingStepMemory.prefsKey: '{"r-resume":1}',
    });
    CookingStepMemory.reset();
    await pump(tester, own());

    expect(find.text('Du var på steg 2 av 4'), findsOneWidget);
  });

  testWidgets('LA-08: no remembered step, no row', (tester) async {
    await pump(tester, own());

    expect(find.byKey(resumeKey), findsNothing);
    expect(find.textContaining('Du var på steg'), findsNothing);
  });

  testWidgets('LA-08: a remembered step beyond the recipe is not offered', (
    tester,
  ) async {
    CookingStepMemory.remember('r-resume', 9);
    await pump(tester, own());

    expect(find.byKey(resumeKey), findsNothing);
  });

  testWidgets('LA-08: the last step is offered, one past it is not', (
    tester,
  ) async {
    CookingStepMemory.remember('r-resume', 3);
    await pump(tester, own());
    expect(find.text('Du var på steg 4 av 4'), findsOneWidget);

    CookingStepMemory.remember('r-resume', 4);
    await pump(tester, own());
    expect(find.byKey(resumeKey), findsNothing);
  });

  testWidgets('LA-08: another recipe\'s step is not offered here', (
    tester,
  ) async {
    CookingStepMemory.remember('somebody-else', 2);
    await pump(tester, own());

    expect(find.byKey(resumeKey), findsNothing);
  });

  testWidgets('LA-10: someone else\'s recipe without steps saves a copy from '
      'the footer', (tester) async {
    final recipe = RecipeFactory.build(
      id: 'r-others',
      title: 'Krämig svamppasta',
      createdBy: _other,
      imageUrls: [],
      instructions: const [],
    );
    await pump(tester, recipe);

    expect(find.text('Börja laga'), findsNothing);
    expect(find.text('Skriv stegen'), findsNothing);
    await tester.tap(find.byKey(RecipeActionBar.saveCopyKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final copy =
        verify(() => personal.addUnifiedRecipe(captureAny())).captured.single
            as Recipe;
    expect(copy.instructions, isEmpty);
    expect(pushedRoute, isNot(Routes.manualEntry));
  });

  testWidgets('LA-10: own recipe without steps writes the steps in the form', (
    tester,
  ) async {
    await pump(tester, own(instructions: const []));

    expect(find.byKey(RecipeActionBar.saveCopyKey), findsNothing);
    await tester.tap(find.text('Skriv stegen'));
    await tester.pump();
    expect(pushedRoute, Routes.editRecipe);
  });
}
