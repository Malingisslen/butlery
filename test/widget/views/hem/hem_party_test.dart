// BUT-2546 on Hem: tonight's party on the card and the page it opens, the
// guest question on a hand pick, and a teen's read-only way into a party.
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/next_week_service.dart';
import 'package:butlery/services/menu/seen_changes_store.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/views/hem/hem_not_tonight.dart';
import 'package:butlery/views/hem/hem_party_opener.dart';
import 'package:butlery/views/hem/hem_section.dart';
import 'package:butlery/views/party/party_dinner_view.dart';
import 'package:butlery/widgets/menu/calendar/calendar_cells.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_list.dart';
import 'package:butlery/widgets/menu/party/party_week_actions.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/party_fixtures.dart';
import '../../../test_support/party_week_harness.dart';

// Thursday of the fixtures' week, at 18:00.
final _now = DateTime(2099, 1, 8, 18);
const _thu = DayOfWeek.thu;
const _sat = DayOfWeek.sat;

/// Tonight's dinner has nuts; Saturday is a party for eight
/// with nut-free food and no main dish yet.
WeeklyMenuPlan _openParty() => partyWeek(
  entries: [
    partyDish('e-tonight', _thu, recipeId: 'nut'),
    partyDish('e-fri', DayOfWeek.fri, recipeId: 'roast'),
    partyDish('e-sun', DayOfWeek.sun, recipeId: 'roast'),
    partyDish('e-cake', _sat, recipeId: 'cake', course: PartyCourse.dessert),
  ],
  parties: {_sat: nutFree},
  counts: {_sat: 8},
);

WeeklyMenuPlan _tonightParty({String? householdId}) => partyWeek(
  householdId: householdId,
  entries: [
    partyDish('e-main', _thu, recipeId: 'roast'),
    partyDish('e-soup', _thu, recipeId: 'soup', course: PartyCourse.starter),
    partyDish('e-cake', _thu, recipeId: 'cake', course: PartyCourse.dessert),
  ],
  parties: {_thu: const {}},
  counts: {_thu: 8},
);

class _MockNextWeek extends Mock implements NextWeekService {}

class _World {
  _World(this.plan, {this.photo});

  /// False while the library has not been read yet.
  bool libraryLoaded = true;

  /// Given to every dish, for the tests of what lies on the photo.
  final String? photo;

  WeeklyMenuPlan plan;
  final writes = <HemDinnerMove>[];

  Future<HemViewModel> vm({bool partyOn = true}) async {
    final vm = HemViewModel(
      readWeek: (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
      recipeById: (id) {
        final recipe = libraryLoaded ? partyRecipes[id] : null;
        if (recipe == null || photo == null) return recipe;
        return recipe.copyWith(imageUrls: [photo!]);
      },
      pantry: () async => const [],
      isOnline: () => true,
      householdPrefs: () async => UserAllergenPreferences.none,
      moveDinner: (move) async {
        writes.add(move);
        return HemDishWrite.saved;
      },
      strikeDinner: (_, {required undo}) async => HemDishWrite.saved,
      moveEnabled: () => true,
      // Fixed evenings are neither taken nor offered, so only Saturday is.
      fixedDinnerDays: () => const {DayOfWeek.fri, DayOfWeek.sun},
      isAdult: () => true,
      partyEnabled: () => partyOn,
    );
    await vm.load();
    return vm;
  }
}

Widget _section(HemViewModel vm, {HemPartyOpener Function()? opener}) =>
    createLocalizedTestApp(
      wrapInScrollView: true,
      child: HemSection(
        viewModel: vm,
        now: _now,
        firstName: 'Malin',
        libraryEmpty: false,
        isOnline: true,
        onStartCooking: (_, _) {},
        onOpenMenu: () {},
        createPartyOpener: opener ?? HemPartyOpener.new,
      ),
    );

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> atNow(WidgetTester tester, Future<void> Function() body) {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return withClock(Clock.fixed(_now), body);
  }

  testWidgets('tonight a party: the main dish and the row', (tester) async {
    await atNow(tester, () async {
      final vm = await _World(_tonightParty()).vm();
      await tester.pumpWidget(_section(vm));
      await tester.pumpAndSettle();

      expect(find.text('Stek'), findsOneWidget);
      expect(find.byKey(HemTonightCard.partyKey), findsOneWidget);
      expect(find.text('Bjudning'), findsOneWidget);
      expect(find.text('3 rätter · 8 äter'), findsOneWidget);
    });
  });

  const unsafeLine = 'En rätt passar inte alla';
  const uncheckedLine = 'En rätt är inte kontrollerad';

  /// Tonight's party for guests who avoid nuts, with [starter] and [main].
  WeeklyMenuPlan nutFreeTonight({
    String starter = 'soup',
    String main = 'roast',
    Set<String> needs = nutFree,
  }) => partyWeek(
    entries: [
      partyDish('e-main', _thu, recipeId: main),
      partyDish(
        'e-start',
        _thu,
        recipeId: starter,
        course: PartyCourse.starter,
      ),
    ],
    parties: {_thu: needs},
    counts: {_thu: 8},
  );

  for (final (name, plan, line) in [
    (
      'the starter has nuts and the main dish is unchecked',
      nutFreeTonight(starter: 'nut', main: 'unknown'),
      unsafeLine,
    ),
    ('the main dish has nuts', nutFreeTonight(main: 'nut'), unsafeLine),
    (
      'the starter is unchecked',
      nutFreeTonight(starter: 'unknown'),
      uncheckedLine,
    ),
    (
      'the starter\'s recipe is not on this phone',
      nutFreeTonight(starter: 'gone'),
      uncheckedLine,
    ),
    ('every dish is free', nutFreeTonight(), null),
    (
      'the guests avoid nothing',
      nutFreeTonight(starter: 'nut', needs: const {}),
      null,
    ),
  ]) {
    testWidgets('the card says ${line ?? 'nothing'} when $name', (
      tester,
    ) async {
      await atNow(tester, () async {
        final vm = await _World(plan).vm();
        await tester.pumpWidget(_section(vm));
        await tester.pumpAndSettle();

        final row = find.byKey(HemTonightCard.partyKey);
        Finder said(String text) =>
            find.descendant(of: row, matching: find.text(text));
        expect(row, findsOneWidget);
        for (final text in [unsafeLine, uncheckedLine]) {
          expect(said(text), text == line ? findsOneWidget : findsNothing);
        }
      });
    });
  }

  testWidgets('the card warns of what the library says once it is read', (
    tester,
  ) async {
    await atNow(tester, () async {
      final world = _World(nutFreeTonight(starter: 'nut'))
        ..libraryLoaded = false;
      final vm = await world.vm();
      await tester.pumpWidget(_section(vm));
      await tester.pumpAndSettle();
      expect(find.text(uncheckedLine), findsOneWidget);

      world.libraryLoaded = true;
      await vm.resolveRecipe();
      await tester.pumpAndSettle();

      expect(find.text(unsafeLine), findsOneWidget);
      expect(find.text(uncheckedLine), findsNothing);
    });
  });

  testWidgets('the card follows a recipe that changes after it was drawn', (
    tester,
  ) async {
    await atNow(tester, () async {
      final vm = await _World(nutFreeTonight(starter: 'late')).vm();
      await tester.pumpWidget(_section(vm));
      await tester.pumpAndSettle();
      expect(find.text(uncheckedLine), findsOneWidget);

      partyRecipes['late'] = nutDish;
      addTearDown(() => partyRecipes.remove('late'));
      await vm.resolveRecipe();
      await tester.pumpAndSettle();

      expect(find.text(unsafeLine), findsOneWidget);
    });
  });

  testWidgets('the photo is dark behind the eyebrow above the party row', (
    tester,
  ) async {
    await atNow(tester, () async {
      tester.view.physicalSize = const Size(360, 1600);
      final vm = await _World(
        _tonightParty(),
        photo: 'https://example.com/stek.jpg',
      ).vm();
      await tester.pumpWidget(_section(vm));
      await tester.pump();

      final card = tester.getRect(find.byKey(HemTonightCard.cardKey));
      final eyebrow = tester.getRect(find.textContaining('IKVÄLL'));
      final box = tester.widget<DecoratedBox>(
        find.byKey(HemTonightCard.fadeKey),
      );
      final fade =
          (box.decoration as BoxDecoration).gradient! as LinearGradient;
      final at = (eyebrow.top - card.top) / card.height;
      final upper = fade.stops!.indexWhere((stop) => stop >= at);
      final alpha = Color.lerp(
        fade.colors[upper - 1],
        fade.colors[upper],
        (at - fade.stops![upper - 1]) /
            (fade.stops![upper] - fade.stops![upper - 1]),
      )!.a;
      expect(alpha, greaterThanOrEqualTo(0.4), reason: 'eyebrow at $at');
    });
  });

  test('"Börja laga" carries what the guests need, and nothing with the flag '
      'off', () async {
    await withClock(Clock.fixed(_now), () async {
      final plan = partyWeek(
        entries: [partyDish('e-main', _thu, recipeId: 'nut')],
        parties: {_thu: nutFree},
      );
      expect(
        (await _World(plan).vm()).guestNeeds,
        const GuestNeeds(nutFree),
      );
      expect((await _World(plan).vm(partyOn: false)).guestNeeds, isNull);
      expect((await _World(_tonightParty()).vm()).guestNeeds, isNull);
    });
  });

  for (final (name, plan, on) in [
    ('the flag off', _tonightParty(), false),
    ('no party', partyWeek(entries: [partyDish('e', _thu)]), true),
  ]) {
    testWidgets('no row with $name', (tester) async {
      await atNow(tester, () async {
        final vm = await _World(plan).vm(partyOn: on);
        await tester.pumpWidget(_section(vm));
        await tester.pumpAndSettle();

        expect(find.byKey(HemTonightCard.partyKey), findsNothing);
      });
    });
  }

  testWidgets('the row opens the party page', (tester) async {
    await atNow(tester, () async {
      final week = PartyWeek(_tonightParty());
      addTearDown(week.service.onDispose);
      final vm = await _World(_tonightParty()).vm();
      await tester.pumpWidget(
        _section(
          vm,
          opener: () => HemPartyOpener(
            week: () => week.vm,
            household: () => HouseholdWeekViewModel(
              loadRoster: () async => const [],
              currentUserId: () => 'u',
              isAdult: () => true,
              seen: SeenChangesStore(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(HemTonightCard.partyKey));
      await tester.pumpAndSettle();

      expect(find.byType(PartyDinnerView), findsOneWidget);
      expect(find.text('Soppa'), findsOneWidget);
    });
  });

  for (final accept in [false, true]) {
    testWidgets('a hand pick onto a guest party asks, accepted $accept', (
      tester,
    ) async {
      await atNow(tester, () async {
        final world = _World(_openParty());
        final vm = await world.vm();
        await tester.pumpWidget(_section(vm));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(HemTonightCard.notTonightKey));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('hem-not-tonight-day-sat')),
        );
        await tester.pumpAndSettle();

        expect(world.writes, isEmpty);
        expect(find.textContaining('nut innehåller'), findsOneWidget);
        await tester.tap(
          find.text(accept ? 'Lägg till ändå' : 'Avbryt'),
        );
        await tester.pumpAndSettle();

        expect(world.writes.length, accept ? 1 : 0);
        if (accept) expect(world.writes.single.joinsParty, isTrue);
        expect(
          find.byKey(HemDinnerMovedBand.bandKey),
          accept ? findsOneWidget : findsNothing,
        );
      });
    });
  }

  test('Ångra of that pick leaves the party on its day', () async {
    await withClock(Clock.fixed(_now), () async {
      final week = PartyWeek(_openParty());
      addTearDown(week.dispose);
      final move = HemDinnerMove(
        weekOf: partyMonday,
        entryId: 'e-tonight',
        title: 'nut',
        from: _thu,
        to: _sat,
        joinsParty: true,
      );
      Future<void> write(HemDinnerMove m) => hemMoveDinner(
        week.service,
        m,
        recipeById: (id) => partyRecipes[id],
        profile: () => null,
      );

      await write(move);
      expect(week.stored.entryAt(_sat, MealSlot.middag)?.id, 'e-tonight');
      await write(move.movedTo(_thu));

      expect(week.stored.entryAt(_thu, MealSlot.middag)?.id, 'e-tonight');
      expect(week.stored.isPartyOn(_thu), isFalse);
      expect(week.stored.needsOn(_sat), nutFree);
      expect(week.stored.eaterCountFor(_sat, MealSlot.middag), 8);
      expect(week.stored.partyExtrasOn(_sat).single.id, 'e-cake');
    });
  });

  test(
    'a trade that would leave the guests leftovers is not written',
    () async {
      await withClock(Clock.fixed(_now), () async {
        final week = PartyWeek(
          partyWeek(
            entries: [partyDish('e-tonight', _sat, recipeId: 'safe')],
            parties: {_sat: nutFree},
          ).withBox(
            (day: DayOfWeek.sun, slot: MealSlot.middag),
            const Lunchbox(
              source: LunchboxSource.suggestion,
              recipeId: 'nut',
              recipeTitle: 'nut',
            ),
          ),
        );
        addTearDown(week.dispose);

        Future<HemDishWrite> write({required bool leavesParty}) =>
            hemMoveDinner(
              week.service,
              HemDinnerMove(
                weekOf: partyMonday,
                entryId: 'e-tonight',
                title: 'safe',
                from: _sat,
                to: DayOfWeek.sun,
                leavesParty: leavesParty,
              ),
              recipeById: (id) => partyRecipes[id],
              profile: () => null,
            );

        expect(await write(leavesParty: true), HemDishWrite.changed);
        expect(week.saves, 0);
        // The same move of a dinner that is not leaving a party is written.
        expect(await write(leavesParty: false), HemDishWrite.saved);
      });
    },
  );

  testWidgets('a teen opens a party and can change nothing', (tester) async {
    await atNow(tester, () async {
      final week = PartyWeek(
        _tonightParty(householdId: 'h1'),
      );
      addTearDown(week.dispose);
      await week.load();
      final teen = HouseholdWeekViewModel(
        loadRoster: () async => const [],
        currentUserId: () => 'u',
        isAdult: () => false,
        seen: SeenChangesStore(),
      );
      addTearDown(teen.dispose);
      await teen.show(week.vm.plan);
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => showMealOrParty(
                context,
                vm: week.vm,
                day: _thu,
                slot: MealSlot.middag,
                household: teen,
                openRecipe: (_) {},
                partyEnabled: () => true,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byType(PartyDinnerView), findsOneWidget);
      expect(find.text('Soppa'), findsOneWidget);
      expect(find.text('Kaka'), findsOneWidget);
      expect(find.byKey(const ValueKey('party-more')), findsNothing);
      expect(find.byKey(const ValueKey('party-add-side')), findsNothing);
    });
  });

  for (final accept in [false, true]) {
    testWidgets('Ändra onto a guest party asks, accepted $accept', (
      tester,
    ) async {
      await atNow(tester, () async {
        final week = PartyWeek(
          partyWeek(
            entries: [
              partyDish('e-tonight', _thu, recipeId: 'nut'),
              partyDish(
                'e-cake',
                _sat,
                recipeId: 'cake',
                course: PartyCourse.dessert,
              ),
            ],
            parties: {_sat: nutFree},
            counts: {_sat: 8},
          ),
        );
        addTearDown(week.dispose);
        final vm = HemViewModel(
          readWeek: week.service.readWeek,
          recipeById: (id) => partyRecipes[id],
          pantry: () async => const [],
          isOnline: () => true,
          householdPrefs: () async => UserAllergenPreferences.none,
          moveDinner: (move) => hemMoveDinner(
            week.service,
            move,
            recipeById: (id) => partyRecipes[id],
            profile: () => null,
          ),
          moveEnabled: () => true,
          fixedDinnerDays: () => const {DayOfWeek.sun},
          isAdult: () => true,
          partyEnabled: () => true,
        );
        await vm.load();
        await tester.pumpWidget(_section(vm));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(HemTonightCard.notTonightKey));
        await tester.pumpAndSettle();
        // The app's own pick passes the party by and asks nothing.
        expect(
          week.stored.entryAt(DayOfWeek.fri, MealSlot.middag)?.id,
          'e-tonight',
        );

        await tester.tap(find.byKey(HemDinnerMovedBand.changeKey));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('hem-not-tonight-day-sat')),
        );
        await tester.pumpAndSettle();
        expect(week.stored.entryAt(_sat, MealSlot.middag), isNull);
        expect(find.textContaining('nut innehåller'), findsOneWidget);
        await tester.tap(find.text(accept ? 'Lägg till ändå' : 'Avbryt'));
        await tester.pumpAndSettle();

        expect(
          week.stored
              .entryAt(accept ? _sat : DayOfWeek.fri, MealSlot.middag)
              ?.id,
          'e-tonight',
        );
        await tester.tap(find.byKey(HemDinnerMovedBand.undoKey));
        await tester.pumpAndSettle();

        expect(week.stored.entryAt(_thu, MealSlot.middag)?.id, 'e-tonight');
        expect(week.stored.isPartyOn(_thu), isFalse);
        expect(week.stored.needsOn(_sat), nutFree);
        expect(week.stored.partyExtrasOn(_sat).single.id, 'e-cake');
      });
    });
  }

  group('Ändra and Ångra once the dinner is a party\'s main dish', () {
    /// Hem over [week], with tonight's dinner put on Saturday's party by hand.
    Future<HemViewModel> onSaturday(
      WidgetTester tester,
      PartyWeek week, {
      NextWeekService? nextWeek,
    }) async {
      addTearDown(week.dispose);
      final vm = HemViewModel(
        readWeek: week.service.readWeek,
        recipeById: (id) => partyRecipes[id],
        pantry: () async => const [],
        isOnline: () => true,
        householdPrefs: () async => UserAllergenPreferences.none,
        moveDinner: (move) => hemMoveDinner(
          week.service,
          move,
          recipeById: (id) => partyRecipes[id],
          profile: () => null,
        ),
        moveEnabled: () => true,
        fixedDinnerDays: () => const {DayOfWeek.fri, DayOfWeek.sun},
        isAdult: () => true,
        partyEnabled: () => true,
        strikeDinner: (_, {required undo}) async => HemDishWrite.saved,
        nextWeek: () => nextWeek,
      );
      await vm.load();
      await tester.pumpWidget(_section(vm));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(HemTonightCard.notTonightKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('hem-not-tonight-day-sat')));
      await tester.pumpAndSettle();
      expect(week.stored.entryAt(_sat, MealSlot.middag)?.id, 'e-tonight');
      return vm;
    }

    Future<void> change(WidgetTester tester, DayOfWeek day) async {
      await tester.tap(find.byKey(HemDinnerMovedBand.changeKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('hem-not-tonight-day-${day.name}')));
      await tester.pumpAndSettle();
    }

    PartyWeek week({
      String tonight = 'safe',
      Map<DayOfWeek, String> others = const {},
      WeekParties parties = const {_sat: nutFree},
    }) => PartyWeek(
      partyWeek(
        entries: [
          partyDish('e-tonight', _thu, recipeId: tonight),
          for (final MapEntry(key: day, value: id) in others.entries)
            partyDish('e-${day.name}', day, recipeId: id),
        ],
        parties: parties,
        counts: {_sat: 8},
      ),
    );

    for (final accept in [false, true]) {
      testWidgets('the dish that takes its place is asked about, accepted '
          '$accept', (tester) async {
        await atNow(tester, () async {
          final stored = week(others: {DayOfWeek.fri: 'nut'});
          await onSaturday(tester, stored);
          await change(tester, DayOfWeek.fri);

          expect(find.textContaining('nut innehåller'), findsOneWidget);
          expect(
            stored.stored.entryAt(_sat, MealSlot.middag)?.id,
            'e-tonight',
          );
          await tester.tap(find.text(accept ? 'Lägg till ändå' : 'Avbryt'));
          await tester.pumpAndSettle();

          expect(
            stored.stored.entryAt(_sat, MealSlot.middag)?.id,
            accept ? 'e-fri' : 'e-tonight',
          );
          expect(stored.stored.needsOn(_sat), nutFree);
          expect(stored.stored.isPartyOn(DayOfWeek.fri), isFalse);
        });
      });
    }

    testWidgets('a dish the guests can eat takes its place unasked', (
      tester,
    ) async {
      await atNow(tester, () async {
        final stored = week(others: {DayOfWeek.fri: 'roast'});
        await onSaturday(tester, stored);
        await change(tester, DayOfWeek.fri);

        expect(find.text('Lägg till ändå'), findsNothing);
        expect(stored.stored.entryAt(_sat, MealSlot.middag)?.id, 'e-fri');
      });
    });

    testWidgets('traded with another party it is asked about there, and both '
        'parties stay on their days, Ångra included', (tester) async {
      await atNow(tester, () async {
        final stored = week(
          tonight: 'nut',
          others: {DayOfWeek.sun: 'roast'},
          parties: {_sat: const {}, DayOfWeek.sun: nutFree},
        );
        await onSaturday(tester, stored);
        await change(tester, DayOfWeek.sun);
        expect(find.textContaining('nut innehåller'), findsOneWidget);
        await tester.tap(find.text('Lägg till ändå'));
        await tester.pumpAndSettle();
        expect(
          stored.stored.entryAt(DayOfWeek.sun, MealSlot.middag)?.id,
          'e-tonight',
        );

        await tester.tap(find.byKey(HemDinnerMovedBand.undoKey));
        await tester.pumpAndSettle();

        expect(stored.stored.entryAt(_thu, MealSlot.middag)?.id, 'e-tonight');
        expect(stored.stored.isPartyOn(_thu), isFalse);
        expect(stored.stored.isPartyOn(_sat), isTrue);
        expect(stored.stored.needsOn(DayOfWeek.sun), nutFree);
      });
    });

    for (final accept in [false, true]) {
      testWidgets('Ångra asks about a dish planned tonight since, accepted '
          '$accept', (tester) async {
        await atNow(tester, () async {
          final stored = week();
          final vm = await onSaturday(tester, stored);
          stored.stored = stored.stored.copyWith(
            entries: [
              ...stored.stored.entries,
              partyDish('e-new', _thu, recipeId: 'nut'),
            ],
          );
          await vm.load();
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(HemDinnerMovedBand.undoKey));
          await tester.pumpAndSettle();

          expect(find.textContaining('nut innehåller'), findsOneWidget);
          await tester.tap(find.text(accept ? 'Lägg till ändå' : 'Avbryt'));
          await tester.pumpAndSettle();
          expect(
            stored.stored.entryAt(_sat, MealSlot.middag)?.id,
            accept ? 'e-new' : 'e-tonight',
          );
        });
      });
    }

    testWidgets('"Nästa vecka" from Ändra asks about the dish planned tonight '
        'since, before anything moves', (tester) async {
      await atNow(tester, () async {
        final stored = week();
        final nextWeek = _MockNextWeek();
        registerFallbackValue(stored.stored);
        registerFallbackValue(stored.stored.entries.first);
        when(() => nextWeek.canMarkEntry(any(), any())).thenReturn(true);
        final vm = await onSaturday(tester, stored, nextWeek: nextWeek);
        stored.stored = stored.stored.copyWith(
          entries: [
            ...stored.stored.entries,
            partyDish('e-new', _thu, recipeId: 'nut'),
          ],
        );
        await vm.load();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(HemDinnerMovedBand.changeKey));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(HemDinnerMovedBand.nextWeekKey));
        await tester.pumpAndSettle();

        expect(find.textContaining('nut innehåller'), findsOneWidget);
        await tester.tap(find.text('Avbryt'));
        await tester.pumpAndSettle();
        expect(stored.stored.entryAt(_sat, MealSlot.middag)?.id, 'e-tonight');
        verifyNever(() => nextWeek.markEntry(any(), any()));
      });
    });

    testWidgets('an evening of leftovers is not offered, as it would be the '
        'guests\' dinner', (tester) async {
      await atNow(tester, () async {
        final stored = week();
        stored.stored = stored.stored.withBox(
          (day: DayOfWeek.sun, slot: MealSlot.middag),
          const Lunchbox(
            source: LunchboxSource.suggestion,
            recipeId: 'nut',
            recipeTitle: 'nut',
          ),
        );
        final vm = await onSaturday(tester, stored);

        expect(vm.dinnerMover.otherDays, [DayOfWeek.fri]);
      });
    });
  });

  testWidgets('a party gone by the time it is opened says so', (tester) async {
    await atNow(tester, () async {
      // Hem still shows the party; the week read for the page has none.
      final week = PartyWeek(partyWeek(entries: [partyDish('e-main', _thu)]));
      addTearDown(week.service.onDispose);
      final vm = await _World(_tonightParty()).vm();
      await tester.pumpWidget(
        _section(
          vm,
          opener: () => HemPartyOpener(
            week: () => week.vm,
            household: () => HouseholdWeekViewModel(
              loadRoster: () async => const [],
              currentUserId: () => 'u',
              isAdult: () => true,
              seen: SeenChangesStore(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(HemTonightCard.partyKey));
      await tester.pumpAndSettle();

      expect(find.byType(PartyDinnerView), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
    });
  });

  for (final asList in [false, true]) {
    testWidgets('a teen\'s tap on a party goes to it, list $asList', (
      tester,
    ) async {
      await atNow(tester, () async {
        final week = PartyWeek(_tonightParty(householdId: 'h1'));
        addTearDown(week.dispose);
        await week.load();
        final teen = HouseholdWeekViewModel(
          loadRoster: () async => const [],
          currentUserId: () => 'u',
          isAdult: () => false,
          seen: SeenChangesStore(),
        );
        addTearDown(teen.dispose);
        await teen.show(week.vm.plan);
        final tapped = <DayOfWeek>[];
        await tester.pumpWidget(
          createLocalizedTestApp(
            wrapInScrollView: true,
            child: asList
                ? WeekMealList(
                    vm: week.vm,
                    plan: week.vm.plan!,
                    roster: const [],
                    household: teen,
                    readOnly: true,
                    partyEnabled: () => true,
                    onTapEmptySlot: (_, _) {},
                    onTapMeal: (day, _) => tapped.add(day),
                    onTapOvrigt: (_) {},
                  )
                : CalendarWeekTable(
                    vm: week.vm,
                    plan: week.vm.plan!,
                    todayIndex: -1,
                    roster: const [],
                    household: teen,
                    partyEnabled: () => true,
                    onTapEmptySlot: (_, _) {},
                    onTapRecipe: (_, {presentServings}) {},
                    onTapOvrigt: (_) {},
                    onTapPresence: (_, _) {},
                    onTapMeal: (day, _) => tapped.add(day),
                    onTapLunchbox: (_, _) {},
                  ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Stek'));

        expect(tapped, [_thu]);
      });
    });
  }

  for (final asList in [false, true]) {
    testWidgets('a teen\'s tap on a party without a main dish, list $asList', (
      tester,
    ) async {
      await atNow(tester, () async {
        final week = PartyWeek(
          partyWeek(
            householdId: 'h1',
            entries: [
              partyDish('e-cake', _thu, course: PartyCourse.dessert),
            ],
            parties: {_thu: const {}},
          ),
        );
        addTearDown(week.dispose);
        await week.load();
        final teen = HouseholdWeekViewModel(
          loadRoster: () async => const [],
          currentUserId: () => 'u',
          isAdult: () => false,
          seen: SeenChangesStore(),
        );
        addTearDown(teen.dispose);
        await teen.show(week.vm.plan);
        final tapped = <DayOfWeek>[];
        await tester.pumpWidget(
          createLocalizedTestApp(
            wrapInScrollView: true,
            child: asList
                ? WeekMealList(
                    vm: week.vm,
                    plan: week.vm.plan!,
                    roster: const [],
                    household: teen,
                    readOnly: true,
                    partyEnabled: () => true,
                    onTapEmptySlot: (_, _) {},
                    onTapMeal: (day, _) => tapped.add(day),
                    onTapOvrigt: (_) {},
                  )
                : CalendarWeekTable(
                    vm: week.vm,
                    plan: week.vm.plan!,
                    todayIndex: -1,
                    roster: const [],
                    household: teen,
                    partyEnabled: () => true,
                    onTapEmptySlot: (_, _) {},
                    onTapRecipe: (_, {presentServings}) {},
                    onTapOvrigt: (_) {},
                    onTapPresence: (_, _) {},
                    onTapMeal: (day, _) => tapped.add(day),
                    onTapLunchbox: (_, _) {},
                  ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          asList ? find.text('Bjudning').first : find.text('1 rätt'),
        );

        expect(tapped, [_thu]);
      });
    });
  }
}
