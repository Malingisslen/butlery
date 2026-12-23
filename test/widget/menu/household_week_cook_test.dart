/// Hushållet del 7, "Vem lagar": the dish sheet row, the picker, and the
/// letter box on the dish row. Only an adult on a household week may set a
/// cook; the name is looked up on the roster the week already loaded.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';
import 'package:butlery/widgets/menu/calendar/cook_picker_sheet.dart';
import 'package:butlery/widgets/menu/calendar/dish_sheet.dart';

import '../../test_support/base_unit_test.dart';
import 'household_week_harness.dart';

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(hhWeek(const []));
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.middag);
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  WeeklyMenuPlanEntry dish({String? cookId}) =>
      hhDish('a', DayOfWeek.mon, 'Pannkakor').withCook(cookId);

  void stubSetCook(HouseholdWeekRig rig) {
    when(
      () => rig.service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((_) async {});
    when(
      () => rig.service.setEntryCook(
        plan: any(named: 'plan'),
        entryId: any(named: 'entryId'),
        cookId: any(named: 'cookId'),
      ),
    ).thenAnswer((i) {
      final plan = i.namedArguments[#plan] as WeeklyMenuPlan;
      final cook = i.namedArguments[#cookId] as String?;
      return plan.copyWith(
        entries: [
          for (final e in plan.entries)
            e.id == i.namedArguments[#entryId] ? e.withCook(cook) : e,
        ],
      );
    });
  }

  group('the dish sheet row', () {
    testWidgets('an adult on a household week sees "Vem lagar?" and who', (
      tester,
    ) async {
      await withClock(Clock.fixed(hhNow), () async {
        await pumpHouseholdCalendar(tester, hhWeek([dish()]));
        await tester.tap(find.text('Pannkakor'));
        await tester.pumpAndSettle();

        expect(find.text('Vem lagar?'), findsOneWidget);
        expect(find.text('Ingen än'), findsOneWidget);
        await hhLeave(tester);
      });
    });

    testWidgets('the row says Du for me and the name for someone else', (
      tester,
    ) async {
      await withClock(Clock.fixed(hhNow), () async {
        await pumpHouseholdCalendar(tester, hhWeek([dish(cookId: 'me')]));
        await tester.tap(find.text('Pannkakor'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('dish-sheet-cook')),
            matching: find.text('Du'),
          ),
          findsOneWidget,
        );
        await hhLeave(tester);
      });
    });

    testWidgets('a person\'s own week has no such row', (tester) async {
      await withClock(Clock.fixed(hhNow), () async {
        await pumpHouseholdCalendar(
          tester,
          hhWeek([dish()], household: null),
        );
        await tester.tap(find.text('Pannkakor'));
        await tester.pumpAndSettle();

        expect(find.text('Flytta'), findsOneWidget);
        expect(find.text('Vem lagar?'), findsNothing);
        await hhLeave(tester);
      });
    });

    testWidgets('a teen opens no dish sheet, so no row', (tester) async {
      await withClock(Clock.fixed(hhNow), () async {
        await pumpHouseholdCalendar(
          tester,
          hhWeek([dish()]),
          adult: false,
        );
        await tester.tap(find.text('Pannkakor'));
        await tester.pumpAndSettle();

        expect(find.text('Vem lagar?'), findsNothing);
        expect(find.text('Flytta'), findsNothing);
        await hhLeave(tester);
      });
    });

    testWidgets('the sheet hides the row when given no value', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('sv'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: DishSheet(
              title: 'Soppa',
              subtitle: 'Mån',
              showWhoEats: false,
              loadSuggestions: () async => const SwapOffer([]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Vem lagar?'), findsNothing);
    });
  });

  group('choosing a cook', () {
    testWidgets('a pick from the sheet is saved on the dish', (tester) async {
      await withClock(Clock.fixed(hhNow), () async {
        final rig = await pumpHouseholdCalendar(tester, hhWeek([dish()]));
        stubSetCook(rig);

        await tester.tap(find.text('Pannkakor'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Vem lagar?'));
        await tester.pumpAndSettle();
        expect(find.text('Vem lagar på måndag?'), findsOneWidget);
        await tester.tap(find.byKey(CookPickerSheet.rowKey('erik')));
        await tester.pumpAndSettle();

        final saved =
            verify(
                  () => rig.service.saveRevision(
                    captureAny(),
                    previous: any(named: 'previous'),
                  ),
                ).captured.single
                as WeeklyMenuPlan;
        expect(saved.entries.single.cookId, 'erik');
        await hhLeave(tester);
      });
    });

    testWidgets('dismissing the picker changes nothing', (tester) async {
      await withClock(Clock.fixed(hhNow), () async {
        final rig = await pumpHouseholdCalendar(tester, hhWeek([dish()]));
        stubSetCook(rig);

        await tester.tap(find.text('Pannkakor'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Vem lagar?'));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        verifyNever(
          () => rig.service.setEntryCook(
            plan: any(named: 'plan'),
            entryId: any(named: 'entryId'),
            cookId: any(named: 'cookId'),
          ),
        );
        await hhLeave(tester);
      });
    });
  });

  group('the letter box on the dish row', () {
    testWidgets('shows when a cook with a name is set', (tester) async {
      await withClock(Clock.fixed(hhNow), () async {
        await pumpHouseholdCalendar(tester, hhWeek([dish(cookId: 'erik')]));
        expect(find.byKey(CalendarDishCell.cookKey), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(CalendarDishCell.cookKey),
            matching: find.text('ER'),
          ),
          findsOneWidget,
        );
        await hhLeave(tester);
      });
    });

    testWidgets('is absent with no cook, an unknown person or a own week', (
      tester,
    ) async {
      await withClock(Clock.fixed(hhNow), () async {
        await pumpHouseholdCalendar(tester, hhWeek([dish()]));
        expect(find.byKey(CalendarDishCell.cookKey), findsNothing);
        await hhLeave(tester);
      });
      await withClock(Clock.fixed(hhNow), () async {
        await pumpHouseholdCalendar(tester, hhWeek([dish(cookId: 'gone')]));
        expect(find.byKey(CalendarDishCell.cookKey), findsNothing);
        await hhLeave(tester);
      });
      await withClock(Clock.fixed(hhNow), () async {
        await pumpHouseholdCalendar(
          tester,
          hhWeek([dish(cookId: 'erik')], household: null),
        );
        expect(find.byKey(CalendarDishCell.cookKey), findsNothing);
        await hhLeave(tester);
      });
    });
  });

  group('CookPickerSheet', () {
    final roster = [
      ...hhRoster,
      const HouseholdRosterMember(
        memberId: 'kid1',
        type: HouseholdMemberType.profile,
        displayName: 'Lisa',
        isMinor: true,
      ),
    ];
    final results = <CookPick?>[];

    Future<void> open(WidgetTester tester, {String? current}) async {
      results.clear();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('sv'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => results.add(
                  await showModalBottomSheet<CookPick>(
                    context: context,
                    builder: (_) => CookPickerSheet(
                      dayName: 'tisdag',
                      roster: roster,
                      currentUserId: 'me',
                      currentCookId: current,
                    ),
                  ),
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

    bool selected(WidgetTester tester, Key key) =>
        tester.widget<ButleryItemRow>(find.byKey(key)).selected;

    testWidgets('lists Du first, then the others and children, then '
        'Ingen än', (tester) async {
      await open(tester);

      final ys = [
        for (final t in ['Du', 'Erik', 'Lisa', 'Ingen än'])
          tester.getTopLeft(find.text(t)).dy,
      ];
      expect(ys, orderedEquals([...ys]..sort()));
      expect(find.text('Malin'), findsNothing, reason: 'I am "Du", not twice');
      expect(find.text('Vem lagar på tisdag?'), findsOneWidget);
    });

    testWidgets('marks only the current cook', (tester) async {
      await open(tester, current: 'kid1');
      expect(selected(tester, CookPickerSheet.rowKey('kid1')), isTrue);
      expect(selected(tester, CookPickerSheet.rowKey('erik')), isFalse);
      expect(selected(tester, CookPickerSheet.nobodyKey), isFalse);
    });

    testWidgets('marks Ingen än when nobody cooks', (tester) async {
      await open(tester);
      expect(selected(tester, CookPickerSheet.nobodyKey), isTrue);
    });

    testWidgets('a tap returns that person\'s id', (tester) async {
      await open(tester);
      await tester.tap(find.text('Lisa'));
      await tester.pumpAndSettle();
      expect(results.single?.cookId, 'kid1');
    });

    testWidgets('Ingen än returns a pick of null, a dismissal returns null', (
      tester,
    ) async {
      await open(tester, current: 'me');
      await tester.tap(find.text('Ingen än'));
      await tester.pumpAndSettle();
      expect(results.single, isNotNull);
      expect(results.single!.cookId, isNull);

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(results.last, isNull);
    });
  });
}
