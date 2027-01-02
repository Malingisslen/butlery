/// BUT-2548 B2: a wish for two weeks through the real week menu view, with
/// the real MenuService reading and drawing it. Monday of week 39, so the
/// weeks are 39 and 40.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/week_wish_store.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../test_support/week_wish_fixtures.dart';
import 'veckomeny_flow_harness.dart';

const _wish = '14 middagar på två veckor';
final _first = IsoWeekUtils.weekStartOf(flowMonday);
final _second = DateTime(_first.year, _first.month, _first.day + 7);

/// Records what each generation was asked for. [before] runs first in each,
/// with its number.
class _Menus extends MenuService {
  _Menus({required bool readsWeeks, List<RecurringDayRule> rules = const []})
    : super(
        lexiconProvider: const CodeLexiconProvider(),
        random: Random(3),
        recurringRules: () => rules,
        readsWeeks: () => readsWeeks,
      );

  final List<MenuWeekScope?> scopes = [];
  final List<MenuScoringContext> contexts = [];
  final List<Set<String>> recent = [];
  Future<void> Function(int generation)? before;

  @override
  Future<Map<String, List<Recipe>>> generateMenuFromPrompt(
    String input,
    List<Recipe> allRecipes, {
    Set<String> recentlyUsedRecipeIds = const {},
    MenuScoringContext scoringContext = MenuScoringContext.empty,
    MenuWeekScope? scope,
    String? onlyMeal,
  }) async {
    scopes.add(scope);
    contexts.add(scoringContext);
    recent.add({...recentlyUsedRecipeIds});
    await before?.call(scopes.length);
    return super.generateMenuFromPrompt(
      input,
      allRecipes,
      recentlyUsedRecipeIds: recentlyUsedRecipeIds,
      scoringContext: scoringContext,
      scope: scope,
      onlyMeal: onlyMeal,
    );
  }
}

/// The harness's store with a save that waits for the test, as offline, and
/// [delay] before each read and each save, as over a network.
class _HeldSaves extends Fake implements WeeklyMenuPlanRepository {
  _HeldSaves(this._own);

  final MemoryPlanRepository _own;
  Completer<void>? hold;
  Duration? delay;

  /// The id of the one week whose saves are refused.
  String? refused;

  /// The unanswered save, which a read already sees a copy of, as in
  /// Firestore.
  WeeklyMenuPlan? _unsent;

  Future<void> _wait() async {
    if (delay case final d?) await Future<void>.delayed(d);
  }

  @override
  Future<WeeklyMenuPlan?> fetchForWeek({
    required String userId,
    required DateTime weekStart,
  }) async {
    await _wait();
    final stored = await _own.fetchForWeek(
      userId: userId,
      weekStart: weekStart,
    );
    final unsent = _unsent;
    return unsent?.id == IsoWeekUtils.weekIdFor(userId, weekStart)
        ? unsent!.copyWith()
        : stored;
  }

  @override
  Future<void> save(WeeklyMenuPlan plan) async {
    _unsent = plan;
    try {
      await _wait();
      await hold?.future;
      if (plan.id == refused) throw StateError('denied');
      await _own.save(plan);
    } finally {
      if (identical(_unsent, plan)) _unsent = null;
    }
  }

  @override
  Future<void> saveWithMealBoxTakes(
    WeeklyMenuPlan plan,
    List<MealBoxTake> takes,
  ) => save(plan);
}

/// Counts pantry reads the way the real service makes them: one of its own
/// for a match that is handed no items.
class _Pantry extends Fake implements PantryService {
  int reads = 0;
  int matched = 0;

  @override
  Future<List<PantryItem>> getAll(String userId) async {
    reads++;
    return const [];
  }

  @override
  Future<List<({Recipe recipe, double matchPercent})>> getMatchingRecipes(
    String userId,
    List<Recipe> recipes, {
    List<PantryItem>? pantryItems,
  }) async {
    matched++;
    if (pantryItems == null) reads++;
    return const [];
  }
}

void main() {
  late VeckomenyFlowHarness h;
  late _Menus menus;
  late _HeldSaves saves;

  Future<void> setUpWith({
    List<Recipe>? library,
    bool readsWeeks = true,
    List<RecurringDayRule> rules = const [],
    Future<Map<String, Set<String>>> Function()? readDislikes,
  }) async {
    h = VeckomenyFlowHarness();
    await h.setUp(
      library: library ?? [for (var i = 1; i <= 20; i++) flowDinner(i)],
      readDislikes: readDislikes,
      weekRepository: (own) => saves = _HeldSaves(own),
    );
    menus = _Menus(readsWeeks: readsWeeks, rules: rules);
    TestServiceLocator.registerMock<MenuService>(menus);
  }

  tearDown(() => h.tearDown());

  WeeklyMenuPlan? stored(DateTime week) =>
      h.repository.plans[IsoWeekUtils.weekIdFor(flowUserId, week)];

  /// The first of the two weeks that go to the shopping list together.
  DateTime? pairedFrom() => h.weekPairs.read()?.first;

  List<String> dishesIn(DateTime week) => [
    for (final e in stored(week)?.entries ?? const <WeeklyMenuPlanEntry>[])
      e.recipeId,
  ];

  void seed(
    DateTime week,
    int dinners, {
    Map<DayOfWeek, Map<MealSlot, List<String>>> presence = const {},
    WeekParties? parties,
    int lunches = 0,
  }) {
    final plan = WeeklyMenuPlan(
      id: IsoWeekUtils.weekIdFor(flowUserId, week),
      userId: flowUserId,
      weekStartDate: week,
      entries: [
        for (var i = 0; i < dinners; i++)
          WeeklyMenuPlanEntry(
            id: 'saved-${week.day}-$i',
            day: DayOfWeek.values[i],
            slot: MealSlot.middag,
            recipeId: 'saved-${week.day}-$i',
            recipeTitle: 'Sparad $i',
          ),
        for (var i = 0; i < lunches; i++)
          WeeklyMenuPlanEntry(
            id: 'saved-lunch-${week.day}-$i',
            day: DayOfWeek.values[i],
            slot: MealSlot.lunch,
            recipeId: 'saved-lunch-${week.day}-$i',
            recipeTitle: 'Sparad lunch $i',
          ),
      ],
      presenceBySlot: presence,
      parties: parties,
      createdAt: flowMonday,
      updatedAt: flowMonday,
    );
    h.repository.plans[plan.id] = plan;
  }

  WeeklyMenuPlanViewModel calendar(WidgetTester tester) =>
      Provider.of<WeeklyMenuPlanViewModel>(
        tester.element(find.byType(TextField).first),
        listen: false,
      );

  MenuViewModel menuVm(WidgetTester tester) => Provider.of<MenuViewModel>(
    tester.element(find.byType(TextField).first),
    listen: false,
  );

  Future<void> ask(WidgetTester tester, [String wish = _wish]) async {
    await h.pump(tester);
    await tester.pumpAndSettle();
    await h.generate(tester, wish);
    await tester.pumpAndSettle();
  }

  group('both weeks', () {
    testWidgetsOnMonday('are filled with one receipt, back on the week it '
        'began with, and Ångra takes both back', (tester) async {
      await setUpWith();
      await h.pump(tester);
      await tester.pumpAndSettle();
      final readsBefore = h.repository.fetches;
      await h.generate(tester, _wish);
      await tester.pumpAndSettle();

      expect(dishesIn(_first), hasLength(7));
      expect(dishesIn(_second), hasLength(7));
      expect(
        {...dishesIn(_first), ...dishesIn(_second)},
        hasLength(14),
        reason: 'no dish twice',
      );
      expect(menus.scopes, hasLength(2));
      expect(h.repository.saves, hasLength(2), reason: 'one save per week');
      expect(
        h.repository.fetches - readsBefore,
        2,
        reason: 'last week and the second week, and neither of them again',
      );
      expect(
        find.text('14 rätter på två veckor placerade i kalendern.'),
        findsOneWidget,
      );
      expect(find.textContaining('recept placerade'), findsNothing);
      final vm = calendar(tester);
      expect(vm.currentWeekStart, _first);
      expect(vm.isRecentlyPlaced(vm.plan!.entries.first.id), isTrue);
      expect(menuVm(tester).isGenerating, isFalse);
      expect(pairedFrom(), _first);

      await tester.tap(find.text('Ångra'));
      await tester.pumpAndSettle();

      expect(dishesIn(_first), isEmpty);
      expect(dishesIn(_second), isEmpty);
      expect(vm.plan!.entries, isEmpty);
      expect(pairedFrom(), isNull);
    });

    testWidgetsOnMonday('keep what is planned, and the rest is filled', (
      tester,
    ) async {
      await setUpWith();
      seed(_first, 3);
      seed(
        _second,
        2,
        parties: {
          DayOfWeek.mon: {'gluten'},
        },
      );
      await ask(tester, 'två veckor');

      expect(dishesIn(_first), hasLength(7));
      expect(dishesIn(_second), hasLength(7));
      expect(dishesIn(_first), containsAll(['saved-21-0', 'saved-21-2']));
      expect(dishesIn(_second), containsAll(['saved-28-0', 'saved-28-1']));
      expect(stored(_second)!.parties, {
        DayOfWeek.mon: {'gluten'},
      });
      expect(menus.scopes.first!.dinnerDays, {4, 5, 6, 7});
      expect(menus.scopes.last!.dinnerDays, {3, 4, 5, 6, 7});

      await tester.tap(find.text('Ångra'));
      await tester.pumpAndSettle();
      expect(dishesIn(_first), hasLength(3));
      expect(dishesIn(_second), ['saved-28-0', 'saved-28-1']);
      expect(stored(_second)!.parties, {
        DayOfWeek.mon: {'gluten'},
      });
    });

    testWidgetsOnMonday('full: nothing is made and the wish is not a replan', (
      tester,
    ) async {
      await setUpWith();
      seed(_first, 7);
      seed(_second, 7);
      await ask(tester);

      expect(menus.scopes, isEmpty);
      expect(h.repository.saves, isEmpty);
      expect(find.text('Båda veckorna är redan fyllda.'), findsOneWidget);
    });

    testWidgetsOnMonday('the button over a partly filled week says both '
        'weeks are filled', (tester) async {
      await setUpWith();
      seed(_first, 3);
      await h.pump(tester);
      await tester.pumpAndSettle();
      Finder label(String text) =>
          find.descendant(of: h.generateButton, matching: find.text(text));
      await tester.enterText(find.byType(TextField).first, 'två veckor');
      await tester.pumpAndSettle();
      expect(label('Fyll i båda veckorna'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('veckomeny-wish-cancel')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('test-veckomeny-generate')),
          matching: find.text('Fyll i båda veckorna'),
        ),
        findsOneWidget,
        reason: 'the footer button, with the box closed',
      );
      await tester.tap(find.byType(TextField).first);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '7 middagar');
      await tester.pumpAndSettle();
      expect(label('Fyll i resten av veckan'), findsOneWidget);
    });

    testWidgetsOnMonday('a full first week is left and the second filled, '
        'told by number', (tester) async {
      await setUpWith();
      seed(_first, 7);
      await h.pump(tester);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'två veckor');
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: h.generateButton,
          matching: find.text('Föreslå veckomeny'),
        ),
        findsOneWidget,
        reason: 'neither a change nor a replan of the full week',
      );
      await tester.tap(h.generateButton);
      await tester.pumpAndSettle();

      expect(dishesIn(_first), everyElement(startsWith('saved-')));
      expect(dishesIn(_second), hasLength(7));
      expect(
        find.text('Vecka 39 var redan fylld. 7 rätter placerade i vecka 40.'),
        findsOneWidget,
      );
      expect(pairedFrom(), _first);
      expect(calendar(tester).currentWeekStart, _first);
    });
  });

  group('with a second for each read and each save,', () {
    /// How long after the press the receipt with [text] is there.
    Future<Duration> waitFor(
      WidgetTester tester,
      String wish,
      String text,
    ) async {
      await h.pump(tester);
      await tester.pumpAndSettle();
      saves.delay = const Duration(seconds: 1);
      h.repository.fetches = 0;
      await h.generate(tester, wish);
      const step = Duration(milliseconds: 100);
      var waited = Duration.zero;
      while (find.text(text).evaluate().isEmpty) {
        if (waited > const Duration(seconds: 20)) fail('no receipt: $text');
        await tester.pump(step);
        waited += step;
      }
      return waited;
    }

    testWidgetsOnMonday('one week waits for one', (tester) async {
      await setUpWith();
      final waited = await waitFor(
        tester,
        '7 middagar',
        '7 recept placerade i kalendern',
      );
      expect(waited, lessThan(const Duration(milliseconds: 1500)));
      await tester.pump(const Duration(seconds: 2));
      expect(h.repository.fetches, 2);
      expect(h.repository.saves, hasLength(1));
    });

    testWidgetsOnMonday('two weeks wait for at most twice that, and no week '
        'is read twice', (tester) async {
      await setUpWith();
      final waited = await waitFor(
        tester,
        _wish,
        '14 rätter på två veckor placerade i kalendern.',
      );
      expect(waited, lessThan(const Duration(milliseconds: 2500)));
      expect(calendar(tester).currentWeekStart, _first);
      expect(calendar(tester).plan!.entries, hasLength(7));
      await tester.pump(const Duration(seconds: 2));
      expect(h.repository.fetches, 2, reason: 'next week and last week');
      expect(h.repository.saves, hasLength(2));
      expect(dishesIn(_second), hasLength(7));
    });

    testWidgetsOnMonday('Ångra pressed while the second week is being saved '
        'takes both back', (tester) async {
      await setUpWith();
      await waitFor(
        tester,
        _wish,
        '14 rätter på två veckor placerade i kalendern.',
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(dishesIn(_second), isEmpty, reason: 'premise: not saved yet');
      await tester.tap(find.text('Ångra'));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(dishesIn(_first), isEmpty);
      expect(dishesIn(_second), isEmpty);
      expect(h.repository.saves, hasLength(4), reason: 'two out, two back');
      expect(find.textContaining('har ändrats'), findsNothing);
      expect(pairedFrom(), isNull);
    });
  });

  group('the second week is refused a second after the receipt:', () {
    const both = '14 rätter på två veckor placerade i kalendern.';
    const one = '7 rätter placerade. Nästa vecka gick inte att fylla.';

    Future<void> receipt(WidgetTester tester, String wish, String text) async {
      await h.pump(tester);
      await tester.pumpAndSettle();
      saves.delay = const Duration(seconds: 1);
      await h.generate(tester, wish);
      for (var i = 0; i < 50 && find.text(text).evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(text), findsOneWidget);
      expect(dishesIn(_first), hasLength(7), reason: 'premise');
      expect(dishesIn(_second), isEmpty, reason: 'premise: not saved yet');
    }

    testWidgetsOnMonday('the receipt is put right, the week read again and '
        'its wish and pair forgotten', (tester) async {
      await setUpWith();
      TestServiceLocator.registerMock<WeekWishes>(
        WeekWishes(
          currentUserId: () => flowUserId,
          loadLexicon: () async => CodeLexiconProvider.lexicon,
        ),
      );
      await receipt(tester, _wish, both);
      // The user is on the second week when the answer comes.
      final vm = calendar(tester);
      saves.delay = null;
      await vm.loadWeek(_second);
      expect(vm.plan!.entries, hasLength(7), reason: 'premise');
      h.repository.saveError = StateError('denied');
      await tester.pump(const Duration(seconds: 3));

      expect(find.text(one), findsOneWidget);
      expect(find.text(both), findsNothing);
      expect(vm.currentWeekStart, _second);
      expect(vm.plan!.entries, isEmpty);
      expect(vm.error, isNull);
      expect(pairedFrom(), isNull);
      final wishes = const WeekWishStore();
      expect(await wishes.read(flowUserId, _first), isNotEmpty);
      expect(await wishes.read(flowUserId, _second), isEmpty);
      await tester.pumpAndSettle();
    });

    testWidgetsOnMonday('a save made elsewhere first is no silent overwrite', (
      tester,
    ) async {
      await setUpWith();
      await receipt(tester, _wish, both);
      seed(_second, 2);
      final theirs = stored(_second)!.nextRevision();
      h.repository.plans[theirs.id] = theirs;
      await tester.pump(const Duration(seconds: 3));

      expect(stored(_second), same(theirs));
      expect(find.text(one), findsOneWidget);
      expect(calendar(tester).plan!.entries, hasLength(7));

      // Behåll min waits behind the receipt and its seven seconds.
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      expect(find.text(one), findsNothing);
      expect(find.text('Veckan sparades på en annan enhet'), findsOneWidget);
      await tester.tap(find.text('Behåll min'));
      await tester.pump(const Duration(seconds: 2));
      expect(dishesIn(_second), hasLength(7));
      expect(dishesIn(_second), isNot(contains(startsWith('saved-'))));
      expect(stored(_second)!.baseRevId, theirs.revId);
      expect(calendar(tester).currentWeekStart, _first);
      expect(calendar(tester).plan!.weekStartDate, _first);
      await tester.pumpAndSettle();
    });

    testWidgetsOnMonday('a save made elsewhere first is shown to who has gone '
        'to that week, with Behåll min', (tester) async {
      await setUpWith();
      await receipt(tester, _wish, both);
      final vm = calendar(tester);
      saves.delay = null;
      await vm.loadWeek(_second);
      expect(vm.plan!.entries, hasLength(7), reason: 'premise');
      seed(_second, 2);
      final theirs = stored(_second)!.nextRevision();
      h.repository.plans[theirs.id] = theirs;
      await tester.pump(const Duration(seconds: 3));
      expect(vm.plan!.entries, hasLength(2));

      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Behåll min'));
      await tester.pumpAndSettle();
      expect(vm.plan!.entries, hasLength(7));
      expect(dishesIn(_second), hasLength(7));
    });

    testWidgetsOnMonday('after Ångra a save made elsewhere first offers no '
        'way back to the dishes', (tester) async {
      await setUpWith();
      await receipt(tester, _wish, both);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Ångra'));
      seed(_second, 2);
      final theirs = stored(_second)!.nextRevision();
      h.repository.plans[theirs.id] = theirs;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(stored(_second), same(theirs));
      expect(dishesIn(_first), isEmpty);
      expect(find.text('Behåll min'), findsNothing);
    });

    testWidgetsOnMonday('alone beside a full first: the receipt and its Ångra '
        'give way', (tester) async {
      await setUpWith();
      seed(_first, 7);
      const alone = 'Vecka 39 var redan fylld. 7 rätter placerade i vecka 40.';
      await h.pump(tester);
      await tester.pumpAndSettle();
      saves.delay = const Duration(seconds: 1);
      await h.generate(tester, 'två veckor');
      for (var i = 0; i < 50 && find.text(alone).evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(alone), findsOneWidget);
      expect(dishesIn(_second), isEmpty, reason: 'premise: not saved yet');

      h.repository.saveError = StateError('denied');
      await tester.pump(const Duration(seconds: 3));

      expect(find.text('Nästa vecka gick inte att fylla.'), findsOneWidget);
      expect(find.text(alone), findsNothing);
      expect(find.text('Ångra'), findsNothing);
      expect(pairedFrom(), isNull);
      await tester.pumpAndSettle();
    });

    testWidgetsOnMonday('its dishes leave the tray', (tester) async {
      await setUpWith();
      await receipt(
        tester,
        '17 middagar',
        'Jag kan fylla två veckor åt gången. $both',
      );
      expect(calendar(tester).overflow, hasLength(3), reason: 'premise');
      h.repository.saveError = StateError('denied');
      await tester.pump(const Duration(seconds: 3));

      expect(find.text(one), findsOneWidget);
      expect(calendar(tester).overflow, isEmpty);
      await tester.pumpAndSettle();
    });

    testWidgetsOnMonday('after Ångra both are as before, and nothing says '
        'otherwise', (tester) async {
      await setUpWith();
      await receipt(tester, _wish, both);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Ångra'));
      saves.refused = IsoWeekUtils.weekIdFor(flowUserId, _second);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(dishesIn(_first), isEmpty);
      expect(dishesIn(_second), isEmpty);
      expect(calendar(tester).plan!.entries, isEmpty);
      expect(find.text(one), findsNothing);
      expect(find.textContaining('har ändrats'), findsNothing);
      expect(pairedFrom(), isNull);
    });
  });

  testWidgetsOnMonday('the dishes of the first week count as used when the '
      'second is made', (tester) async {
    await setUpWith();
    await ask(tester);

    expect(menus.recent, hasLength(2));
    expect(menus.recent.first, isEmpty);
    expect(menus.recent.last, dishesIn(_first).toSet());
  });

  testWidgetsOnMonday('the pantry is read once for both weeks', (tester) async {
    await setUpWith();
    final pantry = _Pantry();
    TestServiceLocator.registerMock<PantryService>(pantry);
    await ask(tester);

    expect(menus.scopes, hasLength(2), reason: 'premise');
    expect(pantry.matched, 2, reason: 'premise: each week is weighed');
    expect(pantry.reads, 1);
  });

  group('more than seven dinners fill two weeks though none are named:', () {
    testWidgetsOnMonday('ten are shared out', (tester) async {
      await setUpWith();
      await ask(tester, '10 middagar');

      expect(dishesIn(_first), hasLength(5));
      expect(dishesIn(_second), hasLength(5));
      expect(
        find.text('10 rätter på två veckor placerade i kalendern.'),
        findsOneWidget,
      );
      expect(calendar(tester).overflow, isEmpty);
      expect(pairedFrom(), _first);
    });

    testWidgetsOnMonday('of seventeen, fourteen are placed, three wait in the '
        'tray, and the receipt says two weeks is the most', (tester) async {
      await setUpWith();
      await ask(tester, '17 middagar');

      final placed = [...dishesIn(_first), ...dishesIn(_second)];
      final vm = calendar(tester);
      final waiting = [for (final r in vm.overflow) r.id];
      expect(placed, hasLength(14));
      expect(waiting, hasLength(3));
      expect({...placed, ...waiting}, hasLength(17), reason: 'no dish twice');
      expect(
        find.text(
          'Jag kan fylla två veckor åt gången. '
          '14 rätter på två veckor placerade i kalendern.',
        ),
        findsOneWidget,
      );
      expect(vm.currentWeekStart, _first);
      expect(
        find.textContaining('Vecka 40 hade inga fler lediga platser'),
        findsOneWidget,
        reason: 'the tray shows beside the week the run began with',
      );

      await tester.tap(find.text('Ångra'));
      await tester.pumpAndSettle();
      expect(dishesIn(_first), isEmpty);
      expect(dishesIn(_second), isEmpty);
      expect(vm.overflow, isEmpty);
    });

    testWidgetsOnMonday('weeks that are filled in keep the rest in the tray', (
      tester,
    ) async {
      await setUpWith();
      seed(_first, 3);
      seed(_second, 2);
      await ask(tester, '12 middagar');

      expect(dishesIn(_first), hasLength(7));
      expect(dishesIn(_second), hasLength(7));
      expect(calendar(tester).overflow, hasLength(3));
    });

    testWidgetsOnMonday('beside a full week the other gets them, and the rest '
        'waits', (tester) async {
      await setUpWith();
      seed(_second, 7);
      await ask(tester, '9 middagar');

      expect(dishesIn(_first), hasLength(7));
      expect(dishesIn(_second), everyElement(startsWith('saved-')));
      expect(calendar(tester).overflow, hasLength(2));
    });

    testWidgetsOnMonday('a replan of one week gets every dish counted, since '
        'the other week is not coming', (tester) async {
      await setUpWith();
      seed(_first, 7);
      seed(_second, 7);
      await ask(tester, '10 middagar');
      expect(menus.scopes, isEmpty, reason: 'premise: no pair was made');

      await tester.tap(find.text('Börja planera om').last);
      await tester.pumpAndSettle();

      expect(menus.scopes.single!.pass!.openInSecond, 0);
      expect(dishesIn(_first), hasLength(7));
      expect(dishesIn(_first), everyElement(isNot(startsWith('saved-'))));
      expect(dishesIn(_second), everyElement(startsWith('saved-')));
    });

    testWidgetsOnMonday('luncher the first week had no room for are in the '
        'tray with the second week’s', (tester) async {
      await setUpWith(
        library: [
          for (var i = 1; i <= 20; i++) flowDinner(i),
          for (var i = 1; i <= 20; i++)
            RecipeFactory.build(
              id: 'lunch-$i',
              title: 'Lunch $i',
              mealType: 'Lunch',
              ingredients: const ['1 gul lök'],
              instructions: const ['Laga.'],
            ),
        ],
      );
      await ask(tester, '8 middagar och 16 luncher');

      final placed = [...dishesIn(_first), ...dishesIn(_second)];
      expect(placed, hasLength(8 + 14));
      expect(calendar(tester).overflow, hasLength(2));
    });
  });

  testWidgetsOnMonday('the tray of the first week stays after the second is '
      'placed', (tester) async {
    await setUpWith(
      library: [
        for (var i = 1; i <= 20; i++) flowDinner(i),
        for (var i = 1; i <= 20; i++)
          RecipeFactory.build(
            id: 'lunch-$i',
            title: 'Lunch $i',
            mealType: 'Lunch',
            ingredients: const ['1 gul lök'],
            instructions: const ['Laga.'],
          ),
      ],
    );
    // The second week has no room for a lunch, so the first is asked for all.
    seed(_second, 0, lunches: 7);
    await ask(tester, '8 middagar och 16 luncher');

    expect(dishesIn(_second), hasLength(7 + 4), reason: 'premise: both ran');
    expect(calendar(tester).overflow, hasLength(9));
  });

  group('each week has its own', () {
    testWidgetsOnMonday('fixed days', (tester) async {
      await setUpWith(
        library: [
          for (var i = 1; i <= 16; i++) wishRecipe('d$i'),
          for (var i = 1; i <= 2; i++)
            wishRecipe('taco$i', title: 'Tacos $i', tags: {'taco'}),
        ],
        rules: const [
          RecurringDayRule(
            day: DayOfWeek.fri,
            meal: MealSlot.middag,
            text: 'tacos',
          ),
        ],
      );
      await ask(tester);

      for (final week in [_first, _second]) {
        final friday = stored(
          week,
        )!.entries.singleWhere((e) => e.day == DayOfWeek.fri);
        expect(friday.recipeId, startsWith('taco'), reason: '$week');
      }
    });

    testWidgetsOnMonday('eaters: who is home that week weighs its dishes', (
      tester,
    ) async {
      await setUpWith(
        library: [
          for (var i = 1; i <= 16; i++)
            wishRecipe('d$i', ingredients: ['1 paprika']),
          wishRecipe('onion', ingredients: ['2 gul lök']),
        ],
        readDislikes: () async => {
          'kid': {'lök'},
        },
      );
      seed(
        _first,
        0,
        presence: {
          for (final d in DayOfWeek.values)
            d: {
              MealSlot.middag: ['adult'],
            },
        },
      );
      await ask(tester);

      expect(menus.contexts, hasLength(2));
      expect(menus.contexts.first.dislikedRecipeIds, isEmpty);
      expect(menus.contexts.last.dislikedRecipeIds, {'onion'});
    });

    testWidgetsOnMonday('guests once, on the nearest day of that name', (
      tester,
    ) async {
      await setUpWith();
      await ask(tester, 'två veckor, vi blir 8 på lördag');

      int? guests(DateTime week) =>
          stored(week)!.eaterCountFor(DayOfWeek.sat, MealSlot.middag);
      expect(guests(_first), 8);
      expect(guests(_second), isNull);
    });

    testWidgetsOnMonday('and the wish’s allergy holds in both, though it '
        'leaves too few dishes', (tester) async {
      await setUpWith(
        library: [
          for (var i = 1; i <= 9; i++) wishRecipe('safe$i'),
          for (var i = 1; i <= 20; i++)
            wishRecipe('nuts$i', nuts: TriState.contains),
        ],
      );
      await ask(tester, 'två veckor utan nötter');

      expect(dishesIn(_first), hasLength(7));
      expect(dishesIn(_second), hasLength(7), reason: 'dishes come again');
      expect(
        [...dishesIn(_first), ...dishesIn(_second)],
        everyElement(startsWith('safe')),
      );
      expect(
        dishesIn(_second),
        containsAll([
          for (var i = 1; i <= 9; i++)
            if (!dishesIn(_first).contains('safe$i')) 'safe$i',
        ]),
        reason: 'the ones not in the first week go first',
      );
    });
  });

  group('when the second week does not come', () {
    testWidgetsOnMonday('its refused save leaves the first, and says so', (
      tester,
    ) async {
      await setUpWith();
      menus.before = (n) async {
        if (n == 2) h.repository.saveError = StateError('denied');
      };
      await ask(tester);

      expect(dishesIn(_first), hasLength(7));
      expect(dishesIn(_second), isEmpty);
      expect(
        find.text('7 rätter placerade. Nästa vecka gick inte att fylla.'),
        findsOneWidget,
      );
      expect(calendar(tester).currentWeekStart, _first);
      expect(calendar(tester).error, isNull);
      expect(pairedFrom(), isNull, reason: 'only one week was filled');

      h.repository.saveError = null;
      await tester.tap(find.text('Ångra'));
      await tester.pumpAndSettle();
      expect(dishesIn(_first), isEmpty);
    });

    testWidgetsOnMonday('a generation that throws puts no dish in it', (
      tester,
    ) async {
      await setUpWith();
      menus.before = (n) async {
        if (n == 2) throw StateError('generation');
      };
      await ask(tester);

      expect(menus.scopes, hasLength(2), reason: 'premise');
      expect(dishesIn(_first), hasLength(7));
      expect(dishesIn(_second), isEmpty);
      expect(h.repository.saves, hasLength(1));
      expect(
        find.text('7 rätter placerade. Nästa vecka gick inte att fylla.'),
        findsOneWidget,
      );
      expect(menuVm(tester).hasError, isFalse);
      expect(calendar(tester).currentWeekStart, _first);
    });

    testWidgetsOnMonday('one that throws for the first week places no '
        'earlier suggestion', (tester) async {
      await setUpWith();
      await ask(tester, '5 middagar');
      final before = dishesIn(_first);
      expect(before, hasLength(5), reason: 'premise');
      menus.before = (_) async => throw StateError('generation');
      await h.generate(tester, _wish);
      await tester.pumpAndSettle();

      expect(menus.scopes, hasLength(2), reason: 'premise');
      expect(dishesIn(_first), before);
      expect(dishesIn(_second), isEmpty);
      expect(menuVm(tester).hasError, isTrue);
      expect(find.textContaining('två veckor placerade'), findsNothing);
    });

    testWidgetsOnMonday('alone beside a full first: the start week is back '
        'and it is told', (tester) async {
      await setUpWith();
      seed(_first, 7);
      menus.before = (_) async => throw StateError('generation');
      await ask(tester);

      expect(menus.scopes, hasLength(1), reason: 'premise');
      expect(dishesIn(_second), isEmpty);
      expect(calendar(tester).currentWeekStart, _first);
      expect(find.text('Nästa vecka gick inte att fylla.'), findsOneWidget);
      expect(find.text('Ångra'), findsNothing);
    });

    testWidgetsOnMonday('nor the first, when its save is refused long after', (
      tester,
    ) async {
      await setUpWith();
      menus.before = (n) async {
        saves.hold = Completer<void>();
      };
      await h.pump(tester);
      await tester.pumpAndSettle();
      await h.generate(tester, _wish);
      final one = find.text(
        '7 rätter placerade. Nästa vecka gick inte att fylla.',
      );
      for (var i = 0; i < 40 && one.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(one, findsOneWidget, reason: 'the wait for the save ended');
      expect(menus.scopes, hasLength(1));

      h.repository.saveError = StateError('denied');
      saves.hold!.complete();
      await tester.pumpAndSettle();

      expect(dishesIn(_first), isEmpty);
      expect(one, findsNothing);
      expect(find.text('Vecka 39 gick inte att fylla.'), findsOneWidget);
      expect(find.text('Ångra'), findsNothing);
    });

    testWidgetsOnMonday('nor when the network goes', (tester) async {
      await setUpWith();
      menus.before = (n) async {
        if (n == 2) h.connectivity.set(online: false);
      };
      await ask(tester);

      expect(dishesIn(_first), hasLength(7));
      expect(dishesIn(_second), isEmpty);
      expect(
        find.textContaining('Nästa vecka gick inte att fylla.'),
        findsOneWidget,
      );
    });

    testWidgetsOnMonday('Avbryt during it keeps the first with an ordinary '
        'receipt', (tester) async {
      await setUpWith();
      final hold = Completer<void>();
      menus.before = (n) async {
        if (n == 2) await hold.future;
      };
      await h.pump(tester);
      await tester.pumpAndSettle();
      await h.generate(tester, _wish);
      for (var i = 0; i < 20 && menus.scopes.length < 2; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(menus.scopes, hasLength(2), reason: 'premise');
      expect(menuVm(tester).isGenerating, isTrue);

      await tester.tap(find.text('Avbryt planeringen'));
      await tester.pump();
      hold.complete();
      await tester.pumpAndSettle();

      expect(menuVm(tester).isGenerating, isFalse);
      expect(dishesIn(_first), hasLength(7));
      expect(dishesIn(_second), isEmpty);
      expect(find.textContaining('gick inte att fylla'), findsNothing);
      expect(find.text('Ångra'), findsOneWidget);
      expect(pairedFrom(), isNull);
      expect(calendar(tester).currentWeekStart, _first);
    });

    testWidgetsOnMonday('a save refused long after puts the receipt right', (
      tester,
    ) async {
      await setUpWith();
      menus.before = (n) async {
        if (n == 2) saves.hold = Completer<void>();
      };
      await h.pump(tester);
      await tester.pumpAndSettle();
      await h.generate(tester, _wish);
      final both = find.text('14 rätter på två veckor placerade i kalendern.');
      for (var i = 0; i < 40 && both.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(both, findsOneWidget, reason: 'the wait for the save ended');
      expect(menuVm(tester).isGenerating, isFalse);
      expect(pairedFrom(), _first);

      h.repository.saveError = StateError('denied');
      saves.hold!.complete();
      saves.hold = null;
      await tester.pumpAndSettle();
      expect(
        find.text('7 rätter placerade. Nästa vecka gick inte att fylla.'),
        findsOneWidget,
      );
      expect(pairedFrom(), isNull);

      h.repository.saveError = null;
      await tester.tap(find.text('Ångra'));
      await tester.pumpAndSettle();
      expect(dishesIn(_first), isEmpty);
      expect(dishesIn(_second), isEmpty);
    });

    testWidgetsOnMonday('a first week whose save is refused stops it all', (
      tester,
    ) async {
      await setUpWith();
      h.repository.saveError = StateError('denied');
      await ask(tester);

      expect(menus.scopes, hasLength(1));
      expect(h.repository.saves, isEmpty);
      expect(find.text('Ångra'), findsNothing);
    });
  });

  testWidgetsOnMonday('Ångra leaves a week changed since, and says which', (
    tester,
  ) async {
    await setUpWith();
    await ask(tester);
    final week = stored(_second)!;
    final edited = week
        .copyWith(entries: week.entries.sublist(1))
        .nextRevision();
    h.repository.plans[edited.id] = edited;

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    expect(dishesIn(_first), isEmpty);
    expect(dishesIn(_second), hasLength(6));
    final told = find.text(
      'Vecka 39 är som förut. Vecka 40 har ändrats sedan dess och ligger '
      'kvar.',
    );
    // Behind the offer to keep the wish, as after an ordinary suggestion.
    for (var i = 0; i < 20 && told.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(told, findsOneWidget);
  });

  testWidgetsOnMonday('the same wish on the full week replans that week only, '
      'with its own part of it', (tester) async {
    await setUpWith(
      library: [for (var i = 1; i <= 30; i++) flowDinner(i)],
    );
    await ask(tester);
    final second = dishesIn(_second);

    await h.openWish(tester);
    expect(find.text('Börja planera om'), findsWidgets);
    await tester.tap(h.generateButton);
    await tester.pumpAndSettle();

    expect(menus.scopes, hasLength(3));
    expect(menus.scopes.last!.pass!.isFirst, isTrue);
    expect(menus.scopes.last!.repeatRecipeIds, second.toSet());
    expect(dishesIn(_first), hasLength(7));
    expect(dishesIn(_second), second);
    expect(
      dishesIn(_first).toSet().intersection(second.toSet()),
      isEmpty,
    );
  });

  group('one week is filled, as before,', () {
    testWidgetsOnMonday('while the words are switched off', (tester) async {
      await setUpWith(readsWeeks: false);
      await ask(tester);

      expect(menus.scopes, hasLength(1));
      expect(menus.scopes.single!.pass, isNull);
      expect(menus.scopes.single!.repeatRecipeIds, isEmpty);
      expect(dishesIn(_first), hasLength(7));
      expect(dishesIn(_second), isEmpty);
      expect(calendar(tester).currentWeekStart, _first);
      expect(find.textContaining('två veckor placerade'), findsNothing);
    });

    testWidgetsOnMonday('for a wish that names no weeks', (tester) async {
      await setUpWith();
      await ask(tester, '7 middagar');

      expect(menus.scopes.single!.pass, isNull);
      expect(dishesIn(_second), isEmpty);
    });
  });

  testWidgetsOnMonday('the week menu opens as it did last', (tester) async {
    await setUpWith();
    await PersistenceService().setVeckomenyViewMode('lista');
    await ask(tester);
    expect(await PersistenceService().getVeckomenyViewMode(), 'lista');
  });
}
