// BUT-2261: with nothing about to expire, the first place that holds items
// opens on arrival, so a stocked pantry never looks empty. Malin chose this
// on 2026-10-09; the headings keep their drawn lowercase.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/pantry/pantry_viewmodel.dart';
import 'package:butlery/views/pantry/pantry_view.dart';
import 'package:butlery/widgets/common/list/section_band.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/offline_banner_support.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';

class _MockPantryViewModel extends Mock implements PantryViewModel {}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

PantryItem _item(String id, String name, PantryLocation location) => PantryItem(
  id: id,
  ingredientName: name,
  quantity: 1,
  unit: 'st',
  location: location,
  addedAt: DateTime(2026, 1, 1),
);

void main() {
  final peas = _item('p_1', 'Ärtor', PantryLocation.freezer);
  final flour = _item('p_2', 'Vetemjöl', PantryLocation.pantry);
  final milk = _item('p_3', 'Mjölk', PantryLocation.fridge);

  late _MockPantryViewModel vm;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    production.ServiceLocator.initialize(DIContainer());
    ensureOfflineService();
    registerFallbackValue(PantryLocation.fridge);
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    ensureOfflineService();
    vm = _MockPantryViewModel();
    when(() => vm.ownItemsToMerge).thenReturn(0);
    when(() => vm.ownBoxesToMerge).thenReturn(0);
    when(() => vm.isLoading).thenReturn(false);
    when(() => vm.error).thenReturn(null);
    when(() => vm.hasError).thenReturn(false);
    when(() => vm.loadPantry()).thenAnswer((_) async {});
    TestServiceLocator.registerFactory<PantryViewModel>(() => vm);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  void stock(List<PantryItem> items, {List<PantryItem> expiring = const []}) {
    when(() => vm.items).thenReturn(items);
    when(() => vm.expiringItems).thenReturn(expiring);
    when(() => vm.itemsByLocation(any())).thenAnswer((call) {
      final location = call.positionalArguments.first as PantryLocation;
      return items.where((i) => i.location == location).toList();
    });
  }

  testWidgets('nothing expiring: the first place with items is open, the '
      'next is closed', (tester) async {
    // The fridge is empty, so the freezer is the first place with items.
    stock([peas, flour]);
    await tester.pumpWidget(createLocalizedTestApp(child: const PantryView()));
    await tester.pumpAndSettle();

    expect(find.text('Ärtor'), findsOneWidget);
    expect(find.text('Vetemjöl'), findsNothing);
  });

  testWidgets('something expiring: that group is open and the places stay '
      'closed', (tester) async {
    stock([milk, peas], expiring: [milk]);
    await tester.pumpWidget(createLocalizedTestApp(child: const PantryView()));
    await tester.pumpAndSettle();

    // Mjölk shows once, in the open expiring group, not again in the fridge.
    expect(find.text('Mjölk'), findsOneWidget);
    expect(find.text('Ärtor'), findsNothing);
  });

  testWidgets('tapping a group heading folds and opens its rows', (
    tester,
  ) async {
    stock([peas, flour]);
    await tester.pumpWidget(createLocalizedTestApp(child: const PantryView()));
    await tester.pumpAndSettle();

    // Freezer (open) then pantry (closed); the empty fridge draws no band.
    final bands = find.byType(SectionBand);
    expect(bands, findsNWidgets(2));
    expect(find.text('Ärtor'), findsOneWidget);
    expect(find.text('Vetemjöl'), findsNothing);

    await tester.tap(bands.last);
    await tester.pumpAndSettle();
    expect(find.text('Vetemjöl'), findsOneWidget);
    expect(find.text('Ärtor'), findsOneWidget);

    await tester.tap(bands.first);
    await tester.pumpAndSettle();
    expect(find.text('Ärtor'), findsNothing);
    expect(find.text('Vetemjöl'), findsOneWidget);

    await tester.tap(bands.first);
    await tester.pumpAndSettle();
    expect(find.text('Ärtor'), findsOneWidget);
  });

  testWidgets('Visa recept lists the recipes the stocked pantry covers', (
    tester,
  ) async {
    stock([peas, flour]);
    final recipes = _MockRecipes();
    when(() => recipes.recipes).thenReturn([
      RecipeFactory.build(
        id: 'soup',
        title: 'Ärtsoppa',
        ingredients: ['1 st ärtor'],
      ),
      RecipeFactory.build(
        id: 'other',
        title: 'Pannkakor',
        ingredients: ['3 dl mjölk'],
      ),
    ]);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
    await tester.pumpWidget(createLocalizedTestApp(child: const PantryView()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('pantry-show-recipes')));
    await tester.pumpAndSettle();

    final card = find.byKey(const ValueKey('pantry-recipes'));
    expect(
      find.descendant(of: card, matching: find.text('Ärtsoppa')),
      findsOneWidget,
    );
    expect(find.text('Pannkakor'), findsNothing);

    // A second tap closes it again.
    await tester.tap(find.byKey(const ValueKey('pantry-show-recipes')));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
  });
  testWidgets('something expiring: the heading, the rows and Visa recept are '
      'inside one box, and the old top row is gone', (tester) async {
    stock([milk, peas], expiring: [milk]);
    final recipes = _MockRecipes();
    when(() => recipes.recipes).thenReturn([
      RecipeFactory.build(
        id: 'pudding',
        title: 'Mjölkpudding',
        ingredients: ['1 st mjölk'],
      ),
    ]);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
    await tester.pumpWidget(createLocalizedTestApp(child: const PantryView()));
    await tester.pumpAndSettle();

    final box = find.descendant(
      of: find.byKey(const ValueKey('pantry-section-expiring')),
      matching: find.byType(ButleryCardSurface),
    );
    expect(box, findsOneWidget);
    final button = find.byKey(const ValueKey('pantry-show-recipes'));
    expect(button, findsOneWidget);
    for (final inside in [
      find.text('Går ut snart'),
      find.text('Mjölk'),
      button,
    ]) {
      expect(find.descendant(of: box, matching: inside), findsOneWidget);
    }

    await tester.tap(button);
    await tester.pumpAndSettle();

    // Under the box, not in it and not in a sheet (V-165).
    final card = find.byKey(const ValueKey('pantry-recipes'));
    expect(
      find.descendant(of: card, matching: find.text('Mjölkpudding')),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(card).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(box).dy),
    );
  });

  testWidgets('folding "Går ut snart" hides its rows and keeps Visa recept', (
    tester,
  ) async {
    stock([milk, peas], expiring: [milk]);
    await tester.pumpWidget(createLocalizedTestApp(child: const PantryView()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Går ut snart'));
    await tester.pumpAndSettle();

    expect(find.text('Mjölk'), findsNothing);
    expect(
      find.byKey(const ValueKey('pantry-show-recipes')),
      findsOneWidget,
    );
  });

  testWidgets('the box fits a narrow screen at double text size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final soon = PantryItem(
      id: 'p_4',
      ingredientName: 'Laktosfri vispgrädde',
      quantity: 2.5,
      unit: 'förpackningar',
      location: PantryLocation.fridge,
      addedAt: DateTime(2026, 1, 1),
      expiryDate: DateTime.now().add(const Duration(days: 2)),
    );
    stock([soon], expiring: [soon]);
    await tester.pumpWidget(createLocalizedTestApp(child: const PantryView()));
    await tester.pumpAndSettle();

    expect(find.text('Laktosfri vispgrädde'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Under the name and the amount, not squeezed in beside them.
    final expiryTop = tester.getTopLeft(find.textContaining('Utgår om')).dy;
    for (final above in ['Laktosfri vispgrädde', '2,5 förpackningar']) {
      expect(
        expiryTop,
        greaterThanOrEqualTo(
          tester.getBottomLeft(find.textContaining(above)).dy,
        ),
      );
    }
  });
}
