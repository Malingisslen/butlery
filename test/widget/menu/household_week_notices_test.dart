/// What the week menu tells me when the household week changes under me
/// (BUT-2561 del 2c): a quiet line for a merge or someone else's save, a
/// dialog only when my change did not come along.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/household_week_merge.dart';
import 'package:butlery/viewmodels/menu/week_conflict_types.dart';
import 'package:butlery/widgets/menu/household_week_notices.dart';

import '../../test_support/base_unit_test.dart';
import 'household_week_harness.dart';

void main() {
  late StreamController<HouseholdMerge> merges;
  late StreamController<HouseholdWeekChange> changes;

  setUpAll(BaseUnitTest.setupUnit);

  setUp(() {
    merges = StreamController<HouseholdMerge>.broadcast();
    changes = StreamController<HouseholdWeekChange>.broadcast();
    addTearDown(merges.close);
    addTearDown(changes.close);
  });

  Future<void> pumpNotices(WidgetTester tester) => tester.pumpWidget(
    hhApp(
      home: HouseholdWeekNotices(
        merges: merges.stream,
        changes: changes.stream,
        me: () => 'me',
        roster: () => hhRoster,
        child: const Scaffold(body: SizedBox()),
      ),
    ),
  );

  Future<void> merge(
    WidgetTester tester,
    HouseholdMergeOutcome outcome, {
    List<WeeklyMenuPlanEntry> lost = const [],
  }) async {
    merges.add(
      HouseholdMerge(
        outcome: outcome,
        before: hhWeek(const []),
        after: hhWeek(const []),
        lost: lost,
      ),
    );
    await tester.pumpAndSettle();
  }

  ChangeStamp stamp(String by) => ChangeStamp(by: by, at: hhNow);

  Future<void> saved(
    WidgetTester tester, {
    required WeeklyMenuPlan before,
    required WeeklyMenuPlan after,
    bool savedHere = false,
  }) async {
    changes.add(
      HouseholdWeekChange(before: before, after: after, savedHere: savedHere),
    );
    await tester.pumpAndSettle();
  }

  const merged = 'Båda era ändringar finns kvar.';

  group('a merge of my save', () {
    testWidgets('that kept both changes says so quietly', (tester) async {
      await pumpNotices(tester);

      await merge(tester, HouseholdMergeOutcome.merged);

      expect(find.text(merged), findsOneWidget);
      expect(find.text('Din ändring kom inte med'), findsNothing);
    });

    testWidgets('that lost my dishes lists each by day, meal and dish', (
      tester,
    ) async {
      await pumpNotices(tester);

      await merge(
        tester,
        HouseholdMergeOutcome.lost,
        lost: [
          hhDish('a', DayOfWeek.mon, 'Pannkakor'),
          hhDish('b', DayOfWeek.tue, 'Soppa', slot: MealSlot.lunch),
        ],
      );

      expect(find.text('Din ändring kom inte med'), findsOneWidget);
      expect(
        find.text(
          'mån Middag: Pannkakor. Gör om den om du vill.\n'
          'tis Lunch: Soppa. Gör om den om du vill.',
        ),
        findsOneWidget,
      );
      expect(find.text(merged), findsNothing);
      // The change is already gone: nothing to cancel, so no second button.
      expect(find.text('Avbryt'), findsNothing);

      await tester.tap(find.text('Okej'));
      await tester.pumpAndSettle();

      expect(find.text('Din ändring kom inte med'), findsNothing);
    });

    testWidgets('that lost nothing I can name opens no dialog', (
      tester,
    ) async {
      await pumpNotices(tester);

      await merge(tester, HouseholdMergeOutcome.lost);

      expect(find.text('Din ändring kom inte med'), findsNothing);
    });

    testWidgets('that lost only my party says so', (tester) async {
      await pumpNotices(tester);

      merges.add(
        HouseholdMerge(
          outcome: HouseholdMergeOutcome.lost,
          before: hhWeek(const []).copyWith(
            parties: {DayOfWeek.sat: const <String>{}},
          ),
          after: hhWeek(const []),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Din ändring kom inte med'), findsOneWidget);
      expect(find.textContaining('Bjudningen på lör'), findsOneWidget);
    });

    testWidgets('that replaced the same dish, the later save winning, says '
        'nothing to the winner', (tester) async {
      await pumpNotices(tester);

      await merge(tester, HouseholdMergeOutcome.sameDish);

      expect(find.text(merged), findsNothing);
      expect(find.text('Din ändring kom inte med'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group("someone else's save replacing the week on screen", () {
    testWidgets('names the member who saved it', (tester) async {
      await pumpNotices(tester);

      await saved(
        tester,
        before: hhWeek(const []),
        after: hhWeek([
          hhDish('a', DayOfWeek.mon, 'Pannkakor', by: 'erik'),
        ], lastChanged: stamp('erik')),
      );

      expect(find.text('Erik ändrade veckan nyss'), findsOneWidget);
    });

    testWidgets('does not guess a name for an author off the roster or a '
        'stamp that did not move', (tester) async {
      await pumpNotices(tester);
      final ghosted = hhWeek(const [], lastChanged: stamp('ghost'));

      await saved(tester, before: hhWeek(const []), after: ghosted);
      expect(find.text('Veckan ändrades nyss'), findsOneWidget);

      // A server rewrite of a week whose stamp stays as it was.
      ScaffoldMessenger.of(
        tester.element(find.byType(Scaffold)),
      ).clearSnackBars();
      await tester.pumpAndSettle();
      await saved(
        tester,
        before: hhWeek(const [], lastChanged: stamp('erik')),
        after: hhWeek(const [], lastChanged: stamp('erik')),
      );
      expect(find.text('Veckan ändrades nyss'), findsOneWidget);
      expect(find.textContaining('Erik'), findsNothing);
    });

    testWidgets('says nothing about my own save or a merge I saved here', (
      tester,
    ) async {
      await pumpNotices(tester);

      await saved(
        tester,
        before: hhWeek(const []),
        after: hhWeek(const [], lastChanged: stamp('me')),
      );
      await saved(
        tester,
        before: hhWeek(const []),
        after: hhWeek(const [], lastChanged: stamp('erik')),
        savedHere: true,
      );

      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('tells me when the dish I changed was changed again after me', (
      tester,
    ) async {
      await pumpNotices(tester);
      final mine = hhDish('a', DayOfWeek.mon, 'Pannkakor', by: 'me');
      final theirs = WeeklyMenuPlanEntry(
        id: 'a',
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipeId: 'r-gryta',
        recipeTitle: 'Gryta',
        changed: stamp('erik'),
      );

      await saved(
        tester,
        before: hhWeek([mine], lastChanged: stamp('me')),
        after: hhWeek([theirs], lastChanged: stamp('erik')),
      );

      expect(find.text('Erik ändrade samma rätt efter dig'), findsOneWidget);
      expect(find.text('Erik ändrade veckan nyss'), findsNothing);
    });

    testWidgets('tells me so without a name when the later author is not on '
        'the roster', (tester) async {
      await pumpNotices(tester);
      final mine = hhDish('a', DayOfWeek.mon, 'Pannkakor', by: 'me');
      final theirs = WeeklyMenuPlanEntry(
        id: 'a',
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipeId: 'r-gryta',
        recipeTitle: 'Gryta',
        changed: stamp('ghost'),
      );

      await saved(
        tester,
        before: hhWeek([mine], lastChanged: stamp('me')),
        after: hhWeek([theirs], lastChanged: stamp('ghost')),
      );

      expect(find.text('Någon ändrade samma rätt efter dig'), findsOneWidget);
    });
  });
}
