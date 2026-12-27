// Klart in cooking mode started from Hem runs the same finish flow as the
// recipe page: the cook is recorded and the one "Hur blev det?" sheet opens.
// The real Mina recept view runs over the golden host; cooking mode itself is
// a stub route that returns its exit.

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/models/menu/week_review.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/cook_event_repository.dart';
import 'package:butlery/services/menu/week_review/week_review_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/cooked_amount.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/views/hem/hem_section.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../views/design_states/state_harness.dart';
import '../../../views/design_states/state_host.dart';
import '../../../views/design_states/state_hosts.dart'
    show registerHostFallbacks;
import '../../../views/design_states/state_runner.dart';
import '../../../views/golden_linux/golden_hosts.dart';

class _MockPantryService extends Mock implements PantryService {}

class _MockWeekReview extends Mock implements WeekReviewService {}

class _MockMarkRef extends Mock implements WeekCookedMarkRef {}

/// The portions the stub cooks, whatever the recipe says.
const _cooked = 7;

final _row = StateRow(
  view: 'mina_recept',
  state: 'DEFAULT',
  drawing: '-',
  evidence: '-',
  host: '-',
  hostFile: '-',
  hostNote: null,
  block288Category: '-',
  ownerNow: null,
);

void main() {
  late MockRecipeCookingService cooking;

  setUpAll(() {
    registerHostFallbacks();
    registerFallbackValue(cookUndoTokenForTest());
  });

  setUp(() {
    cooking = MockRecipeCookingService();
    when(
      () => cooking.markAsCooked(
        any(),
        attendeeMemberIds: any(named: 'attendeeMemberIds'),
        previousLastCookedAt: any(named: 'previousLastCookedAt'),
      ),
    ).thenAnswer((_) async => cookUndoTokenForTest());
  });

  StateHost hemHost({Future<void> Function()? afterBuild}) {
    final base = minaReceptHostWith();
    return StateHost(
      build: (ctx) async {
        final home = await base.build(ctx);
        TestServiceLocator.registerMock<RecipeCookingService>(cooking);
        final analytics = MockAnalyticsService();
        when(
          () => analytics.logRecipeCooked(
            recipeId: any(named: 'recipeId'),
            mealType: any(named: 'mealType'),
            isFirstTime: any(named: 'isFirstTime'),
          ),
        ).thenAnswer((_) async {});
        TestServiceLocator.registerMock<AnalyticsService>(analytics);
        await afterBuild?.call();
        return _CookingModeStub(home: home);
      },
      reach: base.reach,
    );
  }

  Future<void> withHemClock(
    WidgetTester tester,
    Future<void> Function() body,
  ) {
    final start = tester.binding.clock.now();
    return withClock(
      Clock(() => goldenNow.add(tester.binding.clock.now().difference(start))),
      body,
    );
  }

  testWidgets('Klart from Hem records the cook and opens "Hur blev det?"', (
    tester,
  ) async {
    await withHemClock(tester, () async {
      final run = await pumpState(
        tester,
        _row,
        Brightness.light,
        size: const Size(400, 1600),
        host: hemHost(),
      );

      await tester.tap(find.byKey(HemTonightCard.startCookingKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('stub Klart'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));

      verify(
        () => cooking.markAsCooked(
          any(),
          attendeeMemberIds: any(named: 'attendeeMemberIds'),
          previousLastCookedAt: any(named: 'previousLastCookedAt'),
        ),
      ).called(1);
      expect(find.text('Hur blev det?'), findsOneWidget);
      await finishState(tester, run);
    });
  });

  testWidgets('Klart from Hem takes the amount cooking mode ended on', (
    tester,
  ) async {
    await withHemClock(tester, () async {
      final run = await pumpState(
        tester,
        _row,
        Brightness.light,
        size: const Size(400, 1600),
        host: hemHost(),
      );
      final pantry = _MockPantryService();
      when(() => pantry.getAll(any())).thenAnswer(
        (_) async => [
          for (final (name, unit) in const [
            ('Svamp', 'g'),
            ('Pasta', 'g'),
            ('Gul lök', 'st'),
          ])
            PantryItem(
              id: name,
              ingredientName: name,
              quantity: 9000,
              unit: unit,
              location: PantryLocation.pantry,
              addedAt: goldenNow,
            ),
        ],
      );
      TestServiceLocator.registerMock<PantryService>(pantry);

      await tester.tap(find.byKey(HemTonightCard.startCookingKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('stub Klart'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Hoppa över'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));

      expect(find.textContaining('för $_cooked portioner'), findsOneWidget);
      await finishState(tester, run);
    });
  });

  testWidgets(
    'Hem rereads once the household mark is written, and again once Ångra '
    'has taken it off, however late either lands',
    (tester) async {
      await withHemClock(tester, () async {
        var marked = false;
        final mark = Completer<void>();
        final unmark = Completer<void>();
        final ref = _MockMarkRef();
        final review = _MockWeekReview();
        when(() => review.isEnabled).thenReturn(false);
        when(() => review.lateRefusals).thenAnswer((_) => const Stream.empty());
        when(
          () => review.check(
            sundayDinnerCooked: any(named: 'sundayDinnerCooked'),
          ),
        ).thenAnswer((_) async => const WeekReviewNone());
        when(() => review.markCooked(any())).thenAnswer((_) async {
          await mark.future;
          marked = true;
          return ref;
        });
        when(() => review.unmarkCooked(ref)).thenAnswer((_) async {
          await unmark.future;
          marked = false;
        });
        when(
          () => cooking.undoCooked(any()),
        ).thenAnswer((_) async => CookUndoOutcome.undone);
        final run = await pumpState(
          tester,
          _row,
          Brightness.light,
          size: const Size(400, 1600),
          host: hemHost(
            afterBuild: () async {
              TestServiceLocator.registerMock<WeekReviewService>(review);
              final weeks = TestServiceLocator.get<WeeklyMenuPlanService>();
              final read = await weeks.readWeek(goldenNow);
              final plan = read.plan;
              when(() => weeks.readWeek(any())).thenAnswer(
                (_) async => WeeklyMenuPlanRead(
                  plan: WeeklyMenuPlan(
                    id: plan.id,
                    userId: plan.userId,
                    weekStartDate: plan.weekStartDate,
                    entries: plan.entries,
                    createdAt: plan.createdAt,
                    updatedAt: plan.updatedAt,
                    cooked: WeekCookedMarks({
                      if (marked)
                        for (final e in plan.entries) e.id: true,
                    }),
                  ),
                  readFailed: false,
                ),
              );
            },
          ),
        );
        Future<void> settle() async {
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          await tester.pump(const Duration(seconds: 1));
        }

        await tester.tap(find.byKey(HemTonightCard.startCookingKey));
        await tester.pumpAndSettle();
        await tester.tap(find.text('stub Klart'));
        await settle();
        await tester.tap(find.text('Hoppa över'));
        await settle();
        expect(find.byKey(HemTonightCard.startCookingKey), findsOneWidget);
        mark.complete();
        await settle();
        expect(find.byKey(HemTonightCard.startCookingKey), findsNothing);

        await tester.tap(find.text('Ångra'));
        await settle();
        expect(find.byKey(HemTonightCard.startCookingKey), findsNothing);

        unmark.complete();
        await settle();
        expect(find.byKey(HemTonightCard.startCookingKey), findsOneWidget);
        await finishState(tester, run);
      });
    },
  );

  testWidgets('leaving cooking mode without Klart records nothing', (
    tester,
  ) async {
    await withHemClock(tester, () async {
      final run = await pumpState(
        tester,
        _row,
        Brightness.light,
        size: const Size(400, 1600),
        host: hemHost(),
      );

      await tester.tap(find.byKey(HemTonightCard.startCookingKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('stub Avsluta'));
      await tester.pumpAndSettle();

      verifyNever(
        () => cooking.markAsCooked(
          any(),
          attendeeMemberIds: any(named: 'attendeeMemberIds'),
          previousLastCookedAt: any(named: 'previousLastCookedAt'),
        ),
      );
      expect(find.text('Hur blev det?'), findsNothing);
      await finishState(tester, run);
    });
  });
}

/// Hem inside its own navigator whose cooking-mode route is a stub.
class _CookingModeStub extends StatelessWidget {
  const _CookingModeStub({required this.home});

  final Widget home;

  @override
  Widget build(BuildContext context) {
    return Navigator(
      onGenerateRoute: (settings) {
        if (settings.name == Routes.cookingMode) {
          return MaterialPageRoute<Object?>(
            settings: settings,
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(
                      context,
                    ).pop(const CookedAmount(portions: _cooked)),
                    child: const Text('stub Klart'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('stub Avsluta'),
                  ),
                ],
              ),
            ),
          );
        }
        return MaterialPageRoute<void>(builder: (_) => home);
      },
    );
  }
}
