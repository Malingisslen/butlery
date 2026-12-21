/// The dish sheet's "Byt tillbaka" row and the allergen line it sits under.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod_di;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';

import '../../infrastructure/factories/recipe_factory.dart';

class _MockVm extends Mock implements WeeklyMenuPlanViewModel {}

class _FakeEntry extends Fake implements WeeklyMenuPlanEntry {}

void main() {
  late _MockVm vm;
  final l10n = AppLocalizationsSv();
  const swapped = WeeklyMenuPlanEntry(
    id: 'e-swapped',
    day: DayOfWeek.mon,
    slot: MealSlot.middag,
    recipeId: 'r-soppa',
    recipeTitle: 'Soppa',
    previousRecipeId: 'bread',
    previousRecipeTitle: 'Surdegsbröd',
  );

  setUpAll(() {
    registerFallbackValue(_FakeEntry());
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
  });

  setUp(() {
    prod_di.ServiceLocator.initialize(DIContainer());
    addTearDown(prod_di.ServiceLocator.reset);
    vm = _MockVm();
    when(() => vm.isAllergenUnsafe(any())).thenReturn(true);
    when(() => vm.isAllergenUnchecked(any())).thenReturn(false);
    when(() => vm.entryTitle(any())).thenReturn('Soppa');
    when(() => vm.boxesMadeFrom(any())).thenReturn(const {});
    when(() => vm.eaterCountFor(any(), any())).thenReturn(null);
  });

  Future<void> openSheet(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showEntryActions(
                context,
                vm: vm,
                entry: swapped,
                openRecipe: (_) {},
                swapSuggestions: () async => const [],
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('a loaded previous dish gets a Byt tillbaka row that swaps '
      'it back, under the allergen line', (tester) async {
    when(
      () => vm.resolveForNavigation('bread'),
    ).thenReturn(RecipeFactory.build(id: 'bread', title: 'Surdegsbröd'));
    final replaced = <String>[];
    when(
      () => vm.replaceEntryRecipe(
        entryId: any(named: 'entryId'),
        recipeId: any(named: 'recipeId'),
        recipeTitle: any(named: 'recipeTitle'),
        recipeImageUrl: any(named: 'recipeImageUrl'),
      ),
    ).thenAnswer((i) async {
      replaced.add(i.namedArguments[#recipeId] as String);
      return true;
    });
    await openSheet(tester);

    expect(find.text(l10n.menuAllergenUnsafeAtMeal), findsOneWidget);
    expect(find.text('Byt tillbaka till Surdegsbröd'), findsOneWidget);

    await tester.tap(find.text('Byt tillbaka till Surdegsbröd'));
    await tester.pumpAndSettle();

    expect(replaced, ['bread']);
  });

  testWidgets('a previous dish that is not loaded offers no Byt tillbaka', (
    tester,
  ) async {
    when(() => vm.resolveForNavigation('bread')).thenReturn(null);
    await openSheet(tester);

    expect(find.text(l10n.menuAllergenUnsafeAtMeal), findsOneWidget);
    expect(find.textContaining('Byt tillbaka'), findsNothing);
  });
}
