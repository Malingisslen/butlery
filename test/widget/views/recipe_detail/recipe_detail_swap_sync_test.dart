// BUT-2557: after a swap or its Ångra the open recipe page shows the recipe's
// new lines at the portion count already chosen, so the same swap is not
// offered again and its ratio not applied twice.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/substitution_safety_filter.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_actions.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_shared_widgets.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/input/portion_scaler.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/ingredient_swap_service.dart';
import '../../../views/helpers/view_test_helpers.dart';

class _MockFilter extends Mock implements SubstitutionSafetyFilter {}

class _MockSuggestions extends Mock implements SubstitutionSuggestionService {}

const _oat = IngredientSubstitution(name: 'havregrädde', ratio: 0.75);

late InMemorySwapRecipeService _service;

/// The page body as [RecipeDetailSharedWidgets.buildBodyBlock] builds it, with
/// the real actions object that holds the page's scaled lines.
Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(420, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final recipe = RecipeFactory.build(
    id: 'sync-1',
    portions: 4,
    ingredients: ['500 g köttfärs', '2 dl grädde'],
  );
  _service = InMemorySwapRecipeService(recipe);
  TestServiceLocator.registerMock<UnifiedRecipeService>(_service);
  TestServiceLocator.registerMock<PermissionService>(
    MockFactory.createPermissionService(currentUserId: 'test_user'),
  );
  final userService = MockUserService();
  when(() => userService.allergenPreferences).thenReturn(
    const UserAllergenPreferences(
      trackedAllergens: {'mjölk'},
      trackedDietary: {},
    ),
  );
  when(() => userService.addListener(any())).thenReturn(null);
  when(() => userService.removeListener(any())).thenReturn(null);
  TestServiceLocator.registerMock<UserService>(userService);

  final filter = _MockFilter();
  when(
    () => filter.containedKeys(
      ingredientName: any(named: 'ingredientName'),
      allergenKeys: any(named: 'allergenKeys'),
    ),
  ).thenAnswer(
    (i) async => i.namedArguments[#ingredientName] == 'grädde'
        ? const IngredientAllergenContains({'mjölk'}, lineIdentified: true)
        : const IngredientAllergenClear(),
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
    cookingService: MockFactory.createRecipeCookingService(),
  );
  addTearDown(viewModel.dispose);
  final actions = RecipeDetailActions()..initializeScaling(recipe);

  await tester.pumpWidget(
    createLocalizedTestApp(
      child: ChangeNotifierProvider<UserService>.value(
        value: userService,
        child: StatefulBuilder(
          builder: (context, setState) => ListenableBuilder(
            listenable: viewModel,
            builder: (context, _) => SingleChildScrollView(
              child: Column(
                children: RecipeDetailSharedWidgets.buildBodyBlock(
                  context: context,
                  recipe: viewModel.recipe,
                  viewModel: viewModel,
                  actions: actions,
                  onChanged: () => setState(() {}),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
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

  final offer = find.textContaining('Byt till');

  testWidgets('the row shows the swapped line and offers no second swap', (
    tester,
  ) async {
    await _pump(tester);

    await _tap(tester, offer);

    expect(find.textContaining('1 ½ dl havregrädde'), findsOneWidget);
    expect(find.textContaining(' grädde'), findsNothing);
    expect(offer, findsNothing);
    expect(_service.stored.ingredients[1], '1 ½ dl havregrädde');
    expect(_service.saveCalls, 1);
  });

  testWidgets('at a changed portion count the new line is scaled to it, and '
      'the stored amount only by the swap', (tester) async {
    await _pump(tester);
    for (var i = 0; i < 4; i++) {
      await _tap(tester, find.byIcon(ButleryIcons.plus));
    }
    expect(find.textContaining('4 dl grädde'), findsOneWidget);

    await _tap(tester, offer);

    expect(find.textContaining('3 dl havregrädde'), findsOneWidget);
    expect(offer, findsNothing);
    expect(_service.stored.ingredients[1], '1 ½ dl havregrädde');
  });

  testWidgets('Ångra shows the old line again', (tester) async {
    await _pump(tester);
    await _tap(tester, offer);
    expect(find.textContaining('havregrädde'), findsOneWidget);

    await _tap(tester, find.text('Ångra'));

    expect(find.textContaining('2 dl grädde'), findsOneWidget);
    expect(find.textContaining('1 ½ dl havregrädde'), findsNothing);
    expect(offer, findsOneWidget);
  });

  testWidgets('a new portion count on the recipe is the one the page shows', (
    tester,
  ) async {
    await _pump(tester);
    Finder shown(String count) => find.descendant(
      of: find.byType(PortionScaler),
      matching: find.textContaining(RegExp('^$count( |\$)')),
    );
    expect(shown('4'), findsOneWidget);

    await _service.updateRecipe(_service.stored.copyWith(portions: 6));
    await tester.pumpAndSettle();

    expect(shown('6'), findsOneWidget);
    expect(shown('4'), findsNothing);
    expect(find.textContaining('2 dl grädde'), findsOneWidget);
  });
}
