// BUT-2488: a suggested dish that was taken with a swap says so under its
// title, so the person knows what to buy and cook instead.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/viewmodels/menu/menu_generator.dart'
    show MenuPrefSource;
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_list/recipe_choice_filter.dart';
import 'package:butlery/widgets/menu/menu_content_widgets.dart';

import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/base_widget_test.dart';
import '../../infrastructure/helpers/widget_test_app.dart';

class _FakeMenuViewModel extends Mock implements MenuViewModel {}

const _cream = ShownSwap(
  index: 0,
  name: 'havregrädde',
  row: '2 dl havregrädde',
  original: 'grädde',
  originalRow: '2 dl grädde',
);

const _butter = ShownSwap(
  index: 1,
  name: 'växtbaserat smör',
  row: '25 g växtbaserat smör',
  original: 'smör',
  originalRow: '25 g smör',
);

void main() {
  setUpAll(() async {
    await BaseWidgetTest.setupWidget();
  });

  tearDown(() async {
    await BaseWidgetTest.teardownWidget();
  });

  final sauce = RecipeFactory.build(id: 'r1', title: 'Gräddsås');
  final rice = RecipeFactory.build(id: 'r2', title: 'Ris');

  Future<void> pump(
    WidgetTester tester,
    Map<Recipe, List<ShownSwap>> dishes, {
    Map<Recipe, ChoiceFilterMatch> choices = const {},
  }) async {
    registerFallbackValue(sauce);
    final vm = _FakeMenuViewModel();
    when(() => vm.hasError).thenReturn(false);
    when(() => vm.hasMenu).thenReturn(true);
    when(() => vm.isGenerating).thenReturn(false);
    when(() => vm.canEditMenu).thenReturn(true);
    when(() => vm.menu).thenReturn({'middag': dishes.keys.toList()});
    when(() => vm.totalRecipeCount).thenReturn(dishes.length);
    when(() => vm.hiddenByFamilyCount).thenReturn(0);
    when(() => vm.hiddenPrefSource).thenReturn(MenuPrefSource.singleUser);
    when(() => vm.isUnknownSoft(any())).thenReturn(false);
    when(() => vm.hasUncheckedTrackedAllergen(any())).thenReturn(false);
    when(() => vm.isHouseholdUnsafe(any())).thenReturn(false);
    when(() => vm.mealAllergenScopeOn).thenReturn(false);
    when(() => vm.unmetSoftWishCount).thenReturn(0);
    when(() => vm.canExplainPick(any())).thenReturn(false);
    when(() => vm.recencyReadFailed).thenReturn(false);
    when(() => vm.swapsOn(any())).thenAnswer(
      (i) => dishes[i.positionalArguments.single as Recipe] ?? const [],
    );
    when(
      () => vm.choiceOn(any()),
    ).thenAnswer((i) => choices[i.positionalArguments.single as Recipe]);

    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) =>
              MenuContentWidgets.buildMenuContent(context, viewModel: vm),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('only the swapped dish carries the swap line, under its own '
      'title', (tester) async {
    await pump(tester, {
      sauce: [_cream],
      rice: const [],
    });

    final line = find.text('Havregrädde i stället för grädde');
    expect(line, findsOneWidget);
    expect(find.textContaining('i stället för'), findsOneWidget);
    final y = tester.getCenter(line).dy;
    expect(y, greaterThan(tester.getCenter(find.text('Gräddsås')).dy));
    expect(y, lessThan(tester.getCenter(find.text('Ris')).dy));
  });

  testWidgets('a dish taken because of a choice in it says which choice', (
    tester,
  ) async {
    await pump(
      tester,
      {sauce: const [], rice: const []},
      choices: {
        sauce: const ChoiceFilterMatch(['margarin'], keys: ['mjölk']),
      },
    );

    final line = find.text('Blir mjölkfritt om du väljer margarin');
    expect(line, findsOneWidget);
    final y = tester.getCenter(line).dy;
    expect(y, greaterThan(tester.getCenter(find.text('Gräddsås')).dy));
    expect(y, lessThan(tester.getCenter(find.text('Ris')).dy));
  });

  testWidgets('more than one swap is counted on the same line', (tester) async {
    await pump(tester, {
      sauce: [_cream, _butter],
    });

    expect(
      find.textContaining('Havregrädde i stället för grädde'),
      findsOneWidget,
    );
    expect(find.textContaining('· +1'), findsOneWidget);
    expect(find.textContaining('växtbaserat'), findsNothing);
  });

  testWidgets('the line fits at 200 % text on a 320 dp wide screen', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await pump(tester, {
      sauce: [_cream, _butter],
    });

    final line = find.textContaining('Havregrädde i stället för grädde');
    expect(line, findsOneWidget);
    expect(
      MediaQuery.textScalerOf(tester.element(line)).scale(10),
      20,
      reason: 'premise',
    );
    expect(tester.getRect(line).right, lessThanOrEqualTo(320));
    expect(tester.takeException(), isNull);
  });
}
