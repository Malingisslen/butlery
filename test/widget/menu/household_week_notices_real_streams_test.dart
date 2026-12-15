/// What two phones of one household tell each other about the week, through
/// the real listener, repository and WeekConflictManager over one in-memory
/// Firestore (BUT-2561 del 2c). `household_week_notices_test.dart` feeds the
/// notices hand-made streams; here nothing above Firestore is made by hand.
/// The household week's `revId` rule is applied at the Firestore edge (see
/// household_week_two_devices.dart), because fake_cloud_firestore runs no rules.
library;

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/widgets/menu/household_week_notices.dart';

import '../../test_support/base_unit_test.dart';
import '../../test_support/household_week_two_devices.dart';
import 'household_week_harness.dart' show hhApp;

const _malin = 'malin-uid';
const _erik = 'erik-uid';
const _ghost = 'ghost-uid';

WeeklyMenuPlanEntry _dish(String id, DayOfWeek day, String title) =>
    WeeklyMenuPlanEntry(
      id: id,
      day: day,
      slot: MealSlot.middag,
      recipeId: 'r-$id',
      recipeTitle: title,
    );

final _roster = [
  HouseholdRosterMember.fromUser(userId: _malin, displayName: 'Malin'),
  HouseholdRosterMember.fromUser(userId: _erik, displayName: 'Erik'),
];

const _screen1 = ValueKey('phone-1');
const _screen2 = ValueKey('phone-2');

void main() {
  late FakeFirebaseFirestore server;
  late HouseholdWeekDevice phone1;
  late HouseholdWeekDevice phone2;

  setUpAll(BaseUnitTest.setupUnit);

  setUp(registerSignedInLocator);
  tearDown(resetSignedInLocator);

  /// Both phones open the week and show its notices side by side.
  /// [roster] is what phone 1 can name people from.
  Future<void> openBoth(
    WidgetTester tester, {
    String second = _erik,
    List<HouseholdRosterMember>? roster,
    bool baseKnown = true,
  }) async {
    server = await householdServer([_malin, second]);
    await seedHouseholdWeek(server, [
      _dish('a', DayOfWeek.mon, 'Pannkakor'),
      _dish('b', DayOfWeek.tue, 'Soppa'),
    ]);
    phone1 = HouseholdWeekDevice.on(server, uid: _malin);
    phone2 = HouseholdWeekDevice.on(server, uid: second);
    addTearDown(phone1.dispose);
    addTearDown(phone2.dispose);

    Widget notices(HouseholdWeekDevice p, List<HouseholdRosterMember> r) =>
        hhApp(
          home: HouseholdWeekNotices(
            merges: p.vm.householdMerges,
            changes: p.vm.householdChanges,
            me: () => p.uid,
            roster: () => r,
            child: const Scaffold(body: SizedBox()),
          ),
        );
    await tester.pumpWidget(
      Row(
        textDirection: TextDirection.ltr,
        children: [
          Expanded(
            child: KeyedSubtree(
              key: _screen1,
              child: notices(phone1, roster ?? _roster),
            ),
          ),
          Expanded(
            child: KeyedSubtree(key: _screen2, child: notices(phone2, _roster)),
          ),
        ],
      ),
    );
    await driveFuture(tester, phone1.vm.loadWeek(hhWednesday));
    await driveFuture(tester, phone2.vm.loadWeek(hhWednesday));
    await pumpIdle(tester);
    expect(phone1.vm.plan!.entries, hasLength(2));
    expect(phone2.vm.plan!.entries, hasLength(2));
  }

  Finder on(Key screen, String text) =>
      find.descendant(of: find.byKey(screen), matching: find.text(text));

  Finder snackOn(Key screen) =>
      find.descendant(of: find.byKey(screen), matching: find.byType(SnackBar));

  Future<void> concurrent(
    WidgetTester tester, {
    required Future<bool> Function() first,
    required Future<bool> Function() second,
  }) => concurrentEdits(tester, held: phone1, first: first, second: second);

  group("someone else's change on a household week", () {
    testWidgets('shows the other adult by name on my phone, and never tells '
        'the phone that made it', (tester) async {
      await openBoth(tester);

      await driveFuture(
        tester,
        phone2.vm.replaceEntryRecipe(
          entryId: 'a',
          recipeId: 'r-gryta',
          recipeTitle: 'Gryta',
        ),
      );
      await pumpIdle(tester);

      expect(on(_screen1, 'Erik ändrade veckan nyss'), findsOneWidget);
      expect(
        phone1.vm.plan!.entries.firstWhere((e) => e.id == 'a').recipeTitle,
        'Gryta',
        reason: 'the change reached my week through the listener',
      );
      expect(snackOn(_screen2), findsNothing, reason: 'own change');
      expect(phone1.counts.writes, 0, reason: 'phone 1 saved nothing');
    });

    testWidgets('my own change tells me nothing, although the listener '
        'brings it back', (tester) async {
      await openBoth(tester);

      await driveFuture(
        tester,
        phone1.vm.replaceEntryRecipe(
          entryId: 'a',
          recipeId: 'r-gryta',
          recipeTitle: 'Gryta',
        ),
      );
      await pumpIdle(tester);

      expect(phone1.counts.writes, 1);
      expect(snackOn(_screen1), findsNothing);
    });

    testWidgets('names nobody when the author is not on my roster', (
      tester,
    ) async {
      await openBoth(tester, second: _ghost);

      await driveFuture(
        tester,
        phone2.vm.replaceEntryRecipe(
          entryId: 'a',
          recipeId: 'r-gryta',
          recipeTitle: 'Gryta',
        ),
      );
      await pumpIdle(tester);

      expect(on(_screen1, 'Veckan ändrades nyss'), findsOneWidget);
      expect(find.textContaining('Erik'), findsNothing);
      expect(find.textContaining(_ghost), findsNothing);
    });
  });

  group('two members changing the week at once', () {
    testWidgets('different dishes: both stay, and I am told so quietly', (
      tester,
    ) async {
      await openBoth(tester);

      await concurrent(
        tester,
        first: () => phone1.vm.replaceEntryRecipe(
          entryId: 'a',
          recipeId: 'r-gryta',
          recipeTitle: 'Gryta',
        ),
        second: () => phone2.vm.replaceEntryRecipe(
          entryId: 'b',
          recipeId: 'r-pizza',
          recipeTitle: 'Pizza',
        ),
      );

      expect(phone1.counts.refused, 1, reason: 'the rules refused my save');
      expect(on(_screen1, 'Båda era ändringar finns kvar.'), findsOneWidget);
      expect(find.text('Din ändring kom inte med'), findsNothing);
      final titles = {
        for (final e in (await storedHouseholdWeek(server)).entries)
          e.id: e.recipeTitle,
      };
      expect(titles, {'a': 'Gryta', 'b': 'Pizza'});
      for (final p in [phone1, phone2]) {
        expect(
          {for (final e in p.vm.plan!.entries) e.id: e.recipeTitle},
          {
            'a': 'Gryta',
            'b': 'Pizza',
          },
          reason: '${p.uid} shows both',
        );
      }
    });

    testWidgets('the same dish: my later save wins without a word to me, and '
        'the member who lost it is told', (tester) async {
      await openBoth(tester);

      await concurrent(
        tester,
        first: () => phone1.vm.replaceEntryRecipe(
          entryId: 'a',
          recipeId: 'r-gryta',
          recipeTitle: 'Gryta',
        ),
        second: () => phone2.vm.replaceEntryRecipe(
          entryId: 'a',
          recipeId: 'r-pizza',
          recipeTitle: 'Pizza',
        ),
      );

      expect(
        (await storedHouseholdWeek(
          server,
        )).entries.firstWhere((e) => e.id == 'a').recipeTitle,
        'Gryta',
        reason: 'the save made last stands',
      );
      expect(snackOn(_screen1), findsNothing, reason: 'the winner');
      expect(find.text('Din ändring kom inte med'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(_screen2),
          matching: find.textContaining('Malin ändrade'),
        ),
        findsOneWidget,
        reason: 'the member who lost the dish is told, by name',
      );
    });

    testWidgets(
      'the same dish: the member who lost it is told it was changed after '
      'them',
      (tester) async {
        await openBoth(tester);

        await concurrent(
          tester,
          first: () => phone1.vm.replaceEntryRecipe(
            entryId: 'a',
            recipeId: 'r-gryta',
            recipeTitle: 'Gryta',
          ),
          second: () => phone2.vm.replaceEntryRecipe(
            entryId: 'a',
            recipeId: 'r-pizza',
            recipeTitle: 'Pizza',
          ),
        );

        expect(
          on(_screen2, 'Malin ändrade samma rätt efter dig'),
          findsOneWidget,
        );
      },
    );

    testWidgets('the revision I built on is gone from my phone: the dish '
        'that did not come along is named by day, meal and dish', (
      tester,
    ) async {
      await openBoth(tester);
      // As after an account or household switch, which drops what a merge
      // is compared against.
      phone1.repository.baseCopies.clear();

      await concurrent(
        tester,
        first: () => phone1.vm.replaceEntryRecipe(
          entryId: 'a',
          recipeId: 'r-gryta',
          recipeTitle: 'Gryta',
        ),
        second: () => phone2.vm.replaceEntryRecipe(
          entryId: 'a',
          recipeId: 'r-pizza',
          recipeTitle: 'Pizza',
        ),
      );

      expect(on(_screen1, 'Din ändring kom inte med'), findsOneWidget);
      expect(
        on(_screen1, 'mån Middag: Gryta. Gör om den om du vill.'),
        findsOneWidget,
      );
      expect(
        (await storedHouseholdWeek(
          server,
        )).entries.firstWhere((e) => e.id == 'a').recipeTitle,
        'Pizza',
        reason: 'theirs stands, nothing of mine was written over it',
      );
    });
  });
}
