/// The household week on the calendar (BUT-2561 del 2c): "Ändrad av" under
/// another member's dish, the one line for a big save, the top row, and the
/// view an account that cannot edit gets.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/widgets/menu/calendar/calendar_markers.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/seen_changes_store.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';
import 'package:butlery/widgets/menu/calendar_weekly_menu_widget.dart';
import 'package:butlery/widgets/menu/calendar/calendar_household_cells.dart';
import 'package:butlery/widgets/menu/household_week_line.dart';

import '../../test_support/base_unit_test.dart';
import '../../test_support/own_recipes_only.dart';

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

final _now = DateTime(2026, 12, 9, 12);
final _monday = DateTime(2026, 12, 7);

WeeklyMenuPlanEntry _dish(
  String id,
  DayOfWeek day,
  String title, {
  String? by,
  Duration ago = const Duration(hours: 1),
}) => WeeklyMenuPlanEntry(
  id: id,
  day: day,
  slot: MealSlot.middag,
  recipeId: 'r-$id',
  recipeTitle: title,
  changed: by == null ? null : ChangeStamp(by: by, at: _now.subtract(ago)),
);

WeeklyMenuPlan _week(List<WeeklyMenuPlanEntry> entries, {String? household}) =>
    WeeklyMenuPlan(
      id: 'hh1_2026-W50',
      userId: 'hh1',
      weekStartDate: _monday,
      entries: entries,
      createdAt: _monday,
      updatedAt: _monday,
      householdId: household,
    );

/// Leaving the week counts it as seen, and that write is debounced: let it
/// run before the test ends.
Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  late _MockService service;
  late _MockRecipes recipes;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_week(const []));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service = _MockService();
    recipes = _MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenReturn(null);
  });

  Future<HouseholdWeekViewModel?> pump(
    WidgetTester tester,
    WeeklyMenuPlan plan, {
    bool household = true,
    bool adult = true,
    double textScale = 1,
  }) async {
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
    );
    final vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
    );
    addTearDown(vm.dispose);
    final week = household
        ? HouseholdWeekViewModel(
            loadRoster: () async => [
              HouseholdRosterMember.fromUser(
                userId: 'me',
                displayName: 'Malin',
              ),
              HouseholdRosterMember.fromUser(
                userId: 'erik',
                displayName: 'Erik',
              ),
            ],
            currentUserId: () => 'me',
            isAdult: () => adult,
            seen: SeenChangesStore(writeDelay: Duration.zero),
          )
        : null;
    if (week != null) addTearDown(week.dispose);
    tester.view.physicalSize = const Size(360 * 3, 900 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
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
        home: MultiProvider(
          providers: [
            ChangeNotifierProvider<WeeklyMenuPlanViewModel>.value(value: vm),
            ChangeNotifierProvider<HouseholdWeekViewModel?>.value(value: week),
          ],
          child: const Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [HouseholdWeekLine(), CalendarWeeklyMenuWidget()],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return week;
  }

  testWidgets("another member's dish says who changed it, mine does not", (
    tester,
  ) async {
    await withClock(Clock.fixed(_now), () async {
      await pump(
        tester,
        _week([
          _dish('a', DayOfWeek.mon, 'Pannkakor', by: 'erik'),
          _dish('b', DayOfWeek.tue, 'Soppa', by: 'me'),
          _dish('c', DayOfWeek.wed, 'Gryta'),
        ], household: 'hh1'),
      );

      expect(find.byTooltip('Ändrad av Erik i dag'), findsOneWidget);
      expect(find.byKey(CalendarChangedDot.dotKey), findsOne);
      await _leave(tester);
    });
  });

  testWidgets('a dish from yesterday says yesterday, none after two days', (
    tester,
  ) async {
    await withClock(Clock.fixed(_now), () async {
      await pump(
        tester,
        _week([
          _dish(
            'a',
            DayOfWeek.mon,
            'Pannkakor',
            by: 'erik',
            ago: const Duration(hours: 20),
          ),
          _dish(
            'b',
            DayOfWeek.tue,
            'Soppa',
            by: 'erik',
            ago: const Duration(days: 3),
          ),
        ], household: 'hh1'),
      );

      expect(find.byTooltip('Ändrad av Erik i går'), findsOneWidget);
      expect(find.byKey(CalendarChangedDot.dotKey), findsOne);
      await _leave(tester);
    });
  });

  testWidgets('three dishes from one save become one line over the week', (
    tester,
  ) async {
    await withClock(Clock.fixed(_now), () async {
      final at = const Duration(hours: 1);
      await pump(
        tester,
        _week([
          _dish('a', DayOfWeek.mon, 'Pannkakor', by: 'erik', ago: at),
          _dish('b', DayOfWeek.tue, 'Soppa', by: 'erik', ago: at),
          _dish('c', DayOfWeek.wed, 'Gryta', by: 'erik', ago: at),
        ], household: 'hh1'),
      );

      expect(find.text('Erik ändrade veckan i dag'), findsOneWidget);
      expect(find.byType(HouseholdBulkChangeLine), findsOneWidget);
      expect(find.byKey(CalendarChangedDot.dotKey), findsNothing);
      await _leave(tester);
    });
  });

  testWidgets('a personal week shows no line and no top row', (tester) async {
    await withClock(Clock.fixed(_now), () async {
      await pump(
        tester,
        _week([_dish('a', DayOfWeek.mon, 'Pannkakor', by: 'erik')]),
        household: false,
      );

      expect(find.byKey(CalendarChangedDot.dotKey), findsNothing);
      expect(
        find.byKey(const ValueKey('veckomeny-household-line')),
        findsNothing,
      );
    });
  });

  testWidgets('the top row names the household for an adult', (tester) async {
    await withClock(Clock.fixed(_now), () async {
      await pump(tester, _week([], household: 'hh1'));

      expect(find.text('Hushållets vecka · Malin, Erik'), findsOneWidget);
    });
  });

  testWidgets('an account that cannot edit gets the wording, no plus and no '
      'controls', (tester) async {
    await withClock(Clock.fixed(_now), () async {
      await pump(
        tester,
        _week([
          _dish('a', DayOfWeek.mon, 'Pannkakor'),
        ], household: 'hh1'),
        adult: false,
      );

      expect(find.text('Hushållets vecka · bara vuxna ändrar'), findsOneWidget);
      expect(find.text('Inga rätter ännu'), findsWidgets);
      expect(find.byIcon(ButleryIcons.plus), findsNothing);
    });
  });

  Future<void> tapClearWeek(WidgetTester tester) async {
    final context = tester.element(find.byType(Scaffold).first);
    unawaited(
      clearWeekWithUndo(context, context.read<WeeklyMenuPlanViewModel>()),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('clearing a household week asks first, and Avbryt keeps it', (
    tester,
  ) async {
    await withClock(Clock.fixed(_now), () async {
      await pump(
        tester,
        _week([_dish('a', DayOfWeek.mon, 'Pannkakor')], household: 'hh1'),
      );

      await tapClearWeek(tester);
      expect(find.text('Rensa hela veckan för hushållet?'), findsOneWidget);
      await tester.tap(find.text('Avbryt'));
      await tester.pumpAndSettle();

      verifyNever(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      );
      expect(find.text('Pannkakor'), findsOneWidget);
      await _leave(tester);
    });
  });

  testWidgets('clearing a household week after the question saves it', (
    tester,
  ) async {
    await withClock(Clock.fixed(_now), () async {
      when(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      ).thenAnswer((_) async {});
      when(() => service.clearWeek(any())).thenAnswer(
        (i) => (i.positionalArguments.first as WeeklyMenuPlan).copyWith(
          entries: const [],
        ),
      );
      await pump(
        tester,
        _week([_dish('a', DayOfWeek.mon, 'Pannkakor')], household: 'hh1'),
      );

      await tapClearWeek(tester);
      await tester.tap(find.text('Rensa').last);
      await tester.pumpAndSettle();

      verify(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      ).called(1);
      await _leave(tester);
    });
  });

  testWidgets('clearing a personal week asks nothing', (tester) async {
    await withClock(Clock.fixed(_now), () async {
      when(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      ).thenAnswer((_) async {});
      when(() => service.clearWeek(any())).thenAnswer(
        (i) => (i.positionalArguments.first as WeeklyMenuPlan).copyWith(
          entries: const [],
        ),
      );
      await pump(
        tester,
        _week([_dish('a', DayOfWeek.mon, 'Pannkakor')]),
        household: false,
      );

      await tapClearWeek(tester);

      expect(find.text('Rensa hela veckan för hushållet?'), findsNothing);
      verify(
        () => service.saveRevision(any(), previous: any(named: 'previous')),
      ).called(1);
    });
  });

  testWidgets('an adult still gets the plus on an empty place', (tester) async {
    await withClock(Clock.fixed(_now), () async {
      await pump(
        tester,
        _week([_dish('a', DayOfWeek.mon, 'Pannkakor')], household: 'hh1'),
      );

      expect(find.text('Inga rätter ännu'), findsNothing);
      expect(find.byType(CalendarReadOnlyEmptyCell), findsNothing);
      // The finder the teenager case relies on does see a plus here.
      expect(find.byIcon(ButleryIcons.plus), findsWidgets);
    });
  });

  testWidgets('the week holds at 200 % text on 360 px', (tester) async {
    await withClock(Clock.fixed(_now), () async {
      final at = const Duration(hours: 1);
      await pump(
        tester,
        _week([
          _dish('a', DayOfWeek.mon, 'Pannkakor med sylt', by: 'erik', ago: at),
          _dish('b', DayOfWeek.tue, 'Soppa', by: 'erik', ago: at),
        ], household: 'hh1'),
        textScale: 2,
      );

      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Ändrad av Erik i dag'), findsWidgets);
      await _leave(tester);
    });
  });
}
