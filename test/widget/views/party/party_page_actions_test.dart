/// BUT-2546: what is done from the party's page: adding through the search and
/// the suggestions, moving the party to another day, and Ångra after it was
/// taken away.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/views/party/party_dinner_view.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/own_preferences_stub.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/party_fixtures.dart';
import '../../../test_support/party_week_harness.dart';
import '../../../test_support/week_wish_fixtures.dart';

class _Recipes extends Mock implements RecipeListViewModel {}

const _sat = DayOfWeek.sat;
const _sun = DayOfWeek.sun;
const _freeLine = 'Nötfri enligt ingredienslistorna';

Recipe _dessert(String id, TriState nuts) =>
    wishRecipe(id, nuts: nuts, mealType: 'Dessert');

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  /// The recipes the search and the suggestions can find.
  void library(List<Recipe> recipes) {
    for (final r in recipes) {
      partyRecipes.putIfAbsent(r.id, () => r);
    }
    final service = MockUnifiedRecipeService()
      ..setRecipeState(recipes: recipes, isInitialized: true);
    TestServiceLocator.registerSingleton<UnifiedRecipeService>(service);
    final list = _Recipes();
    when(() => list.isLoading).thenReturn(false);
    when(() => list.hasError).thenReturn(false);
    when(() => list.recipes).thenReturn(recipes);
    when(() => list.allMatching).thenReturn(recipes);
    TestServiceLocator.registerSingleton<RecipeListViewModel>(list);
    // A household that tracks nothing and takes unknown dishes, so only the
    // guests' needs can keep a dish out.
    final user = MockUserService();
    stubOwnPreferences(user, partyHousehold, useHouseholdAllergens: false);
    TestServiceLocator.registerSingleton<OwnProfileReader>(user);
  }

  /// The page pushed from a screen under it, as the app opens it.
  Future<PartyWeek> open(WidgetTester tester, WeeklyMenuPlan plan) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final week = PartyWeek(plan);
    addTearDown(week.dispose);
    await week.load();
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => openPartyPage(
              context,
              vm: week.vm,
              day: _sat,
              household: null,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return week;
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> addSide(WidgetTester tester, String recipeId) async {
    await tap(tester, find.byKey(const ValueKey('party-add-side')));
    await tap(tester, find.byKey(ValueKey(recipeId)));
    await tap(tester, find.text('Lägg till (1)'));
  }

  Iterable<String> sides(PartyWeek week) => week.stored
      .partyExtrasOn(_sat)
      .where((e) => e.course == PartyCourse.side)
      .map((e) => e.recipeId);

  group('adding through the search', () {
    testWidgets('a dish with what a guest avoids is asked about, and no adds '
        'nothing', (tester) async {
      library([nutDish]);
      final week = await open(tester, saturdayParty(needs: nutFree));

      await addSide(tester, 'nut');
      expect(find.text('Lägg till ändå?'), findsOneWidget);
      expect(find.textContaining('nut innehåller'), findsOneWidget);
      expect(week.saves, 0);

      await tap(tester, find.text('Avbryt'));

      expect(sides(week), isEmpty);
      expect(week.saves, 0);
      expect(find.text(_freeLine), findsOneWidget);
    });

    testWidgets(
      'a dish nobody has checked is added but never said to be free',
      (
        tester,
      ) async {
        library([unknownDish]);
        await open(tester, saturdayParty(needs: nutFree));
        expect(find.text(_freeLine), findsOneWidget);

        await addSide(tester, 'unknown');

        expect(find.text('Ej kontrollerat'), findsOneWidget);
        expect(find.textContaining('enligt ingredienslistorna'), findsNothing);
      },
    );

    testWidgets(
      'such a dish added anyway is marked, and the party is no longer '
      'said to be free',
      (tester) async {
        library([nutDish]);
        final week = await open(tester, saturdayParty(needs: nutFree));

        await addSide(tester, 'nut');
        await tap(tester, find.text('Lägg till ändå'));

        expect(sides(week), ['nut']);
        expect(find.text('Innehåller nötter'), findsOneWidget);
        expect(find.textContaining('enligt ingredienslistorna'), findsNothing);
      },
    );

    testWidgets('Ångra after adding takes the dish off again', (tester) async {
      library([safeDish]);
      final week = await open(tester, saturdayParty());

      await addSide(tester, 'safe');
      expect(sides(week), ['safe']);

      await tap(tester, find.text('Ångra'));

      expect(sides(week), isEmpty);
      expect(week.stored.partyExtrasOn(_sat), hasLength(2));
    });
  });

  group('suggestions', () {
    for (final (needs, offered) in [
      (nutFree, false),
      (const <String>{}, true),
    ]) {
      final what = offered ? 'all' : 'only what is known to be free';

      testWidgets('for the main dish offer $what, needs $needs', (
        tester,
      ) async {
        library([nutDish, unknownDish, safeDish]);
        await open(
          tester,
          partyWeek(parties: {_sat: needs}, counts: {_sat: 8}),
        );

        await tap(tester, find.byKey(const ValueKey('party-add-main')));

        Finder pick(String id) => find.byKey(ValueKey('empty-cell-pick-$id'));
        expect(pick('safe'), findsOneWidget);
        final others = offered ? findsOneWidget : findsNothing;
        expect(pick('nut'), others);
        expect(pick('unknown'), others);
      });

      testWidgets('for the dessert offer $what, needs $needs', (tester) async {
        library([
          _dessert('d-nut', TriState.contains),
          _dessert('d-unknown', TriState.unknown),
          _dessert('d-safe', TriState.free),
          safeDish,
        ]);
        await open(
          tester,
          partyWeek(parties: {_sat: needs}, counts: {_sat: 8}),
        );

        await tap(tester, find.byKey(const ValueKey('party-add-dessert')));

        Finder pick(String id) => find.byKey(ValueKey('empty-cell-pick-$id'));
        expect(pick('d-safe'), findsOneWidget);
        final others = offered ? findsOneWidget : findsNothing;
        expect(pick('d-nut'), others);
        expect(pick('d-unknown'), others);
        expect(pick('safe'), findsNothing, reason: 'it is not a dessert');
      });
    }

    const noneSafe = 'Inget av dina recept passar säkert.';
    const allInWeek = 'Det som passar säkert finns redan i veckan.';

    for (final (name, inWeek, said, unsaid) in [
      ('is already in the week', true, allInWeek, noneSafe),
      ('does not exist', false, noneSafe, allInWeek),
    ]) {
      testWidgets('an empty list says so when the safe dessert $name', (
        tester,
      ) async {
        library([
          _dessert('d-nut', TriState.contains),
          if (inWeek) _dessert('d-safe', TriState.free),
          // Safe too, but no dessert.
          safeDish,
        ]);
        await open(
          tester,
          partyWeek(
            entries: [
              if (inWeek) partyDish('e', DayOfWeek.mon, recipeId: 'd-safe'),
            ],
            parties: {_sat: nutFree},
            counts: {_sat: 8},
          ),
        );

        await tap(tester, find.byKey(const ValueKey('party-add-dessert')));

        expect(find.textContaining(said), findsOneWidget);
        expect(find.textContaining(unsaid), findsNothing);
      });
    }

    testWidgets('a safe dessert the week\'s wish leaves out is not called '
        'unsafe or already planned', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final wishes = WeekWishes(
        currentUserId: () => 'me',
        loadLexicon: () => const CodeLexiconProvider().load(),
      );
      TestServiceLocator.registerSingleton<WeekWishes>(wishes);
      addTearDown(TestServiceLocator.unregister<WeekWishes>);
      await wishes.record(partyMonday, 'vegetariskt', adds: false);
      library([
        wishRecipe(
          'd-meat',
          mealType: 'Dessert',
          vegetarian: TriState.contains,
        ),
      ]);
      // A week with no dishes follows no wish.
      await open(
        tester,
        partyWeek(
          entries: [partyDish('e', DayOfWeek.mon, recipeId: 'roast')],
          parties: {_sat: nutFree},
          counts: {_sat: 8},
        ),
      );

      await tap(tester, find.byKey(const ValueKey('party-add-dessert')));

      expect(
        find.byKey(const ValueKey('empty-cell-pick-d-meat')),
        findsNothing,
      );
      expect(
        find.textContaining('eller följer inte önskemålet för veckan'),
        findsOneWidget,
      );
      expect(find.textContaining(noneSafe), findsNothing);
      expect(find.textContaining(allInWeek), findsNothing);
    });

    testWidgets('a picked dessert lands as the dessert', (tester) async {
      library([_dessert('d-safe', TriState.free)]);
      final week = await open(
        tester,
        partyWeek(parties: {_sat: nutFree}, counts: {_sat: 8}),
      );

      await tap(tester, find.byKey(const ValueKey('party-add-dessert')));
      await tap(tester, find.byKey(const ValueKey('empty-cell-pick-d-safe')));

      final added = week.stored.partyExtrasOn(_sat).single;
      expect(added.recipeId, 'd-safe');
      expect(added.course, PartyCourse.dessert);
      expect(find.text(_freeLine), findsOneWidget);
    });
  });

  group('moving the party', () {
    Future<PartyWeek> moveToSunday(WidgetTester tester) async {
      library([]);
      final week = await open(tester, saturdayParty(needs: nutFree));
      await tap(tester, find.byKey(const ValueKey('party-more')));
      await tap(tester, find.text('Flytta till en annan dag'));
      await tap(tester, find.byKey(const ValueKey('party-day-sun')));
      return week;
    }

    testWidgets('takes the guests, their needs and every course along', (
      tester,
    ) async {
      final week = await moveToSunday(tester);

      expect(week.stored.isPartyOn(_sat), isFalse);
      expect(week.stored.needsOn(_sun), nutFree);
      expect(week.stored.eaterCountFor(_sun, MealSlot.middag), 8);
      expect(week.stored.entryAt(_sun, MealSlot.middag)?.recipeId, 'roast');
      expect(week.stored.partyExtrasOn(_sun), hasLength(2));
      expect(find.text('Bjudning på söndag'), findsOneWidget);
    });

    testWidgets('Ångra puts the party back and the page still shows it', (
      tester,
    ) async {
      final week = await moveToSunday(tester);

      await tap(tester, find.text('Ångra'));

      expect(week.stored.needsOn(_sat), nutFree);
      expect(week.stored.isPartyOn(_sun), isFalse);
      expect(week.stored.partyExtrasOn(_sat), hasLength(2));
      expect(find.text('Bjudning på lördag'), findsOneWidget);
      expect(find.text('Stek'), findsOneWidget);
    });
  });

  testWidgets('Ångra after taking the party away brings it all back', (
    tester,
  ) async {
    library([]);
    final week = await open(tester, saturdayParty(needs: nutFree));

    await tap(tester, find.byKey(const ValueKey('party-more')));
    await tap(tester, find.text('Ta bort bjudningen'));
    expect(find.text('open'), findsOneWidget, reason: 'the page closed');
    expect(week.stored.isPartyOn(_sat), isFalse);

    await tap(tester, find.text('Ångra'));

    expect(week.stored.needsOn(_sat), nutFree);
    expect(week.stored.eaterCountFor(_sat, MealSlot.middag), 8);
    expect(
      week.stored.partyExtrasOn(_sat).map((e) => e.recipeId),
      unorderedEquals(['soup', 'cake']),
    );
  });
}
