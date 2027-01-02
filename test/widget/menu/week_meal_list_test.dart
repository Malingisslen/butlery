/// The week's list (meny-inkop step 5c): one meal type at a time, seven day
/// rows, and a move only through a row's handle.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/viewmodels/menu/week_entry_choices.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/week_trip_overlay_manager.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/menu/calendar/box_actions.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_list.dart';

import '../../infrastructure/helpers/no_trips.dart';
import '../../infrastructure/factories/recipe_factory.dart';

class _MockTrips extends Mock implements WeekTripOverlayManager {}

class _MockVm extends Mock implements WeeklyMenuPlanViewModel {}

WeeklyMenuPlanEntry _e(DayOfWeek d, MealSlot s, String t) =>
    WeeklyMenuPlanEntry.create(
      day: d,
      slot: s,
      recipeId: 'r-$t',
      recipeTitle: t,
    );

void main() {
  late _MockVm vm;
  late List<WeeklyMenuPlanEntry> entries;
  final taps = <String>[];

  setUp(() {
    taps.clear();
    vm = _MockVm();
    when(
      () => vm.guestDishesOfMove(
        any(),
        toDay: any(named: 'toDay'),
        toSlot: any(named: 'toSlot'),
      ),
    ).thenReturn(const []);
    when(() => vm.tripOverlay).thenReturn(noTrips());
    entries = [
      _e(DayOfWeek.mon, MealSlot.middag, 'Soppa'),
      _e(DayOfWeek.wed, MealSlot.middag, 'Pasta'),
      _e(DayOfWeek.tue, MealSlot.lunch, 'Sallad'),
    ];
    when(() => vm.entriesAt(any(), any())).thenAnswer((i) {
      final d = i.positionalArguments[0] as DayOfWeek;
      final s = i.positionalArguments[1] as MealSlot;
      return entries.where((e) => e.day == d && e.slot == s).toList();
    });
    when(() => vm.isAllergenUnsafe(any())).thenReturn(false);
    when(() => vm.isAllergenUnchecked(any())).thenReturn(false);
    when(() => vm.isRecentlyPlaced(any())).thenReturn(false);
    when(() => vm.boxAt(any(), any())).thenReturn(null);
    when(() => vm.boxTitle(any(), any())).thenReturn(null);
    when(() => vm.entryTitle(any())).thenAnswer(
      (i) => (i.positionalArguments.first as WeeklyMenuPlanEntry).recipeTitle,
    );
    when(
      () => vm.moveEntry(
        entryId: any(named: 'entryId'),
        toDay: any(named: 'toDay'),
        toSlot: any(named: 'toSlot'),
      ),
    ).thenAnswer((_) async => true);
  });

  Widget host({
    DateTime? weekStart,
    List<HouseholdRosterMember> roster = const [],
    Map<DayOfWeek, Map<MealSlot, int>> eaterCounts = const {},
    Map<DayOfWeek, Map<MealSlot, List<String>>> presence = const {},
    Map<BoxSlot, Lunchbox> boxes = const {},
  }) => MaterialApp(
    locale: const Locale('sv'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    theme: AppTheme.lightTheme,
    home: Scaffold(
      body: SingleChildScrollView(
        child: WeekMealList(
          vm: vm,
          plan: WeeklyMenuPlan(
            id: 'u1_2026-W16',
            userId: 'u1',
            weekStartDate: weekStart ?? DateTime.utc(2026, 4, 13),
            entries: entries,
            eaterCounts: eaterCounts,
            presenceBySlot: presence,
            lunchboxes: boxes,
            createdAt: DateTime.utc(2026, 4, 13),
            updatedAt: DateTime.utc(2026, 4, 13),
          ),
          onTapEmptySlot: (d, s) => taps.add('${d.name}-${s.name}'),
          onTapMeal: (d, s) => taps.add('meal-${d.name}-${s.name}'),
          onTapOvrigt: (d) => taps.add('ovrigt-${d.name}'),
          onTapBox: (d, s) => taps.add('box-${d.name}-${s.name}'),
          roster: roster,
        ),
      ),
    ),
  );

  setUpAll(() {
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
    registerFallbackValue(
      WeeklyMenuPlan(
        id: 'x',
        userId: 'x',
        weekStartDate: DateTime.utc(2026, 4, 13),
        entries: const [],
        createdAt: DateTime.utc(2026, 4, 13),
        updatedAt: DateTime.utc(2026, 4, 13),
      ),
    );
    registerFallbackValue(
      _e(DayOfWeek.mon, MealSlot.middag, 'x'),
    );
  });

  testWidgets('shows middag first with counts on the three buttons', (
    tester,
  ) async {
    await tester.pumpWidget(host());

    expect(find.text('Middag 2'), findsOneWidget);
    expect(find.text('Lunch 1'), findsOneWidget);
    expect(find.text('Övrigt 0'), findsOneWidget);
    expect(find.text('Soppa'), findsOneWidget);
    expect(find.text('Pasta'), findsOneWidget);
    expect(find.text('Sallad'), findsNothing);
    expect(find.text('Lägg till middag'), findsNWidgets(5));
  });

  testWidgets('a row names its weekday with the date of the month', (
    tester,
  ) async {
    await tester.pumpWidget(host());

    expect(find.text('Mån 13'), findsOneWidget);
    expect(find.text('Sön 19'), findsOneWidget);
  });

  testWidgets('each of the seven day rows is ruled off with a hairline', (
    tester,
  ) async {
    await tester.pumpWidget(host());

    final rows = find.byType(ButleryItemRow);
    expect(rows, findsNWidgets(7));
    for (final row in tester.widgetList<ButleryItemRow>(rows)) {
      expect(row.hairline, isTrue);
    }
  });

  testWidgets('today carries I DAG on its row, in this week only', (
    tester,
  ) async {
    await withClock(Clock.fixed(DateTime(2026, 4, 15, 12)), () async {
      await tester.pumpWidget(host(weekStart: DateTime(2026, 4, 13)));
      expect(find.text('I DAG'), findsOneWidget);
    });
    await withClock(Clock.fixed(DateTime(2026, 4, 22, 12)), () async {
      await tester.pumpWidget(host(weekStart: DateTime(2026, 4, 13)));
      expect(find.text('I DAG'), findsNothing);
    });
  });

  testWidgets('a household of two says how many eat; one person does not', (
    tester,
  ) async {
    const me = HouseholdRosterMember(
      memberId: 'u1',
      type: HouseholdMemberType.user,
      displayName: 'Malin',
      isMinor: false,
    );
    const ester = HouseholdRosterMember(
      memberId: 'd1',
      type: HouseholdMemberType.profile,
      displayName: 'Ester',
      isMinor: true,
    );
    await tester.pumpWidget(host(roster: const [me, ester]));
    expect(find.text('· 2 äter'), findsNWidgets(2));

    await tester.pumpWidget(host(roster: const [me]));
    expect(find.textContaining('äter'), findsNothing);
  });

  group('the eaters line', () {
    const me = HouseholdRosterMember(
      memberId: 'u1',
      type: HouseholdMemberType.user,
      displayName: 'Malin',
      isMinor: false,
    );
    const ester = HouseholdRosterMember(
      memberId: 'd1',
      type: HouseholdMemberType.profile,
      displayName: 'Ester',
      isMinor: true,
    );

    testWidgets('a guest count wins over the household', (tester) async {
      await tester.pumpWidget(
        host(
          roster: const [me, ester],
          eaterCounts: {
            DayOfWeek.mon: {MealSlot.middag: 5},
          },
        ),
      );

      expect(find.text('· 5 äter'), findsOneWidget);
      expect(find.text('· 2 äter'), findsOneWidget);
    });

    testWidgets('someone marked away is left out of the count', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          roster: const [me, ester],
          presence: {
            DayOfWeek.wed: {
              MealSlot.middag: ['u1'],
            },
          },
        ),
      );

      expect(find.text('· 1 äter'), findsOneWidget);
      expect(find.text('· 2 äter'), findsOneWidget);
    });

    testWidgets('another member on a trip is left out, that day only', (
      tester,
    ) async {
      final trips = _MockTrips();
      when(
        () => trips.eatersWithoutOtherTravellers(
          any(),
          any(),
          any(),
          any(),
          any(),
        ),
      ).thenAnswer((i) {
        final eaters = i.positionalArguments[3] as int;
        return i.positionalArguments[1] == DayOfWeek.wed ? eaters - 1 : eaters;
      });
      when(() => vm.tripOverlay).thenReturn(trips);
      await tester.pumpWidget(host(roster: const [me, ester]));

      expect(find.text('· 1 äter'), findsOneWidget);
      expect(find.text('· 2 äter'), findsOneWidget);
    });

    testWidgets('lunchboxes made from the dinner are counted beside it', (
      tester,
    ) async {
      const boxes = {
        (day: DayOfWeek.tue, slot: MealSlot.lunch): Lunchbox(
          source: LunchboxSource.leftovers,
          fromDay: DayOfWeek.mon,
          portions: 3,
        ),
      };
      await tester.pumpWidget(
        host(roster: const [me, ester], boxes: boxes),
      );
      expect(find.text('· 2 + 3 lådor'), findsOneWidget);

      await tester.pumpWidget(host(roster: const [me], boxes: boxes));
      expect(find.text('· 3 lådor'), findsOneWidget);
    });
  });

  testWidgets('a freshly placed dish is marked Ny under its name', (
    tester,
  ) async {
    when(() => vm.isRecentlyPlaced(entries.first.id)).thenReturn(true);
    await tester.pumpWidget(host());

    expect(find.text('· Ny'), findsOneWidget);
  });

  testWidgets('a dish nobody can eat says so, in words and not only by icon', (
    tester,
  ) async {
    when(() => vm.isAllergenUnsafe(entries.first.id)).thenReturn(true);
    await tester.pumpWidget(host());

    expect(
      find.text('Innehåller något som någon hemma undviker'),
      findsOneWidget,
    );
  });

  testWidgets('an unchecked dish is never shown as safe', (tester) async {
    when(() => vm.isAllergenUnchecked(entries.first.id)).thenReturn(true);
    await tester.pumpWidget(host());

    expect(find.text('Ej bedömd för allergier'), findsOneWidget);
  });

  testWidgets('"contains" wins when a dish is both unsafe and unchecked', (
    tester,
  ) async {
    when(() => vm.isAllergenUnsafe(entries.first.id)).thenReturn(true);
    when(() => vm.isAllergenUnchecked(entries.first.id)).thenReturn(true);
    await tester.pumpWidget(host());

    expect(find.text('Ej bedömd för allergier'), findsNothing);
    expect(
      find.text('Innehåller något som någon hemma undviker'),
      findsOneWidget,
    );
  });

  group('a dish whose recipe offers a choice', () {
    EntryChoiceNote note({int more = 0}) => EntryChoiceNote(
      variant: const EntryVariant(
        ingredientIndex: 0,
        lineHash: '0123456789abcdef',
        chosen: 'margarin',
        reasonKey: 'mjölk',
        auto: true,
      ),
      original: 'smör',
      more: more,
    );

    testWidgets('says there is more than the first choice', (tester) async {
      when(() => vm.choiceNoteFor(entries[0])).thenReturn(note(more: 1));
      await tester.pumpWidget(host());

      expect(find.text('Margarin i stället för smör · +1'), findsOneWidget);
    });

    testWidgets('says what the week chose', (tester) async {
      when(() => vm.choiceNoteFor(entries[0])).thenReturn(note());
      await tester.pumpWidget(host());

      expect(find.text('Margarin i stället för smör'), findsOneWidget);
    });

    testWidgets('says nothing of it on a dish someone cannot eat', (
      tester,
    ) async {
      when(() => vm.choiceNoteFor(entries[0])).thenReturn(note());
      when(() => vm.isAllergenUnsafe(entries[0].id)).thenReturn(true);
      await tester.pumpWidget(host());

      expect(
        find.text('Innehåller något som någon hemma undviker'),
        findsOneWidget,
      );
      expect(find.text('Margarin i stället för smör'), findsNothing);
    });
  });

  group('a swapped dish', () {
    const swapped = WeeklyMenuPlanEntry(
      id: 'e-swapped',
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: 'r-pasta',
      recipeTitle: 'Pasta',
      previousRecipeId: 'r-tacos',
      previousRecipeTitle: 'Tacos',
    );
    final swapBack = find.byKey(
      const ValueKey('week-list-swap-back-e-swapped'),
    );

    setUp(() {
      entries[0] = swapped;
      when(
        () => vm.replaceEntryRecipe(
          entryId: any(named: 'entryId'),
          recipeId: any(named: 'recipeId'),
          recipeTitle: any(named: 'recipeTitle'),
          recipeImageUrl: any(named: 'recipeImageUrl'),
        ),
      ).thenAnswer((_) async => true);
    });

    List<String> metaLine(WidgetTester tester) {
      final wrap = find.ancestor(
        of: find.text('· Bytt från Tacos'),
        matching: find.byType(Wrap),
      );
      return tester
          .widgetList<Text>(
            find.descendant(of: wrap.first, matching: find.byType(Text)),
          )
          .map((t) => t.data!)
          .toList();
    }

    testWidgets('says what it replaced after the safety line, and folds the '
        'rest into +N', (tester) async {
      when(() => vm.isAllergenUnsafe(swapped.id)).thenReturn(true);
      when(() => vm.isRecentlyPlaced(swapped.id)).thenReturn(true);
      const me = HouseholdRosterMember(
        memberId: 'u1',
        type: HouseholdMemberType.user,
        displayName: 'Malin',
        isMinor: false,
      );
      const ester = HouseholdRosterMember(
        memberId: 'd1',
        type: HouseholdMemberType.profile,
        displayName: 'Ester',
        isMinor: true,
      );
      await tester.pumpWidget(host(roster: const [me, ester]));

      expect(metaLine(tester), [
        'Innehåller något som någon hemma undviker',
        '· Bytt från Tacos',
        '· +2',
      ]);
    });

    testWidgets('names the old dish by its current title when it is loaded', (
      tester,
    ) async {
      when(
        () => vm.resolveForNavigation('r-tacos'),
      ).thenReturn(RecipeFactory.build(id: 'r-tacos', title: 'Fredagstacos'));
      await tester.pumpWidget(host());

      expect(find.text('· Bytt från Fredagstacos'), findsOneWidget);
    });

    testWidgets('offers no Byt tillbaka while the old recipe is not loaded, '
        'since the swap back needs it for the allergen check', (tester) async {
      await tester.pumpWidget(host());

      expect(find.text('· Bytt från Tacos'), findsOneWidget);
      expect(swapBack, findsNothing);
    });

    testWidgets('Byt tillbaka is a named 48 px button before the handle that '
        'swaps back, and Ångra swaps again', (tester) async {
      when(
        () => vm.resolveForNavigation('r-tacos'),
      ).thenReturn(RecipeFactory.build(id: 'r-tacos', title: 'Tacos'));
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(host());

        expect(
          find.bySemanticsLabel(RegExp('Byt tillbaka till Tacos')),
          findsOneWidget,
        );
        final size = tester.getSize(swapBack);
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
        final drag = find.descendant(
          of: find.byKey(const ValueKey('week-list-mon')),
          matching: find.byType(ReorderableDragStartListener),
        );
        expect(
          tester.getCenter(swapBack).dx,
          lessThan(tester.getCenter(drag).dx),
        );

        await tester.tap(swapBack);
        await tester.pumpAndSettle();

        verify(
          () => vm.replaceEntryRecipe(
            entryId: swapped.id,
            recipeId: 'r-tacos',
            recipeTitle: 'Tacos',
          ),
        ).called(1);
        expect(find.textContaining('Pasta bytt mot Tacos'), findsOneWidget);

        await tester.tap(find.text('Ångra'));
        await tester.pumpAndSettle();

        verify(
          () => vm.replaceEntryRecipe(
            entryId: swapped.id,
            recipeId: 'r-pasta',
            recipeTitle: 'Pasta',
            recipeImageUrl: null,
          ),
        ).called(1);
      } finally {
        handle.dispose();
      }
    });
  });

  testWidgets('a button switches the meal and keeps seven rows', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('Lunch 1'));
    await tester.pump();

    expect(find.text('Sallad'), findsOneWidget);
    expect(find.text('Soppa'), findsNothing);
    expect(find.text('Lägg till lunch'), findsNWidgets(6));
  });

  testWidgets('tapping an empty row asks to add that meal', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('Lägg till middag').first);

    expect(taps, ['tue-middag']);
  });

  testWidgets('tapping a dish opens its actions', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('Soppa'));

    expect(taps, ['meal-mon-middag']);
  });

  testWidgets('tapping a row under Övrigt opens that day', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('Övrigt 0'));
    await tester.pump();
    await tester.tap(find.text('Lägg till övrigt').first);

    expect(taps, ['ovrigt-mon']);
  });

  /// Drags the handle of [dish] down by [rows] day rows and returns the
  /// captured (entryId, toDay, toSlot) of the one move that was asked for.
  Future<List<dynamic>> dragDown(
    WidgetTester tester,
    String dish,
    int rows,
  ) async {
    final pitch =
        tester.getTopLeft(find.byKey(const ValueKey('week-list-tue'))).dy -
        tester.getTopLeft(find.byKey(const ValueKey('week-list-mon'))).dy;
    final row = find.ancestor(
      of: find.text(dish),
      matching: find.byType(KeyedSubtree),
    );
    final handle = find.descendant(
      of: row.first,
      matching: find.byType(ReorderableDragStartListener),
    );
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    final steps = 10;
    for (var i = 0; i < steps; i++) {
      await gesture.moveBy(Offset(0, (pitch * rows + 2) / steps));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    return verify(
      () => vm.moveEntry(
        entryId: captureAny(named: 'entryId'),
        toDay: captureAny(named: 'toDay'),
        toSlot: captureAny(named: 'toSlot'),
      ),
    ).captured;
  }

  testWidgets('a day that holds a box shows it and opens it on tap', (
    tester,
  ) async {
    when(() => vm.boxAt(DayOfWeek.fri, MealSlot.middag)).thenReturn(
      const Lunchbox(source: LunchboxSource.leftovers, fromDay: DayOfWeek.mon),
    );
    when(
      () => vm.boxTitle(DayOfWeek.fri, MealSlot.middag),
    ).thenReturn('Gryta');
    await tester.pumpWidget(host());

    expect(find.text('Gryta'), findsOneWidget);
    expect(find.text('Lägg till middag'), findsNWidgets(4));
    expect(find.text('Middag 3'), findsOneWidget);

    await tester.tap(find.text('Gryta'));

    expect(taps, ['box-fri-middag']);
    expect(find.byType(ReorderableDragStartListener), findsNWidgets(2));
  });

  testWidgets('the meal button counts a lunch that is a box', (tester) async {
    entries.removeWhere((e) => e.slot == MealSlot.lunch);
    when(() => vm.boxAt(DayOfWeek.fri, MealSlot.lunch)).thenReturn(
      const Lunchbox(source: LunchboxSource.prepDay, recipeId: 'r-box'),
    );
    await tester.pumpWidget(host());

    expect(find.text('Lunch 1'), findsOneWidget);
  });

  testWidgets('dragging a middag one row down moves it one day, as a middag', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    final captured = await dragDown(tester, 'Soppa', 1);

    expect(captured, [entries.first.id, DayOfWeek.tue, MealSlot.middag]);
  });

  testWidgets('dragging a lunch keeps it a lunch', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('Lunch 1'));
    await tester.pump();
    final captured = await dragDown(tester, 'Sallad', 1);

    expect(captured, [entries[2].id, DayOfWeek.wed, MealSlot.lunch]);
  });

  testWidgets('the handle says which dish it moves', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(host());

      expect(
        find.bySemanticsLabel(RegExp('Dra Soppa till en annan dag')),
        findsOneWidget,
      );
    } finally {
      handle.dispose();
    }
  });

  testWidgets('a dish under Övrigt opens the day, not the recipe', (
    tester,
  ) async {
    entries.add(_e(DayOfWeek.thu, MealSlot.ovrigt, 'Bröd'));
    await tester.pumpWidget(host());
    await tester.tap(find.text('Övrigt 1'));
    await tester.pump();
    await tester.tap(find.text('Bröd'));

    expect(taps, ['ovrigt-thu']);
  });

  testWidgets('a row without a dish has no handle to drag', (tester) async {
    await tester.pumpWidget(host());

    expect(find.byType(ReorderableDragStartListener), findsNWidgets(2));
  });

  group('what the household cannot eat is said of boxes and hidden dishes '
      '(BUT-2761)', () {
    const unsafe = 'Innehåller något som någon hemma undviker';
    const unjudged = 'Ej bedömd för allergier';
    const day = DayOfWeek.thu;

    void box(MealSlot slot, LunchboxVerdict verdict, {String? title}) {
      when(() => vm.boxAt(day, slot)).thenReturn(
        const Lunchbox(source: LunchboxSource.prepDay, recipeId: 'r-box'),
      );
      when(() => vm.boxTitle(day, slot)).thenReturn(title);
      when(() => vm.boxVerdict(day, slot)).thenReturn(verdict);
    }

    Future<void> show(WidgetTester tester, String meal) async {
      await tester.pumpWidget(host());
      await tester.tap(find.textContaining(meal));
      await tester.pumpAndSettle();
    }

    for (final (verdict, line) in [
      (LunchboxVerdict.unsafe, unsafe),
      (LunchboxVerdict.unjudged, unjudged),
      (LunchboxVerdict.safe, null),
    ]) {
      testWidgets('a lunchbox on an ordinary day, ${verdict.name}', (
        tester,
      ) async {
        box(MealSlot.lunch, verdict, title: 'Gryta');
        await show(tester, 'Lunch');

        expect(find.text('Gryta'), findsOneWidget);
        expect(find.text(unsafe), line == unsafe ? findsOne : findsNothing);
        expect(find.text(unjudged), line == unjudged ? findsOne : findsNothing);
      });
    }

    // The list stands on middag, so the lunch box is drawn by the sheet alone.
    for (final (verdict, line) in [
      (LunchboxVerdict.unsafe, unsafe),
      (LunchboxVerdict.unjudged, unjudged),
      (LunchboxVerdict.safe, null),
    ]) {
      testWidgets('the sheet of a tapped box, ${verdict.name}', (tester) async {
        box(MealSlot.lunch, verdict, title: 'Gryta');
        await tester.pumpWidget(host());
        unawaited(
          showBoxActions(
            tester.element(find.byType(WeekMealList)),
            vm: vm,
            day: day,
            slot: MealSlot.lunch,
            openEditor: () async {},
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Gryta'), findsOneWidget);
        expect(find.text(unsafe), line == unsafe ? findsOne : findsNothing);
        expect(find.text(unjudged), line == unjudged ? findsOne : findsNothing);
      });
    }

    testWidgets('a box without a dish is no empty place', (tester) async {
      box(MealSlot.lunch, LunchboxVerdict.unjudged);
      await show(tester, 'Lunch');

      expect(find.text('Rätt saknas'), findsOneWidget);
      expect(find.text(unjudged), findsOneWidget);
    });

    testWidgets('a box alone under Övrigt is shown, warned of and opened', (
      tester,
    ) async {
      box(MealSlot.ovrigt, LunchboxVerdict.unsafe, title: 'Gryta');
      await show(tester, 'Övrigt');

      expect(find.text(unsafe), findsOneWidget);
      await tester.tap(find.text('Gryta'));
      // The sheet has the box and "Lägg till rätt".
      expect(taps, ['ovrigt-thu']);
    });

    testWidgets('beside a dish the box and every further dish are named with '
        'their warnings', (tester) async {
      entries = [
        _e(day, MealSlot.ovrigt, 'Bullar'),
        _e(day, MealSlot.ovrigt, 'Nötkaka'),
        _e(day, MealSlot.ovrigt, 'Saft'),
      ];
      when(() => vm.isAllergenUnsafe(entries[1].id)).thenReturn(true);
      box(MealSlot.ovrigt, LunchboxVerdict.unjudged, title: 'Gryta');
      await show(tester, 'Övrigt');

      expect(find.text('Bullar'), findsOneWidget);
      expect(find.text('Matlåda: Gryta'), findsOneWidget);
      expect(find.text('Nötkaka'), findsOneWidget);
      expect(find.text('Saft'), findsOneWidget);
      expect(find.text(unsafe), findsOneWidget);
      expect(find.text(unjudged), findsOneWidget);
      await tester.tap(find.text('Bullar'));
      expect(taps, ['ovrigt-thu']);
    });
  });
}
