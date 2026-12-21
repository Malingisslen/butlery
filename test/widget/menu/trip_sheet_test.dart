// Hushållet del 5b: "Jag är bortrest". The sheet picks one contiguous range
// over the weeks, saves or removes the person's own trip, and the ⋮ row is
// offered to every member of a household week.

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/repositories/interfaces/household_trip_repository.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_root_actions.dart';
import 'package:butlery/widgets/common/dialogs/destructive_confirmation_dialog.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/menu/trip_sheet.dart';

class _MockMenu extends Mock implements MenuViewModel {}

class _MockPlan extends Mock implements WeeklyMenuPlanViewModel {}

class _Repo implements HouseholdTripRepository {
  final saved = <(DateTime, DateTime)>[];
  int deleted = 0;
  int reads = 0;
  List<HouseholdTrip> onServer = [];
  Object? failWith;

  @override
  Future<List<HouseholdTrip>> readTrips(String householdId) async {
    reads++;
    return onServer;
  }

  @override
  Future<void> saveOwnTrip(String h, DateTime from, DateTime to) async {
    if (failWith != null) throw failWith!;
    saved.add((from, to));
  }

  @override
  Future<void> deleteOwnTrip(String h) async {
    if (failWith != null) throw failWith!;
    deleted++;
  }
}

// Wednesday of the week of Monday 21 December 2026.
final _now = DateTime(2026, 12, 23, 10);

String _key(int y, int m, int d) =>
    'trip-day-${HouseholdTrip.formatDay(DateTime(y, m, d))}';

Finder _day(int y, int m, int d) => find.byKey(ValueKey(_key(y, m, d)));

void main() {
  late _Repo repo;
  late HouseholdTripService service;
  late int refreshes;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repo = _Repo();
    refreshes = 0;
    service = HouseholdTripService(
      repository: repo,
      currentUserId: () => 'malin',
    );
  });

  Future<void> seedTrip(DateTime from, DateTime to) async {
    repo.onServer = [HouseholdTrip(uid: 'malin', from: from, to: to)];
    await service.saveOwnTrip('h1', from, to);
    repo.saved.clear();
  }

  Widget app(Widget home, {double textScale = 1}) => MaterialApp(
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
    home: home,
  );

  Future<void> open(WidgetTester tester, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showButlerySheet<void>(
                context: context,
                builder: (_) => TripSheet(
                  householdId: 'h1',
                  trips: service,
                  refreshOverlay: () async {
                    refreshes++;
                    await service.readTrips('h1');
                  },
                ),
              ),
              child: const Text('öppna'),
            ),
          ),
        ),
        textScale: textScale,
      ),
    );
    await tester.tap(find.text('öppna'));
    await tester.pumpAndSettle();
  }

  bool chipEnabled(WidgetTester tester, Finder day) =>
      tester
          .widget<FilterChip>(
            find.descendant(of: day, matching: find.byType(FilterChip)),
          )
          .onSelected !=
      null;

  Future<void> tapDay(WidgetTester tester, int y, int m, int d) async {
    await tester.ensureVisible(_day(y, m, d));
    await tester.tap(_day(y, m, d));
    await tester.pumpAndSettle();
  }

  Future<void> nextWeek(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('trip-sheet-next')));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('trip-sheet-save')));
    await tester.pumpAndSettle();
  }

  bool saveEnabled(WidgetTester tester) =>
      tester
          .widget<ButtonStyleButton>(
            find.byWidgetPredicate(
              (w) =>
                  w is ButtonStyleButton &&
                  w.key == const ValueKey('trip-sheet-save'),
            ),
          )
          .onPressed !=
      null;

  testWidgets(
    'days before today cannot be picked, today and later can',
    (
      tester,
    ) => withClock(Clock.fixed(_now), () async {
      final handle = tester.ensureSemantics();
      await open(tester);

      expect(chipEnabled(tester, _day(2026, 12, 21)), isFalse);
      expect(chipEnabled(tester, _day(2026, 12, 22)), isFalse);
      expect(chipEnabled(tester, _day(2026, 12, 23)), isTrue);
      expect(chipEnabled(tester, _day(2026, 12, 27)), isTrue);
      // Nothing before the current week can be shown.
      expect(find.byKey(const ValueKey('trip-sheet-prev')), findsOneWidget);
      expect(find.bySemanticsLabel('Förra veckan'), findsNothing);
      await nextWeek(tester);
      expect(find.bySemanticsLabel('Förra veckan'), findsOneWidget);
      handle.dispose();
    }),
  );

  testWidgets(
    'a range across the week arrow is saved with its dates',
    (
      tester,
    ) => withClock(Clock.fixed(_now), () async {
      await open(tester);

      await tapDay(tester, 2026, 12, 24);
      await nextWeek(tester);
      await tapDay(tester, 2026, 12, 30);
      expect(find.textContaining('7 dagar:'), findsOneWidget);

      // Back to the first week: the first day is still marked.
      await tester.tap(find.byKey(const ValueKey('trip-sheet-prev')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilterChip>(
              find.descendant(
                of: _day(2026, 12, 25),
                matching: find.byType(FilterChip),
              ),
            )
            .selected,
        isTrue,
      );

      await save(tester);

      expect(repo.saved, [(DateTime(2026, 12, 24), DateTime(2026, 12, 30))]);
      expect(refreshes, greaterThanOrEqualTo(2), reason: 'on open and after');
      expect(find.byType(TripSheet), findsNothing);
    }),
  );

  testWidgets(
    'a third tap starts a new range and one day alone cannot be '
    'saved',
    (tester) => withClock(Clock.fixed(_now), () async {
      await open(tester);

      await tapDay(tester, 2026, 12, 24);
      await tapDay(tester, 2026, 12, 26);
      expect(saveEnabled(tester), isTrue);
      await tapDay(tester, 2026, 12, 27);

      expect(find.textContaining('dagar:'), findsNothing);
      expect(saveEnabled(tester), isFalse);
      await tapDay(tester, 2026, 12, 27);
      expect(find.textContaining('1 dag:'), findsOneWidget);
    }),
  );

  testWidgets(
    'a trip stops at 28 days and says so',
    (tester) => withClock(Clock.fixed(_now), () async {
      await open(tester);

      await tapDay(tester, 2026, 12, 23);
      for (var i = 0; i < 4; i++) {
        await nextWeek(tester);
      }

      // 23 Dec + 27 days is 19 Jan; the 20th would be the 29th day.
      expect(chipEnabled(tester, _day(2027, 1, 19)), isTrue);
      expect(chipEnabled(tester, _day(2027, 1, 20)), isFalse);
      expect(find.text('En resa kan vara högst 28 dagar.'), findsOneWidget);

      await tapDay(tester, 2027, 1, 19);
      expect(find.textContaining('28 dagar:'), findsOneWidget);
      await save(tester);
      expect(repo.saved, [(DateTime(2026, 12, 23), DateTime(2027, 1, 19))]);
    }),
  );

  testWidgets(
    'chips announce selected state and the first and last day',
    (
      tester,
    ) => withClock(Clock.fixed(_now), () async {
      final handle = tester.ensureSemantics();
      await open(tester);
      await tapDay(tester, 2026, 12, 24);
      await tapDay(tester, 2026, 12, 26);

      final first = tester.getSemantics(_day(2026, 12, 24));
      final middle = tester.getSemantics(_day(2026, 12, 25));
      final last = tester.getSemantics(_day(2026, 12, 26));
      expect(first.value, 'Första dag');
      expect(last.value, 'Sista dag');
      expect(middle.value, isNot(contains('dag')));
      for (final node in [first, middle, last]) {
        expect(
          node.getSemanticsData().flagsCollection.isSelected,
          Tristate.isTrue,
        );
      }
      expect(find.bySemanticsLabel('Nästa vecka'), findsOneWidget);
      handle.dispose();
    }),
  );

  testWidgets(
    'an existing trip is shown preselected with "Spara" and '
    '"Ta bort resan"',
    (tester) => withClock(Clock.fixed(_now), () async {
      await seedTrip(DateTime(2026, 12, 24), DateTime(2026, 12, 26));
      await open(tester);

      expect(find.text('Spara'), findsOneWidget);
      expect(find.text('Skapa min resvecka'), findsNothing);
      expect(find.text('Ta bort resan'), findsOneWidget);
      expect(find.textContaining('3 dagar:'), findsOneWidget);
    }),
  );

  testWidgets(
    'a trip saved on another phone shows once the trips are read',
    (
      tester,
    ) => withClock(Clock.fixed(_now), () async {
      repo.onServer = [
        HouseholdTrip(
          uid: 'malin',
          from: DateTime(2026, 12, 28),
          to: DateTime(2026, 12, 30),
        ),
      ];
      await open(tester);

      expect(repo.reads, 1);
      expect(find.text('Spara'), findsOneWidget);
      expect(find.textContaining('3 dagar:'), findsOneWidget);
    }),
  );

  testWidgets(
    'removing the trip asks first, then deletes and refreshes',
    (
      tester,
    ) => withClock(Clock.fixed(_now), () async {
      await seedTrip(DateTime(2026, 12, 24), DateTime(2026, 12, 26));
      await open(tester);
      final before = refreshes;

      await tester.tap(find.byKey(const ValueKey('trip-sheet-delete')));
      await tester.pumpAndSettle();
      expect(find.byType(DestructiveConfirmationDialog), findsOneWidget);
      expect(repo.deleted, 0);

      await tester.tap(
        find.descendant(
          of: find.byType(DestructiveConfirmationDialog),
          matching: find.text('Ta bort resan'),
        ),
      );
      await tester.pumpAndSettle();

      expect(repo.deleted, 1);
      expect(refreshes, before + 1);
      expect(find.byType(TripSheet), findsNothing);
    }),
  );

  testWidgets(
    'cancelling the confirm leaves the trip',
    (tester) => withClock(Clock.fixed(_now), () async {
      await seedTrip(DateTime(2026, 12, 24), DateTime(2026, 12, 26));
      await open(tester);

      await tester.tap(find.byKey(const ValueKey('trip-sheet-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Avbryt'));
      await tester.pumpAndSettle();

      expect(repo.deleted, 0);
      expect(find.byType(TripSheet), findsOneWidget);
    }),
  );

  testWidgets(
    'offline says the trip was not saved and keeps the sheet',
    (
      tester,
    ) => withClock(Clock.fixed(_now), () async {
      await open(tester);
      repo.failWith = const HouseholdTripOfflineException();

      await tapDay(tester, 2026, 12, 24);
      await tapDay(tester, 2026, 12, 25);
      await save(tester);

      expect(
        find.text('Ingen anslutning. Resan sparades inte.'),
        findsOneWidget,
      );
      expect(find.byType(TripSheet), findsOneWidget);
      expect(saveEnabled(tester), isTrue, reason: 'the pick is kept to retry');
    }),
  );

  testWidgets(
    'a refused trip says it could not be saved',
    (tester) => withClock(Clock.fixed(_now), () async {
      await open(tester);
      repo.failWith = StateError('permission-denied');

      await tapDay(tester, 2026, 12, 24);
      await tapDay(tester, 2026, 12, 25);
      await save(tester);

      expect(find.text('Det gick inte att spara resan.'), findsOneWidget);
      expect(find.byType(TripSheet), findsOneWidget);
    }),
  );

  testWidgets(
    'at 200 % text nothing overflows',
    (tester) => withClock(Clock.fixed(_now), () async {
      await seedTrip(DateTime(2026, 12, 24), DateTime(2026, 12, 26));
      await open(tester, textScale: 2);
      repo.failWith = const HouseholdTripOfflineException();
      await tapDay(tester, 2026, 12, 27);
      await save(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('Ta bort resan'), findsOneWidget);
    }),
  );

  group('the ⋮ row', () {
    Future<void> openMenu(
      WidgetTester tester, {
      required bool readOnly,
      required VoidCallback? onOpenTrip,
    }) async {
      final menu = _MockMenu();
      when(() => menu.hasMenu).thenReturn(false);
      final plan = _MockPlan();
      when(() => plan.plan).thenReturn(null);
      when(() => plan.hasEntries).thenReturn(false);
      when(() => plan.hasOverflow).thenReturn(false);
      when(() => plan.wholeWeekToolsOn).thenReturn(false);
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => Scaffold(
              appBar: AppBar(
                actions: buildVeckomenyRootActions(
                  context,
                  viewModel: menu,
                  planViewModel: plan,
                  weekEditable: !readOnly,
                  isLiveMenu: false,
                  onSave: () {},
                  onClear: () {},
                  canSaveWeek: false,
                  onSaveWeek: () {},
                  canShareImage: false,
                  readOnly: readOnly,
                  onShareImage: () {},
                  onOpenTrip: onOpenTrip,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
      await tester.pumpAndSettle();
    }

    testWidgets('a teen on a household week is offered it, with its '
        'subtitle', (tester) async {
      var opened = 0;
      await openMenu(tester, readOnly: true, onOpenTrip: () => opened++);

      expect(find.text('Jag är bortrest'), findsOneWidget);
      expect(
        find.text('Egen vecka med egen lista de dagarna'),
        findsOneWidget,
      );
      await tester.tap(find.text('Jag är bortrest'));
      await tester.pumpAndSettle();
      expect(opened, 1);
    });

    testWidgets('it is not offered when the household week is not on '
        'screen', (tester) async {
      await openMenu(tester, readOnly: false, onOpenTrip: null);

      expect(find.text('Jag är bortrest'), findsNothing);
    });
  });
}
