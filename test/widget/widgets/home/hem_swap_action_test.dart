// "Byt rätt" on Hem: Ångra must tell the user when it could not put the
// earlier dish back, instead of leaving them thinking it did.

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/widgets/home/hem_swap_action.dart';

import '../../../infrastructure/builders/recipe_builder.dart';

final _now = DateTime(2026, 7, 9, 18);

const _planned = 'Krämig svamppasta med timjan';
const _swappedTo = 'Snabb pasta';

Recipe _recipe(String id, String title) =>
    (RecipeBuilder()
          ..id = id
          ..title = title
          ..timeMinutes = 30
          ..portions = 4)
        .build();

/// A real [HemViewModel] whose dish write answers from [writes], one answer
/// per call: the swap first, then Ångra.
Future<HemViewModel> _vm(List<Future<HemDishWrite> Function()> writes) async {
  var call = 0;
  final plan = WeeklyMenuPlan.empty(userId: 'u1', date: _now).copyWith(
    entries: [
      WeeklyMenuPlanEntry.create(
        day: DayOfWeek.thu,
        slot: MealSlot.middag,
        recipeId: 'r1',
        recipeTitle: _planned,
      ),
    ],
  );
  final vm = HemViewModel(
    readWeek: (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
    recipeById: (id) => id == 'r1' ? _recipe('r1', _planned) : null,
    pantryIngredientIds: () async => const {},
    isOnline: () => true,
    library: () => [_recipe('r1', _planned), _recipe('r2', _swappedTo)],
    householdPrefs: () async => UserAllergenPreferences.none,
    replaceDish: (_) => writes[call++](),
  );
  await withClock(Clock.fixed(_now), vm.load);
  return vm;
}

Future<void> _swapAndUndo(WidgetTester tester, HemViewModel vm) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      locale: const Locale('sv'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => swapPlannedHemDish(context, vm),
            child: const Text('Byt rätt'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Byt rätt'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  // Premise: the swap itself went through and offers Ångra.
  expect(find.text('$_planned bytt mot $_swappedTo'), findsOneWidget);
  await tester.tap(find.text('Ångra'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('Ångra whose dish write fails says the week was not saved', (
    tester,
  ) async {
    final vm = await _vm([
      () async => HemDishWrite.saved,
      () async => throw Exception('write refused'),
    ]);
    addTearDown(vm.dispose);

    await _swapAndUndo(tester, vm);

    expect(find.text('Veckan kunde inte sparas.'), findsOneWidget);
  });

  testWidgets('Ångra that cannot read the week says so', (tester) async {
    final vm = await _vm([
      () async => HemDishWrite.saved,
      () async => HemDishWrite.readFailed,
    ]);
    addTearDown(vm.dispose);

    await _swapAndUndo(tester, vm);

    expect(
      find.text('Kunde inte läsa in veckan – försök igen'),
      findsOneWidget,
    );
    expect(find.text('Veckan kunde inte sparas.'), findsNothing);
  });

  testWidgets('Ångra that writes the dish back shows no failure', (
    tester,
  ) async {
    final vm = await _vm([
      () async => HemDishWrite.saved,
      () async => HemDishWrite.saved,
    ]);
    addTearDown(vm.dispose);

    await _swapAndUndo(tester, vm);

    expect(find.text('Veckan kunde inte sparas.'), findsNothing);
    expect(
      find.text('Kunde inte läsa in veckan – försök igen'),
      findsNothing,
    );
  });
}
