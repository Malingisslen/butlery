// BUT-2483 D4: the recipe page reads "fritt med val". Opened from a week it
// reads only the choices stored on that dish, so "Använd smör" there brings
// "innehåller" back; opened anywhere else it reads the recipe's own choice
// lines for what the person tracks.

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/router/recipe_detail_route_args.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_comment.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cook_snap_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/viewmodels/social_recipe_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_content.dart';
import 'package:butlery/views/recipe_detail_view.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';
import 'package:butlery/widgets/menu/calendar/week_dish_link.dart';
import 'package:butlery/widgets/menu/calendar/week_recipe_route.dart';
import 'package:butlery/widgets/recipe/recipe_about_section.dart';
import 'package:butlery/widgets/recipe/recipe_allergen_row.dart';
import 'package:butlery/widgets/tagging/tag_status_badge.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/fakes/fake_week_view_model.dart';
import '../../../infrastructure/mocks/fake_swap_reader.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/mocks/widget_mocks.dart';
import '../../../unit/services/menu/entry_choice_fixtures.dart';
import '../../../views/helpers/view_test_helpers.dart';

class _FakeCookSnapService extends Fake implements CookSnapService {
  @override
  Stream<List<CookSnap>> watchCookSnaps(String recipeId, {int limit = 20}) =>
      Stream.value(const <CookSnap>[]);
}

const _milkLine = '2 dl mjölk eller havredryck';
const _milk = {'mjölk'};

/// Line 0 offers milk or oat drink; the name hint on that row would say
/// "innehåller mjölk", which a choice must silence.
Recipe _milkOrOat() {
  final base = RecipeFactory.build(
    id: 'pannkaka',
    ingredients: const [_milkLine, '3 dl vetemjöl'],
    instructions: const ['Vispa.'],
  );
  return base.copyWith(
    tagResult: TagResult(
      tags: const {},
      allergenStatus: const {'mjölk': TriState.contains},
      dietaryStatus: const {},
      coverage: 1.0,
      generatedAt: DateTime(2026, 12, 9),
      generatorVersion: kTagGeneratorVersion,
      lineChoices: LineChoices(
        lines: [
          ChoosableLine(
            index: 0,
            hash: LineChoices.hashOf(_milkLine),
            alternatives: const [
              LineAlternative(
                name: 'mjölk',
                allergens: {'mjölk'},
                diets: {},
                known: true,
              ),
              LineAlternative(
                name: 'havredryck',
                allergens: {},
                diets: {},
                known: true,
              ),
            ],
          ),
        ],
        freeAllergens: const {'mjölk'},
        freeDiets: const {},
      ),
    ),
  );
}

EntryVariant _chose(Recipe r, String chosen) => EntryVariant(
  ingredientIndex: 0,
  lineHash: LineChoices.hashOf(r.core.ingredients[0]),
  chosen: chosen,
  reasonKey: 'mjölk',
  auto: true,
);

Widget _localized(Widget home) => MaterialApp(
  theme: AppTheme.lightTheme,
  locale: const Locale('sv', 'SE'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  home: home,
);

Widget _app(Widget child) =>
    _localized(Scaffold(body: SingleChildScrollView(child: child)));

/// The recipe page the router builds for [settings].
Widget _page(RouteSettings settings) => RecipeDetailView.fromRouteArgs(
  decodeRecipeDetailRouteArgs(settings.arguments),
);

/// The dish [recipe] on Monday's middag, with [variants] chosen.
WeeklyMenuPlanEntry _dish(Recipe recipe, List<EntryVariant> variants) =>
    WeeklyMenuPlanEntry(
      id: 'dish-1',
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: recipe.id,
      recipeTitle: recipe.title,
      variants: variants,
    );

/// The services the recipe page reads, the person tracking [tracked].
void _registerPage(Recipe recipe, {Set<String> tracked = _milk}) {
  final service = MockUnifiedRecipeService();
  service.setRecipeState(recipes: [recipe], isInitialized: true);
  TestServiceLocator.registerMock<UnifiedRecipeService>(service);
  TestServiceLocator.registerMock<RecipeCookingService>(
    MockFactory.createRecipeCookingService(),
  );
  final userService = MockUserService();
  when(() => userService.allergenPreferences).thenReturn(
    UserAllergenPreferences(
      trackedAllergens: tracked,
      trackedDietary: const {},
    ),
  );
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
  TestServiceLocator.registerMock<CookSnapService>(_FakeCookSnapService());
}

/// The whole recipe page, built as the router builds it: from the week's
/// dish when [variants] is non-null, else from the recipe alone.
Future<void> _pumpPage(
  WidgetTester tester,
  Recipe recipe, {
  required List<EntryVariant>? variants,
  Set<String> tracked = _milk,
}) async {
  tester.view.physicalSize = const Size(420, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  _registerPage(recipe, tracked: tracked);
  final settings = variants == null
      ? RouteSettings(name: Routes.recipeDetail, arguments: {'recipe': recipe})
      : WeekRecipeRoute.settings(recipe, entry: _dish(recipe, variants));
  await tester.pumpWidget(_localized(_page(settings)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _pumpIngredients(
  WidgetTester tester,
  Recipe recipe, {
  required List<EntryVariant>? weekVariants,
  Set<String> tracked = _milk,
}) async {
  tester.view.physicalSize = const Size(420, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  final service = MockUnifiedRecipeService();
  service.setRecipeState(recipes: [recipe], isInitialized: true);
  TestServiceLocator.registerMock<UnifiedRecipeService>(service);
  final cooking = MockFactory.createRecipeCookingService();
  TestServiceLocator.registerMock<RecipeCookingService>(cooking);
  final viewModel = RecipeDetailViewModel(
    recipe: recipe,
    recipeService: service,
    cookingService: cooking,
    weekVariants: weekVariants,
  );
  addTearDown(viewModel.dispose);
  await tester.pumpWidget(
    _app(
      RecipeDetailContent(
        viewModel: viewModel,
        scaledIngredients: recipe.core.ingredients,
        currentPortions: 4,
        onPortionChanged: (_, _) {},
        userAllergenPrefs: tracked,
        userDietaryPrefs: const {},
      ),
    ),
  );
  await tester.pump();
}

/// The red tag at the head of the page.
final _warnsOfMilk = _warnsOf('mjölk');

Finder _warnsOf(String allergen) => find.byWidgetPredicate(
  (w) =>
      w is TagStatusBadge &&
      w.key == RecipeAllergenRow.tagKey(allergen) &&
      w.tone == TagStatusTone.danger,
);

const _creamLine = '2 dl grädde';

/// Holds milk and no gluten as written; [_oatCream] turns both around.
Recipe _creamSauce() =>
    RecipeFactory.build(
      id: 'sas',
      ingredients: const [_creamLine],
      instructions: const ['Koka.'],
    ).copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: const {
          'mjölk': TriState.contains,
          'gluten': TriState.free,
        },
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026, 12, 9),
        generatorVersion: kTagGeneratorVersion,
      ),
    );

final _oatCream = EntryVariant(
  kind: EntryVariantKind.swap,
  ingredientIndex: 0,
  lineHash: LineChoices.hashOf(_creamLine),
  chosen: 'havregrädde',
);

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

  group('the allergen section', () {
    testWidgets(
      'from a week with margarine stored: "Blir mjölkfritt om du väljer '
      'margarin", the '
      'approved reason and "Läs förpackningen."',
      (tester) async {
        final recipe = butterOrMargarine();
        await _pumpPage(
          tester,
          recipe,
          variants: [_chose(recipe, 'margarin')],
        );

        expect(
          find.text('Blir mjölkfritt om du väljer margarin'),
          findsOneWidget,
        );
        expect(
          find.text(
            'Receptet säger ”smör eller margarin”. Appen väljer margarin när '
            'någon hemma undviker mjölk. Läs förpackningen.',
          ),
          findsOneWidget,
        );
        expect(_warnsOfMilk, findsNothing);
      },
    );

    testWidgets('"Använd smör" on the week brings "Innehåller mjölk" back, '
        'with no choice line', (tester) async {
      final recipe = butterOrMargarine();
      await _pumpPage(tester, recipe, variants: [_chose(recipe, 'smör')]);

      expect(_warnsOfMilk, findsOneWidget);
      expect(find.textContaining('Blir mjölkfritt'), findsNothing);
      // The choice line's own sentence; the allergen box's note differs.
      expect(find.textContaining('Läs förpackningen'), findsNothing);
    });

    testWidgets('from a week without a stored choice it never falls back to '
        "the recipe's own choice lines", (tester) async {
      await _pumpPage(tester, butterOrMargarine(), variants: const []);

      expect(_warnsOfMilk, findsOneWidget);
      expect(find.textContaining('Blir mjölkfritt'), findsNothing);
    });

    testWidgets("outside a week the recipe's own choice line is read", (
      tester,
    ) async {
      await _pumpPage(tester, butterOrMargarine(), variants: null);

      expect(
        find.text('Blir mjölkfritt om du väljer margarin'),
        findsOneWidget,
      );
      expect(_warnsOfMilk, findsNothing);
    });

    testWidgets('nothing tracked: no choice at all', (tester) async {
      await _pumpPage(
        tester,
        butterOrMargarine(),
        variants: null,
        tracked: const {},
      );

      expect(find.textContaining('Blir mjölkfritt'), findsNothing);
    });

    testWidgets('two picks are named together', (tester) async {
      await _pumpPage(tester, butterAndCream(), variants: null);

      expect(
        find.text('Blir mjölkfritt om du väljer margarin och havregrädde'),
        findsOneWidget,
      );
    });

    testWidgets('the row reads as one sentence to a screen reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pumpPage(tester, butterOrMargarine(), variants: null);

      expect(
        find.bySemanticsLabel(
          'Mjölk: Blir mjölkfritt om du väljer margarin. Receptet säger ”smör eller margarin”. '
          'Appen väljer margarin när någon hemma undviker mjölk. '
          'Läs förpackningen.',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('a dish with a swap (BUT-2488)', () {
    const both = {'mjölk', 'gluten'};

    /// The recipe the allergen row and "Om receptet" are given.
    Iterable<Map<String, TriState>?> judged(WidgetTester tester) => [
      tester.widget<RecipeAllergenRow>(find.byType(RecipeAllergenRow)).recipe,
      tester.widget<RecipeAboutSection>(find.byType(RecipeAboutSection)).recipe,
    ].map((r) => r.tagResult?.allergenStatus);

    testWidgets('warns of the gluten the swap brought and not of the milk it '
        'took away', (tester) async {
      const cooked = {'mjölk': TriState.free, 'gluten': TriState.contains};
      readSwapsAs(cooked);
      await _pumpPage(
        tester,
        _creamSauce(),
        variants: [_oatCream],
        tracked: both,
      );
      expect(_warnsOf('gluten'), findsOneWidget);
      expect(_warnsOfMilk, findsNothing);
      expect(judged(tester), [cooked, cooked]);
    });

    testWidgets('is free of nothing while the swap is unread', (tester) async {
      await _pumpPage(
        tester,
        _creamSauce(),
        variants: [_oatCream],
        tracked: both,
      );
      expect(_warnsOfMilk, findsOneWidget);
      for (final statuses in judged(tester)) {
        expect(statuses!['gluten'], TriState.unknown);
      }
    });

    testWidgets('the row hints follow the dish as cooked', (tester) async {
      const line = '3 dl mjölk';
      final recipe = _creamSauce().copyWith(ingredients: const [line]);
      final swap = EntryVariant(
        kind: EntryVariantKind.swap,
        ingredientIndex: 0,
        lineHash: LineChoices.hashOf(line),
        chosen: 'havredryck',
      );
      await _pumpIngredients(tester, recipe, weekVariants: const []);
      expect(find.text('innehåller mjölk'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      readSwapsAs(const {'mjölk': TriState.free});
      await _pumpIngredients(tester, recipe, weekVariants: [swap]);
      expect(find.text('innehåller mjölk'), findsNothing);
    });
  });

  group('the ingredient rows', () {
    testWidgets('from a week the picked line says what was chosen and not '
        '"innehåller mjölk"', (tester) async {
      final recipe = _milkOrOat();
      await _pumpIngredients(
        tester,
        recipe,
        weekVariants: [_chose(recipe, 'havredryck')],
      );

      expect(find.text('Valt för veckan: havredryck'), findsOneWidget);
      expect(find.text('innehåller mjölk'), findsNothing);
    });

    testWidgets('a choice made for a guest is said to a cook who avoids '
        'nothing', (tester) async {
      final recipe = _milkOrOat();
      await _pumpIngredients(
        tester,
        recipe,
        weekVariants: [_chose(recipe, 'havredryck')],
        tracked: const {},
      );

      expect(find.text('Valt för veckan: havredryck'), findsOneWidget);
    });

    testWidgets('"Använd mjölk" on the week keeps "innehåller mjölk"', (
      tester,
    ) async {
      final recipe = _milkOrOat();
      await _pumpIngredients(
        tester,
        recipe,
        weekVariants: [_chose(recipe, 'mjölk')],
      );

      expect(find.text('innehåller mjölk'), findsOneWidget);
      expect(find.textContaining('Valt för veckan'), findsNothing);
    });

    testWidgets('outside a week: no week line, and the contains hint is '
        'silenced for the key the page shows as a choice', (tester) async {
      await _pumpIngredients(tester, _milkOrOat(), weekVariants: null);

      expect(find.textContaining('Valt för veckan'), findsNothing);
      expect(find.text('innehåller mjölk'), findsNothing);
      expect(
        find.textContaining('mjölk eller havredryck'),
        findsOneWidget,
      );
    });

    testWidgets('no line says "Läs förpackningen"', (tester) async {
      final recipe = butterOrMargarine();
      await _pumpIngredients(
        tester,
        recipe,
        weekVariants: [_chose(recipe, 'margarin')],
      );

      expect(find.text('Valt för veckan: margarin'), findsOneWidget);
      expect(find.textContaining('förpackningen'), findsNothing);
    });
  });

  group('beside the week', () {
    /// The page for [recipe] on the pane, opened while its dish said
    /// "margarin", over a week whose dish now says [now].
    Future<(FakeWeekViewModel, DetailPaneController)> pumpBeside(
      WidgetTester tester,
      Recipe recipe, {
      String now = 'margarin',
    }) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      _registerPage(recipe);
      final week = FakeWeekViewModel([
        _dish(recipe, [_chose(recipe, now)]),
      ]);
      addTearDown(week.dispose);
      await tester.pumpWidget(
        _localized(
          Scaffold(
            body: DetailPaneHost(
              master: const Center(child: Text('veckan')),
              onGenerateRoute: (settings) => MaterialPageRoute<void>(
                settings: settings,
                builder: (_) => _page(settings),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final pane = DetailPaneScope.maybeOf(
        tester.element(find.text('veckan')),
      )!;
      pane.open(
        WeekRecipeRoute.settings(
          recipe,
          entry: _dish(recipe, [_chose(recipe, 'margarin')]),
          week: WeekDishLink(week: week, entryId: 'dish-1'),
        ),
        key: 'k',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      return (week, pane);
    }

    final freeWithMargarine = find.text(
      'Blir mjölkfritt om du väljer margarin',
    );

    testWidgets('the page follows its dish: "Använd smör" on the week turns '
        '"Blir mjölkfritt om du väljer margarin" into "Innehåller mjölk"', (
      tester,
    ) async {
      final recipe = butterOrMargarine();
      final (week, pane) = await pumpBeside(tester, recipe);
      expect(freeWithMargarine, findsOneWidget);
      final page = tester.state(find.byType(RecipeDetailView));

      week.change([
        _dish(recipe, [_chose(recipe, 'smör')]),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(_warnsOfMilk, findsOneWidget);
      expect(find.textContaining('Blir mjölkfritt'), findsNothing);
      expect(tester.state(find.byType(RecipeDetailView)), same(page));
      expect(pane.isSelected('k'), isTrue);
    });

    testWidgets('a page built from old choices reads the dish as it is now', (
      tester,
    ) async {
      await pumpBeside(tester, butterOrMargarine(), now: 'smör');
      await tester.pump();

      expect(_warnsOfMilk, findsOneWidget);
      expect(find.textContaining('Blir mjölkfritt'), findsNothing);
    });

    testWidgets('a dish that now opens another recipe leaves the shown one '
        'without choices, and a removed dish leaves it as it is', (
      tester,
    ) async {
      final recipe = butterOrMargarine();
      final (week, _) = await pumpBeside(tester, recipe);

      week.change(const []);
      await tester.pump();
      expect(freeWithMargarine, findsOneWidget);

      week.change([
        WeeklyMenuPlanEntry(
          id: 'dish-1',
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          recipeId: 'another',
          recipeTitle: 'Annan rätt',
          // The other recipe's choice must not reach the shown page.
          variants: [_chose(recipe, 'margarin')],
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(_warnsOfMilk, findsOneWidget);
    });

    testWidgets('a pushed page keeps the choices it was opened with', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final recipe = butterOrMargarine();
      _registerPage(recipe);
      final week = FakeWeekViewModel([
        _dish(recipe, [_chose(recipe, 'margarin')]),
      ]);
      addTearDown(week.dispose);
      await tester.pumpWidget(
        _localized(
          _page(
            WeekRecipeRoute.settings(
              recipe,
              entry: _dish(recipe, [_chose(recipe, 'margarin')]),
              week: WeekDishLink(week: week, entryId: 'dish-1'),
            ),
          ),
        ),
      );
      await tester.pump();

      week.change([
        _dish(recipe, [_chose(recipe, 'smör')]),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(freeWithMargarine, findsOneWidget);
    });
  });
}
