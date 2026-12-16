/// The nutrition sheet's "Ingår inte" rows (BUT-2499), 360 dp wide, light and
/// dark: a reliable figure with a nearest-relative row, an estimated amount
/// and the left-out lines, and the unreliable band with its extra line, the
/// "Fyll i" list and the left-out lines.
///
/// Made and compared on Linux only (linux_golden_helper.dart).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/nutrition/nutrient_values.dart';
import 'package:butlery/services/nutrition/nutrition_service.dart';
import 'package:butlery/services/nutrition/nutrition_summary.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/viewmodels/nutrition_viewmodel.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';

import '../design_states/state_harness.dart';
import 'linux_golden_helper.dart';

class _MockNutritionService extends Mock implements NutritionService {}

const _foodsJson = '''
{"version":"2026-01-01","foods":[
 {"id":1,"name":"Vetemjöl","kcal":340,"fat":1,"satFat":0.2,"carbs":70,"sugar":1,"fiber":3,"protein":10,"salt":0}
]}''';

const _total = NutrientValues(
  kcal: 1600,
  fat: 60,
  satFat: 20,
  carbs: 120,
  sugar: 12,
  fiber: 14,
  protein: 110,
  salt: 6,
);

Recipe _recipe() => Recipe(
  core: RecipeCore(
    id: 'r1',
    title: 'Viltfärsbiffar med rotmos',
    description: '',
    ingredients: const ['500 g viltfärs', '1 gul lök', 'salt'],
    instructions: const [],
    mealType: 'Middag',
    portions: 4,
  ),
  type: RecipeType.personal,
);

const _flour = NutritionFood(
  id: 1,
  name: 'Vetemjöl',
  per100g: NutrientValues(kcal: 340),
);

const _beef = NutritionFood(
  id: 2,
  name: 'Nötfärs',
  per100g: NutrientValues(kcal: 220),
);

const _onion = NutritionFood(
  id: 3,
  name: 'Gul lök',
  per100g: NutrientValues(kcal: 40),
);

const _wine = NutritionFood(
  id: 4,
  name: 'Vitt vin',
  per100g: NutrientValues(kcal: 70),
);

NutritionLine _counted(String name, {NutritionFood food = _flour}) =>
    NutritionLine(
      name: name,
      storageKey: name.toLowerCase(),
      food: food,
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

NutritionSummary _notIncludedSummary() => NutritionSummary(
  total: _total,
  basePortions: 4,
  lines: [
    const NutritionLine(
      name: 'Viltfärs',
      storageKey: 'viltfars',
      food: _beef,
      grams: 500,
      status: NutritionLineStatus.counted,
      relative: true,
    ),
    const NutritionLine(
      name: 'Gul lök, 1 st',
      storageKey: 'gul lok',
      food: _onion,
      grams: 110,
      status: NutritionLineStatus.estimated,
      amount: 1,
      amountUnit: 'st',
      amountSource: NutritionAmountSource.usual,
      enterableUnits: ['g', 'st'],
    ),
    _counted('Potatis'),
    _counted('Morot'),
    _counted('Rotselleri'),
    _counted('Smör'),
    _counted('Grädde'),
    _notIncluded('salt', minor: true),
    _notIncluded('svartpeppar', minor: true),
    _notIncluded('persilja till garnering', minor: true),
  ],
);

NutritionSummary _unreliableSummary() => NutritionSummary(
  total: _total,
  basePortions: 4,
  lines: [
    _counted('Smör'),
    _counted('Grädde'),
    _counted('Potatis'),
    const NutritionLine(
      name: 'Kantareller',
      storageKey: 'kantareller',
      status: NutritionLineStatus.noMatch,
    ),
    const NutritionLine(
      name: 'Vitt vin',
      storageKey: 'vitt vin',
      food: _wine,
      status: NutritionLineStatus.noAmount,
      enterableUnits: ['g', 'dl'],
    ),
    _notIncluded('kycklingbuljong'),
    _notIncluded('krossade tomater'),
    _notIncluded('vitlökspulver'),
    _notIncluded('en näve riven ost'),
    _notIncluded('lite honung'),
  ],
);

const _boundary = ValueKey('nutrition-sheet-boundary');

void main() {
  refuseUpdateOffLinux();

  setUpAll(() async {
    registerFallbackValue(_recipe());
    await loadGoldenFonts();
  });

  for (final mode in [Brightness.light, Brightness.dark]) {
    final modeName = mode == Brightness.dark ? 'dark' : 'light';

    Future<void> pumpSheet(
      WidgetTester tester,
      NutritionSummary summary,
      double height,
    ) async {
      tester.view.physicalSize = Size(360, height);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final service = _MockNutritionService();
      when(() => service.table()).thenAnswer(
        (_) async => NutritionTable.fromJsonStrings(
          foodsJson: _foodsJson,
          matchingJson: '{"ingredients":{}}',
        ),
      );
      when(() => service.summarize(any())).thenAnswer((_) async => summary);
      final vm = NutritionViewModel(
        recipe: _recipe(),
        currentPortions: 4,
        service: service,
      );
      addTearDown(vm.dispose);
      await tester.runAsync(vm.load);
      // A fresh tree, so the ingredients tile starts collapsed again.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        stateApp(
          mode: mode,
          home: Builder(
            builder: (context) => Scaffold(
              backgroundColor: Theme.of(context).colorScheme.surface,
              body: Align(
                alignment: Alignment.topLeft,
                child: RepaintBoundary(
                  key: _boundary,
                  child: ColoredBox(
                    color: Theme.of(context).colorScheme.surface,
                    child: SizedBox(
                      width: 360,
                      height: height,
                      child: NutritionSheet(viewModel: vm),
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

    // The sheet is pumped tall first, its content measured, and pumped again
    // at exactly that height, so the PNG has nothing clipped and no slack.
    Future<void> pumpFitted(
      WidgetTester tester,
      NutritionSummary summary,
      Future<void> Function() prepare,
    ) async {
      await pumpSheet(tester, summary, 2400);
      await prepare();
      final header = tester.getSize(find.byType(ButlerySheetHeader)).height;
      final content = tester
          .getSize(
            find
                .descendant(
                  of: find.byType(SingleChildScrollView),
                  matching: find.byType(Column),
                )
                .first,
          )
          .height;
      // The scroll view's own padding is 16 on each side.
      final fitted = (header + content + 32).ceilToDouble();
      await pumpSheet(tester, summary, fitted);
      await prepare();
    }

    testWidgets(
      'nutrition_sheet_not_included ($modeName)',
      (tester) async {
        Future<void> prepare() async {
          await tester.tap(find.text(sv.nutritionIngredientsHeading));
          await tester.pumpAndSettle();
        }

        await pumpFitted(tester, _notIncludedSummary(), prepare);

        expect(find.text(sv.nutritionNotIncludedHeading), findsOneWidget);
        expect(
          find.text('salt, svartpeppar, persilja till garnering'),
          findsOneWidget,
        );
        expect(find.text(sv.nutritionNotIncludedExplain), findsOneWidget);
        expect(
          find.text(sv.nutritionCoverageWithEstimates(7, 7, 2)),
          findsOneWidget,
        );
        expect(
          find.text(
            '${sv.nutritionCountedAs('Nötfärs')} ${sv.nutritionRelativeMark}',
          ),
          findsOneWidget,
        );
        expect(find.text(sv.nutritionEstimatedAmountBadge), findsOneWidget);

        if (linuxGoldensCompareHere) {
          await expectScreenGolden(
            'goldens/nutrition_sheet_not_included_$modeName.png',
            of: find.byKey(_boundary),
          );
        }
      },
      skip: !(linuxGoldensCompareHere || goldenSmokeRun),
    );

    testWidgets(
      'nutrition_sheet_unreliable_not_included ($modeName)',
      (tester) async {
        await pumpFitted(tester, _unreliableSummary(), () async {});

        expect(find.text(sv.nutritionUnreliableTitle), findsOneWidget);
        expect(find.text(sv.nutritionUnreliableNotIncluded), findsOneWidget);
        expect(find.text(sv.nutritionFillInHeading), findsOneWidget);
        expect(find.text(sv.nutritionEnterAmount), findsOneWidget);
        expect(find.text(sv.nutritionNotIncludedHeading), findsOneWidget);
        expect(find.textContaining('kcal'), findsNothing);

        if (linuxGoldensCompareHere) {
          await expectScreenGolden(
            'goldens/nutrition_sheet_unreliable_not_included_$modeName.png',
            of: find.byKey(_boundary),
          );
        }
      },
      skip: !(linuxGoldensCompareHere || goldenSmokeRun),
    );
  }
}
