/// What a tap on an empty dinner place offers: a wish field, three
/// suggestions, the lunchbox and the full search, and Ångra after a placement.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod_di;
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/week_wishes.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/search/typed_wish.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/empty_cell_flow.dart';
import 'package:butlery/widgets/menu/calendar/free_place_sheet.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../test_support/party_fixtures.dart';
import '../../test_support/retest_recipes.dart';
import '../../test_support/week_wish_fixtures.dart';

class _MockVm extends Mock implements WeeklyMenuPlanViewModel {}

void main() {
  late _MockVm vm;
  late Recipe fish;
  late Recipe pasta;
  final placed = <String>[];
  var lunchboxOpened = 0;
  late Future<List<Recipe>> Function() readPool;

  setUpAll(() {
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
  });

  setUp(() {
    placed.clear();
    lunchboxOpened = 0;
    vm = _MockVm();
    readPool = () async => [pasta, fish];
    fish = RecipeFactory.build(
      id: 'fish',
      title: 'Fiskgratäng',
      mealType: 'Middag',
    );
    pasta = RecipeFactory.build(
      id: 'pasta',
      title: 'Pasta',
      mealType: 'Middag',
    );
    when(() => vm.plan).thenReturn(
      WeeklyMenuPlan.empty(userId: 'u', date: DateTime(2026, 12, 7)),
    );
    when(() => vm.entriesAt(any(), any())).thenReturn([]);
  });

  Widget host(MealSlot slot, {DayOfWeek day = DayOfWeek.tue}) => MaterialApp(
    locale: const Locale('sv'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: AppTheme.lightTheme,
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showEmptyCellFlow(
            context,
            vm: vm,
            day: day,
            slot: slot,
            place: (picked) async => placed.addAll(picked.map((r) => r.id)),
            openLunchbox: () async => lunchboxOpened++,
            readPool: () => readPool(),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );

  Future<void> open(WidgetTester tester, MealSlot slot) async {
    await tester.pumpWidget(host(slot));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  List<String> words(String wish) =>
      TypedWish.read(wish, CodeLexiconProvider.lexicon).words;

  test('a wish ranks the recipes that match it and drops the rest', () {
    final ranked = rankByWords([pasta, fish], words('något med fisk'));

    expect(ranked.map((r) => r.id), ['fish']);
    expect(rankByWords([pasta, fish], words('något med')), isEmpty);
    expect(rankByWords([pasta, fish], ['krokofant']), isEmpty);
    expect(rankByWords([pasta, fish], ['passta']), [pasta]);
    expect(rankByWords([pasta, fish], ['passta', 'krokofant']), isEmpty);
  });

  test('the recipe matching most wish words comes first', () {
    final soup = RecipeFactory.build(id: 'soup', title: 'Fisksoppa');

    final ranked = rankByWords([fish, soup], words('fisk soppa'));

    expect(ranked.map((r) => r.id), ['soup', 'fish']);
  });

  testWidgets('a tapped suggestion is placed and offers Ångra when it landed', (
    tester,
  ) async {
    await open(tester, MealSlot.middag);
    final entry = WeeklyMenuPlanEntry.create(
      day: DayOfWeek.tue,
      slot: MealSlot.middag,
      recipeId: 'pasta',
      recipeTitle: 'Pasta',
    );
    when(
      () => vm.entriesAt(DayOfWeek.tue, MealSlot.middag),
    ).thenReturn([entry]);
    when(() => vm.removeEntry(any())).thenAnswer((_) async => true);

    await tester.tap(find.byKey(const ValueKey('empty-cell-pick-pasta')));
    await tester.pumpAndSettle();

    expect(placed, ['pasta']);
    expect(find.textContaining('Pasta lades på'), findsOneWidget);

    await tester.tap(find.text('Ångra'));
    await tester.pumpAndSettle();

    verify(() => vm.removeEntry(entry.id)).called(1);
  });

  testWidgets('no Ångra when the dish did not land', (tester) async {
    await open(tester, MealSlot.middag);

    await tester.tap(find.byKey(const ValueKey('empty-cell-pick-pasta')));
    await tester.pumpAndSettle();

    expect(placed, ['pasta']);
    expect(find.text('Ångra'), findsNothing);
  });

  testWidgets('an empty dinner at a party only suggests dishes known to be '
      'free of what the guests avoid', (tester) async {
    when(() => vm.plan).thenReturn(
      partyWeek(
        parties: {
          DayOfWeek.sat: {'nötter'},
        },
      ),
    );
    readPool = () async => [nutDish, unknownDish, safeDish];

    await tester.pumpWidget(host(MealSlot.middag, day: DayOfWeek.sat));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('empty-cell-pick-safe')), findsOneWidget);
    expect(find.byKey(const ValueKey('empty-cell-pick-nut')), findsNothing);
    expect(find.byKey(const ValueKey('empty-cell-pick-unknown')), findsNothing);
  });

  testWidgets('a wish narrows the suggestions, and a miss says so', (
    tester,
  ) async {
    await open(tester, MealSlot.middag);

    await tester.enterText(
      find.byKey(const ValueKey('empty-cell-wish')),
      'något med fisk',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('empty-cell-pick-fish')), findsOneWidget);
    expect(find.byKey(const ValueKey('empty-cell-pick-pasta')), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('empty-cell-wish')),
      'kräftor',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.textContaining('Inget i dina recept matchade'), findsOneWidget);
    expect(find.byKey(const ValueKey('empty-cell-pick-pasta')), findsOneWidget);
  });

  Future<void> wishFor(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const ValueKey('empty-cell-wish')), text);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
  }

  Set<String> shown(WidgetTester tester) => {
    for (final r in retestRecipes())
      if (find.byKey(ValueKey('empty-cell-pick-${r.id}')).evaluate().isNotEmpty)
        r.id,
  };

  testWidgets('on the real recipes a typed "utan" and diet are kept', (
    tester,
  ) async {
    readPool = () async => retestRecipes();
    await open(tester, MealSlot.middag);

    await wishFor(tester, 'nagot snabbt vegetariskt');
    expect(shown(tester), isNot(contains(shrimpCocktail)));
    await wishFor(tester, 'vegetariskt');
    expect(shown(tester), contains(veganAubergine));
    expect(shown(tester), isNot(contains(shrimpCocktail)));

    await wishFor(tester, 'utan nötter');
    expect(shown(tester), hasLength(3));
    expect(shown(tester), isNot(contains(cashewWokId)));
    expect(find.textContaining('Inget i dina recept'), findsNothing);

    await wishFor(tester, 'soppa utan räkor');
    expect(shown(tester), isNot(contains(shrimpSoup)));
  });

  testWidgets('nothing is offered when no dish meets the words, and says so', (
    tester,
  ) async {
    readPool = () async => [cashewWok()];
    await open(tester, MealSlot.middag);

    await wishFor(tester, 'utan nötter');

    expect(
      find.byKey(const ValueKey('empty-cell-pick-cashew')),
      findsNothing,
    );
    expect(
      find.text('Inget i dina recept passar önskemålet.'),
      findsOneWidget,
    );
  });

  testWidgets('an allergy word it cannot read is asked about, not guessed', (
    tester,
  ) async {
    readPool = () async => retestRecipes();
    await open(tester, MealSlot.middag);

    await wishFor(tester, 'räkfritt');

    expect(shown(tester), isEmpty);
    expect(find.textContaining('Vi är osäkra på ”räkfritt”'), findsOneWidget);
  });

  testWidgets('a dinner place has no lunchbox row', (tester) async {
    await open(tester, MealSlot.middag);

    expect(find.text('Tis · Middag'), findsOneWidget);
    expect(find.text('Matlåda från kylen eller frysen'), findsNothing);
  });

  testWidgets('the lunchbox row on a lunch place opens the editor', (
    tester,
  ) async {
    await open(tester, MealSlot.lunch);
    await tester.tap(find.text('Matlåda från kylen eller frysen'));
    await tester.pumpAndSettle();

    expect(lunchboxOpened, 1);
  });

  testWidgets('at most three suggestions show, on open and after a wish', (
    tester,
  ) async {
    final many = [
      for (var i = 1; i <= 5; i++)
        RecipeFactory.build(id: 'f$i', title: 'Fisk $i', mealType: 'Middag'),
    ];
    readPool = () async => many;
    await open(tester, MealSlot.middag);

    expect(
      find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('empty-cell-pick-'),
      ),
      findsNWidgets(3),
    );

    await tester.enterText(
      find.byKey(const ValueKey('empty-cell-wish')),
      'fisk',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('empty-cell-pick-'),
      ),
      findsNWidgets(3),
    );
  });

  testWidgets('a failed pool read still leaves search and the wish field', (
    tester,
  ) async {
    readPool = () async => throw StateError('no pool');
    await open(tester, MealSlot.middag);

    expect(find.text('Sök bland alla recept'), findsOneWidget);
    expect(find.byKey(const ValueKey('empty-cell-wish')), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('empty-cell-pick-'),
      ),
      findsNothing,
    );
  });

  group('a week with a wish (BUT-2628)', () {
    const allPicks = ['cashew', 'safe', 'meat', 'slow'];

    Finder pick(String id) => find.byKey(ValueKey('empty-cell-pick-$id'));

    Future<void> openWished(WidgetTester tester, String wish) async {
      SharedPreferences.setMockInitialValues({});
      await TestServiceLocator.initialize();
      prod_di.ServiceLocator.initialize(DIContainer());
      addTearDown(() async {
        prod_di.ServiceLocator.reset();
        await TestServiceLocator.reset();
      });
      final wishes = WeekWishes(
        currentUserId: () => 'u',
        loadLexicon: () => const CodeLexiconProvider().load(),
      );
      TestServiceLocator.registerMock<WeekWishes>(wishes);
      final empty = WeeklyMenuPlan.empty(
        userId: 'u',
        date: DateTime(2026, 12, 7),
      );
      // A week with no dishes follows no wish, so one dish stands in it.
      final plan = empty.copyWith(
        entries: [
          WeeklyMenuPlanEntry.create(
            day: DayOfWeek.mon,
            slot: MealSlot.middag,
            recipeId: 'other',
            recipeTitle: 'Annat',
          ),
        ],
      );
      when(() => vm.plan).thenReturn(plan);
      await wishes.record(plan.weekStartDate, wish, adds: false);
      readPool = () async => [cashewWok(), meatDish(), slowVeg(), safeVeg()];
      await open(tester, MealSlot.middag);
    }

    Future<void> type(WidgetTester tester, String text) async {
      await tester.enterText(
        find.byKey(const ValueKey('empty-cell-wish')),
        text,
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
    }

    List<String> shown() => [
      for (final id in allPicks)
        if (pick(id).evaluate().isNotEmpty) id,
    ];

    testWidgets('"utan nötter": neither the picks nor the typed search offer '
        'the cashew wok', (tester) async {
      await openWished(tester, 'utan nötter');

      expect(shown(), unorderedEquals(['safe', 'meat', 'slow']));

      for (final text in ['cashewnötter', 'vegansk wok', 'kräftor', '']) {
        await type(tester, text);
        expect(pick('cashew'), findsNothing, reason: 'typed "$text"');
      }
    });

    testWidgets('diet and time bind the picks, not what is typed', (
      tester,
    ) async {
      await openWished(tester, 'vegetariskt, max 30 min, utan nötter');

      expect(shown(), ['safe']);

      await type(tester, 'rotfrukt');
      expect(shown(), ['slow']);

      await type(tester, 'köttfärs');
      expect(shown(), ['meat']);

      await type(tester, 'cashew');
      expect(pick('cashew'), findsNothing);
    });
  });
}
