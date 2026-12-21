/// Hem mounts "Hur gick veckan" (hushållet del 8) under the Ikväll card,
/// and also when the week has no dish to show. The card's own behaviour is
/// in week_review_test.dart; this pins only that Hem draws it.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/week_review/week_review_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/views/hem/hem_not_tonight.dart';
import 'package:butlery/views/hem/hem_section.dart';

import '../../../infrastructure/builders/recipe_builder.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../views/helpers/view_test_helpers.dart';
import 'week_review_test_data.dart';

class _MockService extends Mock implements WeekReviewService {}

// Thursday 9 July 2026 at 18:00.
final _now = DateTime(2026, 7, 9, 18);

Recipe _recipe() =>
    (RecipeBuilder()
          ..id = 'r1'
          ..title = 'Krämig svamppasta med timjan'
          ..timeMinutes = 45
          ..portions = 4)
        .build();

Future<HemViewModel> _vm({required bool withDinner}) async {
  var plan = WeeklyMenuPlan.empty(userId: 'u1', date: _now).copyWith(
    entries: [
      if (withDinner)
        WeeklyMenuPlanEntry.create(
          day: DayOfWeek.thu,
          slot: MealSlot.middag,
          recipeId: 'r1',
          recipeTitle: 'Krämig svamppasta med timjan',
        ),
    ],
  );
  final vm = HemViewModel(
    readWeek: (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
    recipeById: (id) => id == 'r1' ? _recipe() : null,
    pantryIngredientIds: () async => <String>{},
    isOnline: () => true,
    library: () => const [],
    householdPrefs: () async => UserAllergenPreferences.none,
    replaceDish: (_) async => HemDishWrite.saved,
    moveDinner: (move) async {
      plan = plan.copyWith(
        entries: [
          for (final e in plan.entries)
            if (e.id == move.entryId) e.copyWith(day: move.to) else e,
        ],
      );
      return HemDishWrite.saved;
    },
    moveEnabled: () => true,
    isAdult: () => true,
  );
  await withClock(Clock.fixed(_now), vm.load);
  return vm;
}

Widget _app(HemViewModel vm) => MaterialApp(
  theme: AppTheme.lightTheme,
  locale: const Locale('sv'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(
    body: CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: HemSection(
            viewModel: vm,
            now: _now,
            firstName: 'Malin',
            libraryEmpty: false,
            isOnline: true,
            onStartCooking: (_) {},
            onOpenMenu: () {},
          ),
        ),
      ],
    ),
  ),
);

void main() {
  late StreamController<String> refusals;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await ViewTestHelpers.setupViewTestEnvironment();
    refusals = StreamController<String>.broadcast();
    final service = _MockService();
    when(() => service.isEnabled).thenReturn(true);
    when(() => service.lateRefusals).thenAnswer((_) => refusals.stream);
    when(
      () => service.check(sundayDinnerCooked: any(named: 'sundayDinnerCooked')),
    ).thenAnswer((_) async => weekReviewTestCard());
    TestServiceLocator.registerSingleton<WeekReviewService>(service);
  });

  tearDown(() async {
    await refusals.close();
    await TestServiceLocator.reset();
    await ViewTestHelpers.teardownViewTestEnvironment();
  });

  testWidgets('under the Ikväll card', (tester) async {
    final vm = await _vm(withDinner: true);
    addTearDown(vm.dispose);
    await tester.pumpWidget(_app(vm));
    await tester.pump();
    expect(vm.hero, isNotNull);
    expect(find.text('Hur gick veckan?'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Hur gick veckan?')).dy,
      greaterThan(
        tester.getBottomLeft(find.byKey(HemTonightCard.cardKey)).dy,
      ),
    );
  });

  testWidgets('with the moved-dinner band due too, the place under Ikväll '
      'holds the band only', (tester) async {
    final vm = await _vm(withDinner: true);
    addTearDown(vm.dispose);
    await withClock(Clock.fixed(_now), () async {
      await tester.pumpWidget(_app(vm));
      await tester.pump();
      expect(find.text('Hur gick veckan?'), findsOneWidget);

      await tester.tap(find.byKey(HemTonightCard.notTonightKey));
      await tester.pumpAndSettle();

      expect(find.byKey(HemDinnerMovedBand.bandKey), findsOneWidget);
      expect(find.text('Hur gick veckan?'), findsNothing);
    });
  });

  testWidgets('when the week has no dish to show', (tester) async {
    final vm = await _vm(withDinner: false);
    addTearDown(vm.dispose);
    await tester.pumpWidget(_app(vm));
    await tester.pump();
    expect(vm.status, HemPlanStatus.ready);
    expect(vm.hero, isNull);
    expect(find.text('Hur gick veckan?'), findsOneWidget);
  });
}
