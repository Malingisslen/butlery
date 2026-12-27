/// BUT-2548: "Nästa vecka är också fylld · Visa" under the week header, on
/// the calendar itself. The view model, the calendar and the pair store are
/// the app's; the week and list reads are stand-ins.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/shopping/two_week_pair_store.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/paired_week_line.dart';
import 'package:butlery/widgets/menu/calendar_weekly_menu_widget.dart';

import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';

class _MockService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
  @override
  Stream<String?> get weekWrites => const Stream.empty();
  @override
  Stream<LateWeekConflict> get lateConflicts => const Stream.empty();
}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

// Vecka 53 and vecka 1.
final _first = DateTime(2026, 12, 28);
final _second = DateTime(2027, 1, 4);
final _duringFirst = DateTime(2026, 12, 29, 9);

WeeklyMenuPlan _week(DateTime week, {required bool empty}) => WeeklyMenuPlan(
  id: IsoWeekUtils.weekIdFor('u1', week),
  userId: 'u1',
  weekStartDate: week,
  entries: [
    if (!empty)
      WeeklyMenuPlanEntry(
        id: 'e-${week.day}',
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipeId: 'r1',
        recipeTitle: 'Linssoppa',
      ),
  ],
  createdAt: DateTime(2026, 12),
  updatedAt: DateTime(2026, 12),
);

void main() {
  late _MockService service;
  late _MockShopping shopping;
  late TwoWeekPairStore pairs;
  late WeeklyMenuPlanViewModel vm;
  late Set<DateTime> emptyWeeks;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(DateTime(2026));
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    service = _MockService();
    shopping = _MockShopping();
    emptyWeeks = {};
    final recipes = _MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenReturn(null);
    when(() => recipes.recipes).thenReturn(const []);
    when(() => service.overflowTrayOwnerId).thenReturn('u1');
    when(() => service.readWeek(any())).thenAnswer((invocation) async {
      final week = IsoWeekUtils.weekStartOf(
        invocation.positionalArguments.first as DateTime,
      );
      return WeeklyMenuPlanRead(
        plan: _week(week, empty: emptyWeeks.contains(week)),
        readFailed: false,
      );
    });
    pairs = TwoWeekPairStore(
      await SharedPreferences.getInstance(),
      () => 'u1',
    );
    vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: shopping,
      weekPairs: pairs,
    );
  });

  tearDown(() => vm.dispose());

  /// Opens the calendar on [week] with today at [now].
  Future<void> open(
    WidgetTester tester,
    DateTime week, {
    DateTime? now,
    bool paired = true,
    double textScale = 1,
    required Future<void> Function() body,
  }) => withClock(Clock.fixed(now ?? _duringFirst), () async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    if (paired) await pairs.write((first: _first, householdId: null));
    await vm.loadWeek(week);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: ChangeNotifierProvider<WeeklyMenuPlanViewModel>.value(
          value: vm,
          child: const Scaffold(
            body: SingleChildScrollView(child: CalendarWeeklyMenuWidget()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await body();
  });

  String line(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(PairedWeekLine.textKey)).data!;

  testWidgets('on this week it says next week is filled too, and Visa goes '
      'there and says it the other way round', (tester) async {
    await open(
      tester,
      _first,
      body: () async {
        expect(line(tester), 'Nästa vecka är också fylld');

        await tester.tap(find.byKey(PairedWeekLine.showKey));
        await tester.pumpAndSettle();

        expect(vm.currentWeekStart, _second);
        expect(line(tester), 'Denna vecka är också fylld');

        await tester.tap(find.byKey(PairedWeekLine.showKey));
        await tester.pumpAndSettle();
        expect(vm.currentWeekStart, _first);
      },
    );
  });

  testWidgets('with both weeks ahead the other one is named by its number', (
    tester,
  ) async {
    await open(
      tester,
      _first,
      now: DateTime(2026, 12, 22, 9),
      body: () async => expect(line(tester), 'Vecka 1 är också fylld'),
    );
  });

  testWidgets('a screen reader hears which week Visa goes to', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await open(
        tester,
        _first,
        body: () async => expect(
          tester.getSemantics(find.bySemanticsLabel('Visa vecka 1')),
          isSemantics(isButton: true, hasTapAction: true),
        ),
      );
    } finally {
      handle.dispose();
    }
  });

  testWidgets('no line without a pair', (tester) async {
    await open(
      tester,
      _first,
      paired: false,
      body: () async =>
          expect(find.byKey(PairedWeekLine.textKey), findsNothing),
    );
  });

  testWidgets("no line for a household's pair on a person's own week", (
    tester,
  ) async {
    await pairs.write((first: _first, householdId: 'h1'));
    await open(
      tester,
      _first,
      paired: false,
      body: () async {
        expect(vm.plan!.entries, isNotEmpty);
        expect(find.byKey(PairedWeekLine.textKey), findsNothing);
      },
    );
  });

  testWidgets('no line on an empty week', (tester) async {
    emptyWeeks = {_first};
    await open(
      tester,
      _first,
      body: () async =>
          expect(find.byKey(PairedWeekLine.textKey), findsNothing),
    );
  });

  testWidgets('no line while dishes are being selected', (tester) async {
    await open(
      tester,
      _first,
      body: () async {
        vm.beginSelection();
        await tester.pump();
        expect(find.byKey(PairedWeekLine.textKey), findsNothing);
      },
    );
  });

  testWidgets('once sent, the rows on the list say which week it is', (
    tester,
  ) async {
    when(() => shopping.weekSentWith(_first)).thenReturn(_second);
    await open(
      tester,
      _first,
      paired: false,
      body: () async => expect(line(tester), 'Nästa vecka är också fylld'),
    );
  });

  testWidgets('at 200 % text on a 360 dp phone it wraps without overflow', (
    tester,
  ) async {
    await open(
      tester,
      _first,
      textScale: 2,
      body: () async {
        expect(tester.takeException(), isNull);
        expect(line(tester), 'Nästa vecka är också fylld');
      },
    );
  });
}
