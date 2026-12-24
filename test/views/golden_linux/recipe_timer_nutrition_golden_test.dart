/// Step timers and the thin nutrition line on the recipe page, 360 dp wide,
/// light and dark: the chip as a running, a paused and a finished timer, the
/// small clock in the corner, and the one-line nutrition strip.
///
/// Made and compared on Linux only (linux_golden_helper.dart).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/di/service_roles_registration.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/cooking/step_timer_service.dart';
import 'package:butlery/services/nutrition/nutrient_values.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_service.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/views/recipe_detail/nutrition/recipe_nutrition_section.dart';
import 'package:butlery/widgets/cooking/inline_timer_text.dart';
import 'package:butlery/widgets/recipe/recipe_step_row.dart';
import 'package:butlery/widgets/recipe/recipe_step_timer.dart';

import '../design_states/state_harness.dart';
import 'linux_golden_helper.dart';

class _MockNutritionService extends Mock implements NutritionService {}

class _MockUserService extends Mock implements UserService {}

const _foodsJson = '''
{"version":"2026-01-01","foods":[
 {"id":1,"name":"Vetemjöl","kcal":340,"fat":1,"satFat":0.2,"carbs":70,"sugar":1,"fiber":3,"protein":10,"salt":0},
 {"id":2,"name":"Saffran, kryddor","kcal":310,"fat":6,"satFat":1,"carbs":65,"sugar":0,"fiber":4,"protein":11,"salt":0.1}
]}''';

NutritionTable _table() => NutritionTable.fromJsonStrings(
  foodsJson: _foodsJson,
  matchingJson: '{"ingredients":{}}',
);

Recipe _recipe({int? portions = 4}) => Recipe(
  core: RecipeCore(
    id: 'r1',
    title: 'Safranbullar',
    description: '',
    ingredients: const ['4 dl mjöl', '1 g saffran'],
    instructions: const [],
    mealType: 'Fika',
    portions: portions,
  ),
  type: RecipeType.personal,
);

const _flour = NutritionFood(
  id: 1,
  name: 'Vetemjöl',
  per100g: NutrientValues(kcal: 340),
);

const _saffron = NutritionFood(
  id: 2,
  name: 'Saffran',
  per100g: NutrientValues(kcal: 310),
);

NutritionSummary _summary({int? portions = 4}) => NutritionSummary(
  total: const NutrientValues(
    kcal: 840,
    fat: 40,
    satFat: 10,
    carbs: 80,
    sugar: 8,
    fiber: 6,
    protein: 30,
    salt: 2,
  ),
  basePortions: portions,
  lines: const [
    NutritionLine(
      name: 'Mjöl',
      storageKey: 'mjol',
      food: _flour,
      grams: 240,
      status: NutritionLineStatus.counted,
    ),
    NutritionLine(
      name: 'Saffran',
      storageKey: 'saffran',
      food: _saffron,
      grams: 1,
      status: NutritionLineStatus.counted,
    ),
  ],
);

UserProfile _profile({required bool strip}) => UserProfile(
  uid: 'u1',
  displayName: 'Test',
  email: 't@example.com',
  joinedAt: DateTime(2024, 1, 1),
  lastActiveAt: DateTime(2024, 1, 1),
  showNutritionStrip: strip,
);

const _chipsBoundary = ValueKey('recipe-timer-chips-boundary');
const _clockBoundary = ValueKey('recipe-timer-clock-boundary');
const _stripBoundary = ValueKey('recipe-nutrition-strip-boundary');

Widget _stepRow(String text, TimerChipView? chip, {bool active = false}) =>
    RecipeStepRow(
      text: text,
      isDone: false,
      isActive: active,
      onToggle: () {},
      onTimerTap: (_) {},
      timerChip: chip,
    );

void main() {
  refuseUpdateOffLinux();

  setUpAll(() async {
    registerFallbackValue(_recipe());
    await loadGoldenFonts();
  });

  for (final mode in [Brightness.light, Brightness.dark]) {
    final modeName = mode == Brightness.dark ? 'dark' : 'light';

    Future<void> size(WidgetTester tester, double height) async {
      tester.view.physicalSize = Size(360, height);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
    }

    testWidgets(
      'recipe_timer_chips ($modeName)',
      (tester) async {
        await size(tester, 360);
        await tester.pumpWidget(
          stateApp(
            mode: mode,
            home: Builder(
              builder: (context) => Scaffold(
                backgroundColor: Theme.of(context).colorScheme.surface,
                body: Align(
                  alignment: Alignment.topLeft,
                  child: RepaintBoundary(
                    key: _chipsBoundary,
                    child: SizedBox(
                      width: 360,
                      child: Column(
                        children: [
                          _stepRow('Låt koka i 5 minuter.', null),
                          _stepRow(
                            'Låt koka i 5 minuter.',
                            const TimerChipView(
                              label: '3:12',
                              mode: TimerChipMode.running,
                              progress: 0.36,
                            ),
                            active: true,
                          ),
                          _stepRow(
                            'Grädda i 20 minuter.',
                            const TimerChipView(
                              label: 'Pausad 14:05',
                              mode: TimerChipMode.paused,
                              progress: 0.3,
                            ),
                          ),
                          _stepRow(
                            'Vila i 10 minuter.',
                            const TimerChipView(
                              label: 'Klart',
                              mode: TimerChipMode.finished,
                              progress: 1,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('3:12'), findsOneWidget);

        if (linuxGoldensCompareHere) {
          await expectScreenGolden(
            'goldens/recipe_timer_chips_$modeName.png',
            of: find.byKey(_chipsBoundary),
          );
        }
      },
      skip: !(linuxGoldensCompareHere || goldenSmokeRun),
    );

    testWidgets(
      'recipe_timer_clock ($modeName)',
      (tester) async {
        await size(tester, 120);
        final timers = StepTimerService();
        timers.startTimer(
          id: recipeStepTimerId('r1', 2),
          duration: const Duration(minutes: 5),
          label: 'Låt koka i 5 minuter.',
        );
        await tester.pumpWidget(
          stateApp(
            mode: mode,
            home: Builder(
              builder: (context) => Scaffold(
                backgroundColor: Theme.of(context).colorScheme.surface,
                body: RepaintBoundary(
                  key: _clockBoundary,
                  child: RecipeTimerClockHost(
                    recipeId: 'r1',
                    service: timers,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(find.text('Steg 3'), findsOneWidget);

        if (linuxGoldensCompareHere) {
          await expectScreenGolden(
            'goldens/recipe_timer_clock_$modeName.png',
            of: find.byKey(_clockBoundary),
          );
        }
        await tester.pumpWidget(const SizedBox());
        timers.dispose();
      },
      skip: !(linuxGoldensCompareHere || goldenSmokeRun),
    );

    group('nutrition strip ($modeName)', () {
      late _MockNutritionService nutrition;
      late _MockUserService userService;

      setUp(() async {
        await GetIt.instance.reset();
        ServiceLocator.reset();
        nutrition = _MockNutritionService();
        userService = _MockUserService();
        when(() => userService.addListener(any())).thenReturn(null);
        when(() => userService.removeListener(any())).thenReturn(null);
        when(() => userService.currentUserProfile).thenReturn(
          _profile(strip: true),
        );
        when(() => nutrition.table()).thenAnswer((_) async => _table());
        when(() => nutrition.summarize(any())).thenAnswer(
          (_) async => _summary(),
        );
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

      testWidgets(
        'recipe_nutrition_strip ($modeName)',
        (tester) async {
          await size(tester, 220);
          await tester.pumpWidget(
            stateApp(
              mode: mode,
              home: Builder(
                builder: (context) => Scaffold(
                  backgroundColor: Theme.of(context).colorScheme.surface,
                  body: Align(
                    alignment: Alignment.topLeft,
                    child: RepaintBoundary(
                      key: _stripBoundary,
                      child: SizedBox(
                        width: 360,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: RecipeNutritionSection(
                              factRow: (link) =>
                                  link ?? const SizedBox.shrink(),
                              recipe: _recipe(),
                              portions: 2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('nutrition-strip')), findsOneWidget);

          if (linuxGoldensCompareHere) {
            await expectScreenGolden(
              'goldens/recipe_nutrition_strip_$modeName.png',
              of: find.byKey(_stripBoundary),
            );
          }
        },
        skip: !(linuxGoldensCompareHere || goldenSmokeRun),
      );
    });
  }
}
