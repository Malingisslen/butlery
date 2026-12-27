/// What a tap on a planned dish offers (meny-inkop step 5d): the rows, the
/// move sheet and Ångra after a move.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod_di;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';

import '../../infrastructure/factories/recipe_factory.dart';

class _MockVm extends Mock implements WeeklyMenuPlanViewModel {}

class _FakeEntry extends Fake implements WeeklyMenuPlanEntry {}

void main() {
  late _MockVm vm;
  late WeeklyMenuPlanEntry soppa;
  final calls = <String>[];

  setUpAll(() {
    registerFallbackValue(_FakeEntry());
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
    registerFallbackValue(<BoxSlot, Lunchbox>{});
  });

  setUp(() {
    calls.clear();
    vm = _MockVm();
    when(
      () => vm.guestDishesOfMove(
        any(),
        toDay: any(named: 'toDay'),
        toSlot: any(named: 'toSlot'),
      ),
    ).thenReturn(const []);
    when(() => vm.isAllergenUnsafe(any())).thenReturn(false);
    when(() => vm.isAllergenUnchecked(any())).thenReturn(false);
    soppa = WeeklyMenuPlanEntry.create(
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: 'r-soppa',
      recipeTitle: 'Soppa',
    );
    when(
      () => vm.entriesAt(DayOfWeek.mon, MealSlot.middag),
    ).thenReturn([soppa]);
    when(() => vm.entriesAt(DayOfWeek.mon, MealSlot.lunch)).thenReturn([]);
    when(() => vm.entryTitle(any())).thenReturn('Soppa');
    when(() => vm.boxesMadeFrom(any())).thenReturn(const {});
    when(
      () => vm.moveEntry(
        entryId: any(named: 'entryId'),
        toDay: any(named: 'toDay'),
        toSlot: any(named: 'toSlot'),
        whenShown: any(named: 'whenShown'),
        takingBack: any(named: 'takingBack'),
      ),
    ).thenAnswer((_) async => true);
  });

  Widget host({
    bool family = false,
    DayOfWeek day = DayOfWeek.mon,
    Future<List<Recipe>> Function()? swaps,
  }) => MaterialApp(
    locale: const Locale('sv'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: AppTheme.lightTheme,
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showMealActions(
            context,
            vm: vm,
            day: day,
            slot: MealSlot.middag,
            openPresence: family
                ? (d, s) => calls.add('presence-${d.name}')
                : null,
            openRecipe: (entry) => calls.add(entry.recipeId),
            swapSuggestions: swaps,
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('a household of one sees the dish rows and the swap section', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    await open(tester);

    expect(find.text('Visa receptet'), findsOneWidget);
    expect(find.text('Sök bland alla recept'), findsOneWidget);
    expect(find.text('BYT MOT'), findsOneWidget);
    expect(find.text('Byt rätt'), findsNothing);
    expect(find.text('Flytta'), findsOneWidget);
    expect(find.text('Ta bort'), findsOneWidget);
    expect(find.text('Vilka äter?'), findsNothing);
  });

  testWidgets('a family also sees Vilka äter? and it opens who is eating', (
    tester,
  ) async {
    await tester.pumpWidget(host(family: true));
    await open(tester);
    await tester.tap(find.text('Vilka äter?'));
    await tester.pumpAndSettle();

    expect(calls, ['presence-mon']);
  });

  testWidgets('Visa receptet opens the recipe', (tester) async {
    await tester.pumpWidget(host());
    await open(tester);
    await tester.tap(find.text('Visa receptet'));
    await tester.pumpAndSettle();

    expect(calls, ['r-soppa']);
  });

  testWidgets('a meal with no dish opens nothing', (tester) async {
    await tester.pumpWidget(host(day: DayOfWeek.tue));
    when(() => vm.entriesAt(DayOfWeek.tue, MealSlot.middag)).thenReturn([]);
    await open(tester);

    expect(find.text('Visa receptet'), findsNothing);
  });

  testWidgets('Flytta moves the dish to the chosen day and meal, and Ångra '
      'moves it back', (tester) async {
    await tester.pumpWidget(host());
    await open(tester);
    await tester.tap(find.text('Flytta'));
    await tester.pumpAndSettle();

    final confirm = find.ancestor(
      of: find.text('Flytta'),
      matching: find.bySubtype<ButtonStyleButton>(),
    );
    expect(
      tester.widget<ButtonStyleButton>(confirm).onPressed,
      isNull,
      reason: 'nothing changed yet',
    );
    await tester.tap(find.text('tor'));
    await tester.pump();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Lunch'));
    await tester.pump();
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    verify(
      () => vm.moveEntry(
        entryId: soppa.id,
        toDay: DayOfWeek.thu,
        toSlot: MealSlot.lunch,
        whenShown: true,
      ),
    ).called(1);
    expect(
      find.textContaining('Soppa flyttad till tor, Lunch'),
      findsOneWidget,
    );

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    verify(
      () => vm.moveEntry(
        entryId: soppa.id,
        toDay: DayOfWeek.mon,
        toSlot: MealSlot.middag,
        takingBack: true,
      ),
    ).called(1);
  });

  testWidgets('a move that did not happen shows no receipt and no Ångra', (
    tester,
  ) async {
    when(
      () => vm.moveEntry(
        entryId: any(named: 'entryId'),
        toDay: any(named: 'toDay'),
        toSlot: any(named: 'toSlot'),
        whenShown: any(named: 'whenShown'),
        takingBack: any(named: 'takingBack'),
      ),
    ).thenAnswer((_) async => false);
    await tester.pumpWidget(host());
    await open(tester);
    await tester.tap(find.text('Flytta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('tor'));
    await tester.pump();
    await tester.tap(
      find.ancestor(
        of: find.text('Flytta'),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    await tester.pumpAndSettle();

    verify(
      () => vm.moveEntry(
        entryId: soppa.id,
        toDay: DayOfWeek.thu,
        toSlot: MealSlot.middag,
        whenShown: true,
      ),
    ).called(1);
    expect(find.textContaining('flyttad'), findsNothing);
    expect(find.text('Ångra'), findsNothing);
  });
  testWidgets('Ta bort takes the dish off at once and Ångra puts the same '
      'dish back with the leftovers made from it', (tester) async {
    final boxes = {
      BoxSlots.lunch(DayOfWeek.tue): const Lunchbox(
        source: LunchboxSource.leftovers,
        fromDay: DayOfWeek.mon,
      ),
    };
    var removed = false;
    when(() => vm.boxesMadeFrom(soppa)).thenAnswer(
      (_) => removed ? const {} : boxes,
    );
    when(() => vm.removeEntry(any())).thenAnswer((_) async {
      removed = true;
      return true;
    });
    when(
      () => vm.restoreEntry(any(), lunchboxes: any(named: 'lunchboxes')),
    ).thenAnswer((_) async => true);
    await tester.pumpWidget(host());
    await open(tester);
    await tester.tap(find.text('Ta bort'));
    await tester.pumpAndSettle();

    verify(() => vm.removeEntry(soppa.id)).called(1);
    expect(find.textContaining('Soppa borttagen'), findsOneWidget);

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    verify(() => vm.restoreEntry(soppa, lunchboxes: boxes)).called(1);
  });

  testWidgets('a removal that did not happen shows no receipt and no Ångra', (
    tester,
  ) async {
    when(() => vm.removeEntry(any())).thenAnswer((_) async => false);
    await tester.pumpWidget(host());
    await open(tester);
    await tester.tap(find.text('Ta bort'));
    await tester.pumpAndSettle();

    verify(() => vm.removeEntry(soppa.id)).called(1);
    expect(find.textContaining('borttagen'), findsNothing);
    expect(find.text('Ångra'), findsNothing);
  });

  testWidgets('a tapped suggestion swaps the dish in one save, and Ångra '
      'restores the old one', (tester) async {
    final pasta = RecipeFactory.build(id: 'pasta', title: 'Pasta');
    final replaced = <String>[];
    when(
      () => vm.replaceEntryRecipe(
        entryId: any(named: 'entryId'),
        recipeId: any(named: 'recipeId'),
        recipeTitle: any(named: 'recipeTitle'),
        recipeImageUrl: any(named: 'recipeImageUrl'),
      ),
    ).thenAnswer((inv) async {
      replaced.add(inv.namedArguments[#recipeId] as String);
      return true;
    });
    await tester.pumpWidget(host(swaps: () async => [pasta]));
    await open(tester);

    await tester.tap(find.text('Pasta'));
    await tester.pumpAndSettle();

    expect(replaced, ['pasta']);
    expect(find.textContaining('Soppa bytt mot Pasta'), findsOneWidget);

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    expect(replaced, ['pasta', 'r-soppa']);
  });

  testWidgets('Ångra after a suggestion puts the old dish back with its '
      'swaps', (tester) async {
    const swap = EntryVariant(
      kind: EntryVariantKind.swap,
      ingredientIndex: 0,
      lineHash: 'h',
      chosen: '2 dl havregrädde',
    );
    soppa = soppa.copyWith(variants: const [swap]);
    when(
      () => vm.entriesAt(DayOfWeek.mon, MealSlot.middag),
    ).thenReturn([soppa]);
    final handedBack = <Object?>[];
    when(
      () => vm.replaceEntryRecipe(
        entryId: any(named: 'entryId'),
        recipeId: any(named: 'recipeId'),
        recipeTitle: any(named: 'recipeTitle'),
        recipeImageUrl: any(named: 'recipeImageUrl'),
        variants: any(named: 'variants'),
      ),
    ).thenAnswer((inv) async {
      handedBack.add(inv.namedArguments[#variants]);
      return true;
    });
    final pasta = RecipeFactory.build(id: 'pasta', title: 'Pasta');
    await tester.pumpWidget(host(swaps: () async => [pasta]));
    await open(tester);
    await tester.tap(find.text('Pasta'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    expect(handedBack, [
      const <EntryVariant>[],
      const [swap],
    ]);
  });

  testWidgets('Byt tillbaka to a dish with a tracked allergen is confirmed '
      'first, and Avbryt leaves the dish as it was', (tester) async {
    prod_di.ServiceLocator.initialize(DIContainer());
    addTearDown(prod_di.ServiceLocator.reset);
    final base = RecipeFactory.build(id: 'bread', title: 'Surdegsbröd');
    final bread = Recipe(
      core: base.core.copyWith(
        tagResult: TagResult(
          tags: const {},
          allergenStatus: const {'gluten': TriState.contains},
          dietaryStatus: const {},
          coverage: 1.0,
          generatedAt: DateTime(2026),
        ),
      ),
      type: base.type,
    );
    const swapped = WeeklyMenuPlanEntry(
      id: 'e-swapped',
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: 'r-soppa',
      recipeTitle: 'Soppa',
      previousRecipeId: 'bread',
      previousRecipeTitle: 'Surdegsbröd',
    );
    when(() => vm.resolveForNavigation('bread')).thenReturn(bread);
    var replaced = 0;
    when(
      () => vm.replaceEntryRecipe(
        entryId: any(named: 'entryId'),
        recipeId: any(named: 'recipeId'),
        recipeTitle: any(named: 'recipeTitle'),
        recipeImageUrl: any(named: 'recipeImageUrl'),
      ),
    ).thenAnswer((_) async => ++replaced > 0);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => swapBackWithUndo(context, vm, swapped),
              child: const Text('back'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('back'));
    await tester.pumpAndSettle();

    expect(find.text('Lägg till ändå?'), findsOneWidget);

    await tester.tap(find.text('Avbryt'));
    await tester.pumpAndSettle();

    expect(replaced, 0);
  });

  testWidgets('the sheet names the day, the meal and who eats', (tester) async {
    when(() => vm.eaterCountFor(DayOfWeek.mon, MealSlot.middag)).thenReturn(3);
    await tester.pumpWidget(host(swaps: () async => const []));
    await open(tester);

    expect(find.textContaining('Mån · '), findsOneWidget);
    expect(find.textContaining('3 äter'), findsOneWidget);
  });

  testWidgets('a suggested dish with a tracked allergen is confirmed first, '
      'and Avbryt leaves the dish as it was', (tester) async {
    prod_di.ServiceLocator.initialize(DIContainer());
    addTearDown(prod_di.ServiceLocator.reset);
    final base = RecipeFactory.build(id: 'bread', title: 'Surdegsbröd');
    final bread = Recipe(
      core: base.core.copyWith(
        tagResult: TagResult(
          tags: const {},
          allergenStatus: const {'gluten': TriState.contains},
          dietaryStatus: const {},
          coverage: 1.0,
          generatedAt: DateTime(2026),
        ),
      ),
      type: base.type,
    );
    var replaced = 0;
    when(
      () => vm.replaceEntryRecipe(
        entryId: any(named: 'entryId'),
        recipeId: any(named: 'recipeId'),
        recipeTitle: any(named: 'recipeTitle'),
        recipeImageUrl: any(named: 'recipeImageUrl'),
      ),
    ).thenAnswer((_) async => ++replaced > 0);
    await tester.pumpWidget(host(swaps: () async => [bread]));
    await open(tester);

    await tester.tap(find.text('Surdegsbröd'));
    await tester.pumpAndSettle();

    expect(find.text('Lägg till ändå?'), findsOneWidget);

    await tester.tap(find.text('Avbryt'));
    await tester.pumpAndSettle();

    expect(replaced, 0);
  });
}
