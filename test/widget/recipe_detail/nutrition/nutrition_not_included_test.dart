// BUT-2499: lines the recipe gives no amount for are listed under "Ingår inte"
// instead of counting as missing, a nearest-relative row says so and offers a
// new food, and a recipe that is mostly such lines shows no figure.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/di/service_roles_registration.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/nutrition/nutrition_amount_choice.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/nutrition/nutrient_values.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_service.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_sheet.dart';
import 'package:butlery/views/recipe_detail/nutrition/recipe_nutrition_section.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockNutritionService extends Mock implements NutritionService {}

class _MockUserService extends Mock implements UserService {}

class _FakeChoice extends Fake implements NutritionAmountChoice {}

const _foodsJson = '''
{"version":"2026-01-01","foods":[
 {"id":1,"name":"Vetemjöl","kcal":340,"fat":1,"satFat":0.2,"carbs":70,"sugar":1,"fiber":3,"protein":10,"salt":0}
]}''';

const _flour = NutritionFood(
  id: 1,
  name: 'Vetemjöl',
  per100g: NutrientValues(kcal: 340),
);

const _gos = NutritionFood(
  id: 2,
  name: 'Gös',
  per100g: NutrientValues(kcal: 90),
);

NutritionLine _counted(String name) => NutritionLine(
  name: name,
  storageKey: name.toLowerCase(),
  food: _flour,
  grams: 100,
  status: NutritionLineStatus.counted,
);

NutritionLine _notIncluded(String text, {bool minor = false}) => NutritionLine(
  name: text,
  storageKey: text.toLowerCase(),
  status: NutritionLineStatus.notIncluded,
  minor: minor,
  text: text,
);

NutritionLine _gosRelative({
  NutritionLineStatus status = NutritionLineStatus.counted,
}) => NutritionLine(
  name: 'Gösfilé',
  storageKey: 'gosfile',
  food: _gos,
  grams: 200,
  status: status,
  relative: true,
  amount: status == NutritionLineStatus.estimated ? 200 : null,
  amountUnit: status == NutritionLineStatus.estimated ? 'g' : null,
  amountSource: status == NutritionLineStatus.estimated
      ? NutritionAmountSource.usual
      : null,
  enterableUnits: const ['g', 'kg'],
);

NutritionSummary _summary(List<NutritionLine> lines) => NutritionSummary(
  total: const NutrientValues(kcal: 840, fat: 40, protein: 30),
  basePortions: 4,
  lines: lines,
);

List<NutritionLine> get _fiveCounted => [
  for (final n in ['Mjöl', 'Socker', 'Smör', 'Mjölk', 'Ägg']) _counted(n),
];

Recipe _recipe() => Recipe(
  core: RecipeCore(
    id: 'r1',
    title: 'Fiskgryta',
    description: '',
    ingredients: const ['4 dl mjöl', 'salt'],
    instructions: const [],
    mealType: 'Middag',
    portions: 4,
  ),
  type: RecipeType.personal,
);

void main() {
  final sv = AppLocalizationsSv();
  late _MockNutritionService nutrition;
  late _MockUserService userService;
  late NutritionSummary Function() current;

  setUpAll(() {
    registerFallbackValue(_recipe());
    registerFallbackValue(_FakeChoice());
  });

  setUp(() async {
    await GetIt.instance.reset();
    ServiceLocator.reset();
    nutrition = _MockNutritionService();
    userService = _MockUserService();
    current = () => _summary(_fiveCounted);
    when(() => userService.addListener(any())).thenReturn(null);
    when(() => userService.removeListener(any())).thenReturn(null);
    when(() => userService.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'u1',
        displayName: 'Test',
        email: 't@example.com',
        joinedAt: DateTime(2024, 1, 1),
        lastActiveAt: DateTime(2024, 1, 1),
      ),
    );
    when(() => nutrition.table()).thenAnswer(
      (_) async => NutritionTable.fromJsonStrings(
        foodsJson: _foodsJson,
        matchingJson: '{"ingredients":{}}',
      ),
    );
    when(() => nutrition.summarize(any())).thenAnswer((_) async => current());
    when(() => nutrition.setAmount(any(), any())).thenAnswer((_) async {});
    when(() => nutrition.setChoice(any(), any())).thenAnswer((_) async {});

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
    Size size = const Size(800, 2400),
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
                factRow: (fact) => fact,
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
    // With the calories shown they are the way to the sheet; there is no button too.
    final fact = find.byKey(const ValueKey('nutrition-fact'));
    await tester.tap(
      fact.evaluate().isEmpty ? find.text(sv.nutritionButton) : fact,
    );
    await tester.pumpAndSettle();
  }

  Future<void> openIngredients(WidgetTester tester) async {
    await tester.ensureVisible(find.text(sv.nutritionIngredientsHeading));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.nutritionIngredientsHeading));
    await tester.pumpAndSettle();
  }

  group('the "Ingår inte" section', () {
    final notIncluded = [
      _notIncluded('Salt', minor: true),
      _notIncluded('Persilja till garnering', minor: true),
      _notIncluded('GI-mjöl'),
    ];

    testWidgets('lists the lines as the recipe writes them, in a reliable '
        'figure, with the explanation', (tester) async {
      current = () => _summary([..._fiveCounted, ...notIncluded]);
      await pumpSection(tester);
      await openSheet(tester);

      // Premise: the figure is shown, so this is the table layout.
      expect(find.text(sv.nutritionUnreliableTitle), findsNothing);
      expect(find.text(sv.nutritionNotIncludedHeading), findsOneWidget);
      // First letter lowercased, except a word whose second letter is capital.
      expect(
        find.text('salt, persilja till garnering, GI-mjöl'),
        findsOneWidget,
      );
      expect(find.text(sv.nutritionNotIncludedExplain), findsOneWidget);
      // Not counted and not missing: nothing to fill in.
      expect(find.text(sv.nutritionPickFood), findsNothing);
      expect(find.text(sv.nutritionEnterAmount), findsNothing);
    });

    testWidgets('has no section when nothing is left out', (tester) async {
      await pumpSection(tester);
      await openSheet(tester);

      expect(
        find.descendant(
          of: find.byType(NutritionSheet),
          matching: find.text('210 kcal'),
        ),
        findsOneWidget,
      );
      expect(find.text(sv.nutritionNotIncludedHeading), findsNothing);
    });

    testWidgets('the heading is a screen-reader header', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        current = () => _summary([..._fiveCounted, ...notIncluded]);
        await pumpSection(tester);
        await openSheet(tester);

        final node = tester.getSemantics(
          find.bySemanticsLabel(RegExp('^${sv.nutritionNotIncludedHeading}')),
        );
        expect(node.flagsCollection.isHeader, isTrue);
      } finally {
        handle.dispose();
      }
    });

    testWidgets('is shown under the band when the figure is unreliable', (
      tester,
    ) async {
      current = () =>
          _summary([_counted('Mjöl'), _notIncluded('Kycklingbuljong')]);
      await pumpSection(tester);
      await openSheet(tester);

      expect(find.text(sv.nutritionUnreliableTitle), findsOneWidget);
      expect(find.text(sv.nutritionNotIncludedHeading), findsOneWidget);
      expect(find.text('kycklingbuljong'), findsOneWidget);
      expect(find.textContaining('kcal'), findsNothing);
    });
  });

  group('the band', () {
    testWidgets('says many ingredients lack an amount when too much is left '
        'out', (tester) async {
      current = () =>
          _summary([_counted('Mjöl'), _notIncluded('Kycklingbuljong')]);
      await pumpSection(tester);
      await openSheet(tester);

      expect(find.text(sv.nutritionUnreliableNotIncluded), findsOneWidget);
    });

    testWidgets('does not say it when the figure is withheld for another '
        'reason', (tester) async {
      current = () => _summary([
        ..._fiveCounted,
        const NutritionLine(
          name: 'Saffran',
          storageKey: 'saffran',
          status: NutritionLineStatus.noMatch,
        ),
        const NutritionLine(
          name: 'Drakfrukt',
          storageKey: 'drakfrukt',
          status: NutritionLineStatus.noMatch,
        ),
        _notIncluded('Kycklingbuljong'),
      ]);
      expect(current().isReliable, isFalse);
      expect(current().tooMuchNotIncluded, isFalse);
      await pumpSection(tester);
      await openSheet(tester);

      expect(find.text(sv.nutritionUnreliableTitle), findsOneWidget);
      expect(find.text(sv.nutritionUnreliableNotIncluded), findsNothing);
    });
  });

  group('the calories', () {
    testWidgets('says it could not be worked out when most of the recipe has '
        'no amount', (tester) async {
      current = () => _summary([_notIncluded('Kycklingbuljong')]);
      expect(current().countableLines, 0);
      await pumpSection(tester);

      expect(find.text(sv.nutritionButton), findsOneWidget);
      expect(find.textContaining('kcal'), findsNothing);
    });

    testWidgets('is gone when only salt and herbs have no amount', (
      tester,
    ) async {
      current = () => _summary([_notIncluded('Salt', minor: true)]);
      expect(current().countableLines, 0);
      expect(current().tooMuchNotIncluded, isFalse);
      await pumpSection(tester);

      expect(find.byKey(const ValueKey('nutrition-fact')), findsNothing);
    });
  });

  group('a line counted as a nearest relative', () {
    testWidgets('says what it was counted as and that it is an estimate', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        current = () => _summary([..._fiveCounted, _gosRelative()]);
        await pumpSection(tester);
        await openSheet(tester);
        await openIngredients(tester);

        expect(
          find.text(
            '${sv.nutritionCountedAs('Gös')} ${sv.nutritionRelativeMark}',
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(sv.a11yNutritionCountedAsRelative('Gös')),
          findsOneWidget,
        );
        // Only the relative row carries the mark; the five plain ones do not.
        expect(find.textContaining(sv.nutritionRelativeMark), findsOneWidget);
      } finally {
        handle.dispose();
      }
    });

    testWidgets('a weight counted without its bones is marked the same way', (
      tester,
    ) async {
      current = () => _summary([
        ..._fiveCounted,
        const NutritionLine(
          name: 'Hel kyckling',
          storageKey: 'hel_kyckling',
          food: _gos,
          grams: 884,
          edibleShare: 0.68,
          status: NutritionLineStatus.counted,
        ),
      ]);
      await pumpSection(tester);
      await openSheet(tester);
      await openIngredients(tester);

      expect(
        find.text(
          '${sv.nutritionCountedAs('Gös')} ${sv.nutritionRelativeMark}',
        ),
        findsOneWidget,
      );
    });

    testWidgets('Ändra opens the food picker, not the amount sheet, even when '
        'the amount is estimated too', (tester) async {
      current = () => _summary([
        ..._fiveCounted,
        _gosRelative(
          status: NutritionLineStatus.estimated,
        ),
      ]);
      await pumpSection(tester);
      await openSheet(tester);
      await openIngredients(tester);
      // Premise: the amount is estimated as well, so the old rule would have
      // sent this line to the amount sheet.
      expect(find.text(sv.nutritionEstimatedAmountBadge), findsOneWidget);

      await tester.tap(
        find.widgetWithText(TextButton, sv.nutritionChange).last,
      );
      await tester.pumpAndSettle();

      expect(find.text(sv.nutritionPickerTitle('Gösfilé')), findsOneWidget);
      expect(find.text(sv.nutritionAmountFieldLabel), findsNothing);
    });

    testWidgets('control: an estimated amount on a plain food still opens the '
        'amount sheet', (tester) async {
      current = () => _summary([
        ..._fiveCounted,
        const NutritionLine(
          name: 'Salt',
          storageKey: 'salt',
          food: _flour,
          grams: 6,
          status: NutritionLineStatus.estimated,
          amount: 1,
          amountUnit: 'tsk',
          amountSource: NutritionAmountSource.usual,
          enterableUnits: ['g', 'kg'],
        ),
      ]);
      await pumpSection(tester);
      await openSheet(tester);
      await openIngredients(tester);

      await tester.tap(
        find.widgetWithText(TextButton, sv.nutritionChange).last,
      );
      await tester.pumpAndSettle();

      expect(find.text(sv.nutritionAmountFieldLabel), findsOneWidget);
      expect(find.text(sv.nutritionPickerTitle('Salt')), findsNothing);
    });
  });

  group('large text on a narrow screen', () {
    testWidgets('the table layout with a relative row and the "Ingår inte" '
        'list does not overflow at 2x on 320 dp', (tester) async {
      current = () => _summary([
        ..._fiveCounted,
        _gosRelative(status: NutritionLineStatus.estimated),
        _notIncluded('Salt', minor: true),
        _notIncluded('Persilja, hackad, till garnering', minor: true),
        _notIncluded('Mycket lång ingrediensrad utan mängd'),
      ]);
      await pumpSection(tester, textScale: 2.0, size: const Size(320, 800));
      expect(tester.takeException(), isNull);
      await openSheet(tester);
      expect(tester.takeException(), isNull);
      await openIngredients(tester);

      await tester.ensureVisible(find.textContaining(sv.nutritionRelativeMark));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining(sv.nutritionRelativeMark), findsOneWidget);
      await tester.ensureVisible(find.text(sv.nutritionNotIncludedHeading));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(sv.nutritionNotIncludedHeading), findsOneWidget);
    });

    testWidgets('the unreliable band with its extra line does not overflow '
        'at 2x on 320 dp', (tester) async {
      current = () =>
          _summary([_counted('Mjöl'), _notIncluded('Kycklingbuljong')]);
      await pumpSection(tester, textScale: 2.0, size: const Size(320, 800));
      await openSheet(tester);

      expect(tester.takeException(), isNull);
      expect(find.text(sv.nutritionUnreliableNotIncluded), findsOneWidget);
      expect(find.text(sv.nutritionNotIncludedHeading), findsOneWidget);
    });
  });
}
