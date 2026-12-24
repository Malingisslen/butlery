// Receptsidan skiva 4: Ingredienser och Instruktioner ligger bakom två
// textflikar, ingredienserna i ett vitt kort där en rad kan bockas av, och
// stegen är vita rader där första obockade steget är det aktiva.

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_content.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';
import 'package:butlery/widgets/recipe/recipe_step_row.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../views/helpers/view_test_helpers.dart';

Future<void> _pump(
  WidgetTester tester, {
  ThemeData? theme,
  bool tabbed = true,
}) async {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final recipe = RecipeFactory.build(
    id: 'tabs-1',
    ingredients: ['500 g köttfärs', '1 dl grädde'],
    instructions: ['Rulla.', 'Stek.', 'Servera.'],
  );
  final service = MockUnifiedRecipeService()
    ..setRecipeState(recipes: [recipe], isInitialized: true);
  TestServiceLocator.registerMock<UnifiedRecipeService>(service);
  final cooking = MockFactory.createRecipeCookingService();
  TestServiceLocator.registerMock<RecipeCookingService>(cooking);
  final viewModel = RecipeDetailViewModel(
    recipe: recipe,
    recipeService: service,
    cookingService: cooking,
  );
  addTearDown(viewModel.dispose);

  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.lightTheme,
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
            tabbed: tabbed,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

List<RecipeStepRow> _steps(WidgetTester tester) =>
    tester.widgetList<RecipeStepRow>(find.byType(RecipeStepRow)).toList();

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

  testWidgets('one list at a time: the tab picks ingredients or steps', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.textContaining('köttfärs'), findsOneWidget);
    expect(find.byType(RecipeStepRow), findsNothing);

    await tester.tap(find.text('Instruktioner'));
    await tester.pumpAndSettle();

    expect(find.byType(RecipeStepRow), findsNWidgets(3));
    expect(find.textContaining('köttfärs'), findsNothing);
  });

  testWidgets('without tabs both lists show at once', (tester) async {
    await _pump(tester, tabbed: false);

    expect(find.textContaining('köttfärs'), findsOneWidget);
    expect(find.byType(RecipeStepRow), findsNWidgets(3));
    expect(find.text('Ingredienser'), findsOneWidget);
    expect(find.text('Instruktioner'), findsOneWidget);
  });

  testWidgets('without tabs the lists stand side by side, not stacked', (
    tester,
  ) async {
    await _pump(tester, tabbed: false);

    final ingredients = tester.getTopLeft(find.text('Ingredienser'));
    final instructions = tester.getTopLeft(find.text('Instruktioner'));
    expect(ingredients.dx, lessThan(instructions.dx));
    expect(instructions.dy, ingredients.dy);
  });

  for (final dark in [false, true]) {
    testWidgets('the ingredients sit on the card surface (dark: $dark)', (
      tester,
    ) async {
      await _pump(
        tester,
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      );

      final card = find.ancestor(
        of: find.textContaining('köttfärs'),
        matching: find.byType(ButleryCardSurface),
      );
      expect(card, findsOneWidget);
      final fill = tester
          .widgetList<Container>(
            find.descendant(of: card, matching: find.byType(Container)),
          )
          .map((c) => (c.decoration as BoxDecoration?)?.color)
          .whereType<Color>()
          .first;
      expect(
        fill,
        ModeColors.of(dark ? Brightness.dark : Brightness.light).surfaceCard,
      );
    });
  }

  testWidgets('tapping an ingredient ticks it, tapping again clears it', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    final row = find.bySemanticsLabel(RegExp('^Bocka av')).first;
    expect(tester.getSemantics(row), isSemantics(isToggled: false));
    await tester.tap(find.textContaining('köttfärs'));
    await tester.pump();
    expect(tester.getSemantics(row), isSemantics(isToggled: true));
    // R-08: a ticked row is drawn on a faint fill.
    final fill = tester.widget<ColoredBox>(
      find
          .ancestor(
            of: find.textContaining('köttfärs'),
            matching: find.byType(ColoredBox),
          )
          .first,
    );
    expect(fill.color.a, inExclusiveRange(0, 1));
    await tester.tap(find.textContaining('köttfärs'));
    await tester.pump();
    expect(tester.getSemantics(row), isSemantics(isToggled: false));
    handle.dispose();
  });

  testWidgets('the first unticked step is the active one', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Instruktioner'));
    await tester.pumpAndSettle();

    expect(_steps(tester).map((s) => s.isActive), [true, false, false]);

    await tester.tap(find.text('Rulla.'));
    await tester.pump();

    expect(_steps(tester).map((s) => s.isDone), [true, false, false]);
    expect(_steps(tester).map((s) => s.isActive), [false, true, false]);
  });
}
