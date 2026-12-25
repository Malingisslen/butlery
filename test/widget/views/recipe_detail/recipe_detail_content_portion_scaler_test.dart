// The portion scaler row is for a recipe that names its portions: with none
// there is no base to scale from, so the row is not drawn.

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe/batch_size.dart';
import 'package:butlery/widgets/common/input/batch_stepper.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_content.dart';
import 'package:butlery/widgets/common/input/portion_scaler.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../views/helpers/view_test_helpers.dart';

const _ingredients = ['2 dl mjölk', '1 ägg'];

Future<void> _pump(
  WidgetTester tester, {
  required int? portions,
  String? yieldText,
  Size size = const Size(1000, 2400),
  List<String> ingredients = _ingredients,
  void Function(BatchSize, List<String>)? onBatchChanged,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final recipe = RecipeFactory.build(
    id: 'allergen-line-1',
    ingredients: ingredients,
    portions: portions,
    instructions: ['Blanda.'],
  ).copyWith(yieldText: yieldText);
  final service = MockUnifiedRecipeService();
  service.setRecipeState(recipes: [recipe], isInitialized: true);
  TestServiceLocator.registerMock<UnifiedRecipeService>(service);
  final cooking = MockFactory.createRecipeCookingService();
  TestServiceLocator.registerMock<RecipeCookingService>(cooking);
  final viewModel = RecipeDetailViewModel(
    recipe: recipe,
    recipeService: service,
    cookingService: cooking,
  );
  addTearDown(viewModel.dispose);

  var batch = BatchSize.one;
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
          child: StatefulBuilder(
            builder: (context, setState) => RecipeDetailContent(
              tabbed: false,
              viewModel: viewModel,
              scaledIngredients: ingredients,
              currentPortions: 4,
              onPortionChanged: (_, _) {},
              batch: batch,
              onBatchChanged: (next, lines) {
                setState(() => batch = next);
                onBatchChanged?.call(next, lines);
              },
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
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

  testWidgets('the scaler is hidden when the recipe has no portions', (
    tester,
  ) async {
    await _pump(tester, portions: null);
    expect(find.byType(PortionScaler), findsNothing);
  });

  testWidgets('the scaler is hidden when portions is 0', (tester) async {
    await _pump(tester, portions: 0);
    expect(find.byType(PortionScaler), findsNothing);
  });

  testWidgets('the scaler is shown when the recipe has 4 portions', (
    tester,
  ) async {
    await _pump(tester, portions: 4);
    expect(find.byType(PortionScaler), findsOneWidget);
  });

  testWidgets('batches step through the yield and scale the amounts', (
    tester,
  ) async {
    final chosen = <(BatchSize, List<String>)>[];
    await _pump(
      tester,
      portions: null,
      yieldText: '20 bullar',
      onBatchChanged: (batch, lines) => chosen.add((batch, lines)),
    );
    expect(find.text('20 bullar'), findsOneWidget);
    expect(find.text('Ger 20 bullar'), findsNothing);

    await tester.tap(find.byKey(BatchStepper.moreKey));
    await tester.pump();
    expect(find.text('40 bullar'), findsOneWidget);
    expect(chosen.last.$1, BatchSize.two);
    expect(chosen.last.$2.first, contains('4 dl'));

    await tester.tap(find.byKey(BatchStepper.fewerKey));
    await tester.pump();
    await tester.tap(find.byKey(BatchStepper.fewerKey));
    await tester.pump();
    expect(chosen.last.$1, BatchSize.half);
  });

  testWidgets('a yield without a number is written out beside batches', (
    tester,
  ) async {
    await _pump(tester, portions: null, yieldText: 'en stor form');
    expect(find.text('Ger en stor form'), findsOneWidget);
    expect(find.text('1 sats'), findsOneWidget);
    await tester.tap(find.byKey(BatchStepper.moreKey));
    await tester.pump();
    expect(find.text('2 satser'), findsOneWidget);
    expect(find.text('Ger en stor form'), findsOneWidget);
  });

  testWidgets('American units can be converted beside batches', (
    tester,
  ) async {
    final chosen = <List<String>>[];
    await _pump(
      tester,
      portions: null,
      ingredients: const ['2 cups milk'],
      onBatchChanged: (_, lines) => chosen.add(lines),
    );
    await tester.tap(find.text('Konvertera amerikanska enheter'));
    await tester.pump();
    expect(chosen.last.single, isNot(contains('cups')));
  });

  testWidgets('the batch row fits 320 px at double text size', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(
      tester,
      portions: null,
      yieldText: 'en stor långpanna med pepparkakor',
      size: const Size(320, 2400),
    );
    expect(find.byType(BatchStepper), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
