// BUT-2499 del 3: when the nutrition figure is not reliable the strip and the
// sheet say so instead of showing calories.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/di/service_roles_registration.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/analytics/analytics_events.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/nutrition/nutrient_values.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_service.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_sheet.dart';
import 'package:butlery/views/recipe_detail/nutrition/recipe_nutrition_section.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockNutritionService extends Mock implements NutritionService {}

class _MockUserService extends Mock implements UserService {}

class _MockAnalytics extends Mock implements AnalyticsService {}

const _foodsJson = '''
{"version":"2026-01-01","foods":[
 {"id":1,"name":"Vetemjöl","kcal":340,"fat":1,"satFat":0.2,"carbs":70,"sugar":1,"fiber":3,"protein":10,"salt":0},
 {"id":2,"name":"Saffran, kryddor","kcal":310,"fat":6,"satFat":1,"carbs":65,"sugar":0,"fiber":4,"protein":11,"salt":0.1}
]}''';

const _flour = NutritionFood(
  id: 1,
  name: 'Vetemjöl',
  per100g: NutrientValues(kcal: 340),
);

NutritionLine _counted(String name) => NutritionLine(
  name: name,
  storageKey: name.toLowerCase(),
  food: _flour,
  grams: 100,
  status: NutritionLineStatus.counted,
);

const _noMatchSaffron = NutritionLine(
  name: 'Saffran',
  storageKey: 'saffran',
  status: NutritionLineStatus.noMatch,
);

const _total = NutrientValues(kcal: 840, fat: 40, protein: 30);

NutritionSummary _unreliable() => NutritionSummary(
  total: _total,
  basePortions: 4,
  lines: [_counted('Mjöl'), _noMatchSaffron],
);

NutritionSummary _reliable() => NutritionSummary(
  total: _total,
  basePortions: 4,
  lines: [
    for (final n in ['Mjöl', 'Socker', 'Smör', 'Mjölk', 'Saffran']) _counted(n),
  ],
);

Recipe _recipe() => Recipe(
  core: RecipeCore(
    id: 'r1',
    title: 'Safranbullar',
    description: '',
    ingredients: const ['4 dl mjöl', '1 g saffran'],
    instructions: const [],
    mealType: 'Fika',
    portions: 4,
  ),
  type: RecipeType.personal,
);

CustomMinimumContrastGuideline _contrastOf(Finder area) =>
    CustomMinimumContrastGuideline(
      finder: find.descendant(of: area, matching: find.byType(Text)),
    );

void main() {
  final sv = AppLocalizationsSv();
  late _MockNutritionService nutrition;
  late _MockUserService userService;
  late NutritionSummary Function() current;

  setUpAll(() => registerFallbackValue(_recipe()));

  setUp(() async {
    await GetIt.instance.reset();
    ServiceLocator.reset();
    nutrition = _MockNutritionService();
    userService = _MockUserService();
    current = _unreliable;
    when(() => userService.addListener(any())).thenReturn(null);
    when(() => userService.removeListener(any())).thenReturn(null);
    when(() => userService.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'u1',
        displayName: 'Test',
        email: 't@example.com',
        joinedAt: DateTime(2024, 1, 1),
        lastActiveAt: DateTime(2024, 1, 1),
        showNutritionStrip: true,
      ),
    );
    when(() => nutrition.table()).thenAnswer(
      (_) async => NutritionTable.fromJsonStrings(
        foodsJson: _foodsJson,
        matchingJson: '{"ingredients":{}}',
      ),
    );
    when(() => nutrition.summarize(any())).thenAnswer((_) async => current());
    when(() => nutrition.setChoice(any(), any())).thenAnswer((_) async {
      current = _reliable;
    });

    final container = DIContainer();
    container.container.registerSingleton<UserService>(userService);
    if (!container.container.isRegistered<OwnProfileReader>()) {
      registerUserServiceRoles(container.container);
    }
    container.container.registerSingleton<NutritionService>(nutrition);
    ServiceLocator.initialize(container);
  });

  tearDown(() async {
    ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  Future<void> pumpSection(
    WidgetTester tester, {
    double textScale = 1.0,
    Size size = const Size(800, 1800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: SingleChildScrollView(
              child: RecipeNutritionSection(
                factRow: (link) => link ?? const SizedBox.shrink(),
                recipe: _recipe(),
                portions: 4,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openSheet(WidgetTester tester) async {
    // With a strip drawn it is the way to the sheet; there is no button too.
    await tester.tap(find.byKey(const ValueKey('nutrition-strip')));
    await tester.pumpAndSettle();
  }

  group('strip', () {
    testWidgets('says it could not be worked out instead of the figures', (
      tester,
    ) async {
      await pumpSection(tester);

      expect(find.text(sv.nutritionStripUnreliable), findsOneWidget);
      expect(find.textContaining('kcal'), findsNothing);
    });

    testWidgets('shows the figures when the figure is reliable', (
      tester,
    ) async {
      current = _reliable;
      await pumpSection(tester);

      expect(find.text(sv.nutritionStripUnreliable), findsNothing);
      expect(find.textContaining('kcal'), findsOneWidget);
    });

    testWidgets('the strip with figures is a button a screen reader can '
        'activate', (tester) async {
      final handle = tester.ensureSemantics();
      current = _reliable;
      await pumpSection(tester);

      final node = tester.getSemantics(
        find.byKey(const ValueKey('nutrition-strip')),
      );
      expect(node, matchesSemantics(hasTapAction: true, isButton: true));
      handle.dispose();
    });

    testWidgets('is a full-width button at least 48 dp tall that opens the '
        'table', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpSection(tester);

      final strip = find.byKey(const ValueKey('nutrition-strip'));
      final size = tester.getSize(strip);
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, tester.getSize(find.byType(Scaffold).first).width);
      final node = tester.getSemantics(strip);
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.label, sv.a11yNutritionStripUnreliable);
      expect(node, matchesSemantics(hasTapAction: true, isButton: true));

      await tester.tap(strip);
      await tester.pumpAndSettle();
      expect(find.text(sv.nutritionUnreliableTitle), findsOneWidget);
      handle.dispose();
    });
  });

  group('sheet', () {
    testWidgets('shows the band and the lines to fill in, and no figures', (
      tester,
    ) async {
      await pumpSection(tester);
      await openSheet(tester);

      expect(find.text(sv.nutritionUnreliableTitle), findsOneWidget);
      expect(find.text(sv.nutritionUnreliableBody), findsOneWidget);
      expect(find.text(sv.nutritionFillInHeading), findsOneWidget);
      expect(
        find.text(
          sv.nutritionMissingLine('Saffran', sv.nutritionReasonNoMatch),
        ),
        findsOneWidget,
      );
      expect(find.text(sv.nutritionPickFood), findsOneWidget);
      expect(find.textContaining('kcal'), findsNothing);
      expect(find.text(sv.nutritionEnergy), findsNothing);
      expect(find.text(sv.nutritionBasisPerPortion), findsNothing);
      expect(find.textContaining('Beräknat på'), findsNothing);
      expect(find.text(sv.nutritionSource('2026-01-01')), findsOneWidget);
    });

    // Each hidden reason says its own sentence in place of "fill in".
    NutritionSummary fourCountedAnd(NutritionLine extra) => NutritionSummary(
      total: _total,
      basePortions: 4,
      lines: [
        for (final n in ['Mjöl', 'Socker', 'Smör', 'Mjölk']) _counted(n),
        extra,
      ],
    );

    testWidgets('deep-fried says the soaked-up oil is unknown', (tester) async {
      current = () => fourCountedAnd(
        const NutritionLine(
          name: 'olja',
          storageKey: 'olja',
          status: NutritionLineStatus.notIncluded,
          minor: true,
          text: '2 liter olja till fritering',
        ),
      );
      await pumpSection(tester);
      await openSheet(tester);

      expect(find.text(sv.nutritionUnreliableDeepFried), findsOneWidget);
      expect(find.text(sv.nutritionUnreliableBody), findsNothing);
    });

    testWidgets('a brine says its sugar cannot be counted', (tester) async {
      current = () => fourCountedAnd(
        const NutritionLine(
          name: 'ättiksprit',
          storageKey: 'attiksprit',
          food: NutritionFood(
            id: 3,
            name: 'Ättiksprit 12%',
            per100g: NutrientValues(kcal: 20),
          ),
          grams: 100,
          status: NutritionLineStatus.counted,
        ),
      );
      await pumpSection(tester);
      await openSheet(tester);

      expect(find.text(sv.nutritionUnreliableBrine), findsOneWidget);
      expect(find.text(sv.nutritionUnreliableBody), findsNothing);
    });

    testWidgets('an implausible figure asks to check the amounts', (
      tester,
    ) async {
      current = () => NutritionSummary(
        total: const NutrientValues(kcal: 8000),
        basePortions: 1,
        lines: [_counted('Smör')],
      );
      await pumpSection(tester);
      await openSheet(tester);

      expect(find.text(sv.nutritionUnreliableImplausible), findsOneWidget);
      expect(find.text(sv.nutritionUnreliableBody), findsNothing);
    });

    testWidgets('a reliable figure shows the table and no band', (
      tester,
    ) async {
      current = _reliable;
      await pumpSection(tester);
      await openSheet(tester);

      expect(find.text(sv.nutritionUnreliableTitle), findsNothing);
      expect(find.text(sv.nutritionFillInHeading), findsNothing);
      expect(find.text('210 kcal'), findsOneWidget);
    });

    testWidgets('with nothing countable shows the band and no list', (
      tester,
    ) async {
      current = () =>
          const NutritionSummary(total: _total, basePortions: 4, lines: []);
      await pumpSection(tester);
      // No strip to draw, so the button is the way to the sheet.
      expect(find.byKey(const ValueKey('nutrition-strip')), findsNothing);
      await tester.tap(find.text(sv.nutritionButton));
      await tester.pumpAndSettle();

      expect(find.text(sv.nutritionUnreliableTitle), findsOneWidget);
      expect(find.text(sv.nutritionFillInHeading), findsNothing);
    });

    testWidgets('the band is one screen-reader node and the icon is silent', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpSection(tester);
      await openSheet(tester);

      final node = tester.getSemantics(
        find.byKey(const ValueKey('nutrition-unreliable-band')),
      );
      expect(
        node.label,
        contains(sv.nutritionUnreliableTitle),
      );
      expect(node.label, contains(sv.nutritionUnreliableBody));
      var children = 0;
      node.visitChildren((_) {
        children++;
        return true;
      });
      expect(children, 0, reason: 'title and sentence merge into one node');
      expect(
        find.bySemanticsLabel(sv.a11yNutritionPickFoodFor('Saffran')),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('filling in the line swaps the band for the table', (
      tester,
    ) async {
      await pumpSection(tester);
      await openSheet(tester);

      await tester.tap(find.text(sv.nutritionPickFood));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'saffran');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nutrition-food-2')));
      await tester.pumpAndSettle();

      expect(find.text(sv.nutritionUnreliableTitle), findsNothing);
      expect(find.text('210 kcal'), findsOneWidget);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'nutrition-content',
        reason: 'focus must not be left on the button that disappeared',
      );
    });

    testWidgets('does not overflow at 2x text on a 320 dp screen', (
      tester,
    ) async {
      await pumpSection(
        tester,
        textScale: 2.0,
        size: const Size(320, 800),
      );
      expect(tester.takeException(), isNull);

      await openSheet(tester);
      expect(tester.takeException(), isNull);
      expect(find.text(sv.nutritionUnreliableTitle), findsOneWidget);
    });
  });

  group('what is counted about the feature', () {
    late _MockAnalytics analytics;
    late List<(String, Map<String, Object>?)> logged;

    setUp(() {
      analytics = _MockAnalytics();
      logged = [];
      when(
        () => analytics.logEvent(
          name: any(named: 'name'),
          parameters: any(named: 'parameters'),
        ),
      ).thenAnswer((call) async {
        logged.add((
          call.namedArguments[#name] as String,
          call.namedArguments[#parameters] as Map<String, Object>?,
        ));
      });
      AnalyticsService.bindTryLog(() => analytics);
    });

    tearDown(AnalyticsService.unbindTryLog);

    testWidgets('"could not work it out" once, then the filled-in line, with '
        'no recipe text', (tester) async {
      await pumpSection(tester);
      await openSheet(tester);
      await tester.tap(find.text(sv.nutritionPickFood));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'saffran');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nutrition-food-2')));
      await tester.pumpAndSettle();

      expect(logged.map((e) => e.$1), [
        AnalyticsEvents.nutritionUnreliableShown,
        AnalyticsEvents.nutritionRowFilled,
      ]);
      expect(logged.first.$2, {'coverage': 'half_to_80'});
      expect(logged.last.$2, {'kind': 'food'});
    });

    testWidgets('nothing for a recipe whose figure is shown', (tester) async {
      current = _reliable;
      await pumpSection(tester);
      await openSheet(tester);

      expect(logged, isEmpty);
    });
  });

  group('screen reader and contrast', () {
    testWidgets('a table row is read as one unit', (tester) async {
      final handle = tester.ensureSemantics();
      current = _reliable;
      await pumpSection(tester);
      await openSheet(tester);

      expect(
        find.bySemanticsLabel(RegExp('^${sv.nutritionEnergy} .*210')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(sv.nutritionEnergy), findsNothing);
      handle.dispose();
    });

    testWidgets('the picker says who the choice is for', (tester) async {
      await pumpSection(tester);
      await openSheet(tester);
      await tester.tap(find.text(sv.nutritionPickFood));
      await tester.pumpAndSettle();

      expect(find.text(sv.nutritionPickerHint), findsOneWidget);
    });

    testWidgets('filling in the last line is spoken', (tester) async {
      await pumpSection(tester);
      await openSheet(tester);
      await tester.tap(find.text(sv.nutritionPickFood));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'saffran');
      await tester.pumpAndSettle();
      tester.takeAnnouncements();
      await tester.tap(find.byKey(const ValueKey('nutrition-food-2')));
      await tester.pumpAndSettle();

      expect(
        tester.takeAnnouncements().map((a) => a.message),
        containsAll([sv.a11yNutritionBecameReliable, sv.nutritionPickerSaved]),
      );
    });

    for (final (name, theme) in [
      ('light', AppTheme.lightTheme),
      ('dark', AppTheme.darkTheme),
    ]) {
      for (final (state, summary) in [
        ('with figures', _reliable),
        ('without figures', _unreliable),
      ]) {
        testWidgets('text contrast, $name, $state', (tester) async {
          final handle = tester.ensureSemantics();
          current = summary;
          tester.view.physicalSize = const Size(800, 1800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            createLocalizedTestApp(
              wrapInScaffold: false,
              child: Theme(
                data: theme,
                child: Scaffold(
                  body: RecipeNutritionSection(
                    factRow: (link) => link ?? const SizedBox.shrink(),
                    recipe: _recipe(),
                    portions: 4,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          // Measured on the Text widgets themselves: the strip and the table
          // rows carry their own spoken labels, which the stock guideline
          // cannot match to a text and so skips.
          await expectLater(
            tester,
            meetsGuideline(
              _contrastOf(find.byKey(const ValueKey('nutrition-strip'))),
            ),
          );
          await openSheet(tester);
          await expectLater(
            tester,
            meetsGuideline(_contrastOf(find.byType(NutritionSheet))),
          );
          handle.dispose();
        });
      }
    }
  });
}
