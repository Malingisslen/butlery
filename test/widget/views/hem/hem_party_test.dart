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
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/next_week_service.dart';
import 'package:butlery/services/menu/seen_changes_store.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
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
import 'hem_photo_contrast.dart';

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
  _World(this.plan, {this.photo, this.household});

  /// What those at home avoid; null reads no household for the dish.
  final UserAllergenPreferences? household;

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
      allergenScopeOn: () => false,
      allergenScope: household == null
          ? null
          : (_) async => MealAllergenScope(household: household!),
    );
    await vm.load();
    return vm;
  }
}

Widget _section(
  HemViewModel vm, {
  HemPartyOpener Function()? opener,
  bool libraryEmpty = false,
}) => createLocalizedTestApp(
  wrapInScrollView: true,
  child: HemSection(
    viewModel: vm,
    now: _now,
    firstName: 'Malin',
    libraryEmpty: libraryEmpty,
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

  group('what the household avoids is said tonight (BUT-2761)', () {
    const avoidsNuts = UserAllergenPreferences(
      trackedAllergens: {'nötter'},
      trackedDietary: {},
    );
    const line = 'Innehåller något som någon hemma undviker';

    Future<void> show(WidgetTester tester, WeeklyMenuPlan plan) async {
      final vm = await _World(plan, household: avoidsNuts).vm();
      await tester.pumpWidget(_section(vm));
      await tester.pumpAndSettle();
    }

    testWidgets('on the card of an ordinary dinner', (tester) async {
      await atNow(tester, () async {
        await show(tester, _openParty());

        expect(
          tester.widget<Text>(find.byKey(HemTonightCard.allergenKey)).data,
          line,
        );
      });
    });

    testWidgets('on the card only, when it is the party main dish', (
      tester,
    ) async {
      await atNow(tester, () async {
        await show(
          tester,
          partyWeek(
            entries: [partyDish('e-main', _thu, recipeId: 'nut')],
            parties: {_thu: const {}},
          ),
        );

        expect(find.text(line), findsOneWidget);
        expect(find.text('En rätt passar inte alla'), findsNothing);
      });
    });

    testWidgets('on the party row, when it is another of its dishes', (
      tester,
    ) async {
      await atNow(tester, () async {
        await show(
          tester,
          partyWeek(
            entries: [
              partyDish('e-main', _thu, recipeId: 'soup'),
              partyDish(
                'e-nut',
                _thu,
                recipeId: 'nut',
                course: PartyCourse.dessert,
              ),
            ],
            parties: {_thu: const {}},
          ),
        );

        expect(find.byKey(HemTonightCard.allergenKey), findsNothing);
        expect(find.text('En rätt passar inte alla'), findsOneWidget);
      });
    });

    for (final (name, dessert, box, line) in [
      ('a box with nuts', 'cake', 'nut', 'En rätt passar inte alla'),
      ('an unknown box', 'cake', 'unknown', 'En rätt är inte kontrollerad'),
      ('an unknown dessert', 'unknown', null, 'En rätt är inte kontrollerad'),
      ('a free dessert and box', 'cake', 'safe', null),
    ]) {
      testWidgets('in the party row for $name', (tester) async {
        await atNow(tester, () async {
          await show(
            tester,
            partyWeek(
              entries: [
                partyDish('e-main', _thu, recipeId: 'soup'),
                partyDish(
                  'e-dessert',
                  _thu,
                  recipeId: dessert,
                  course: PartyCourse.dessert,
                ),
              ],
              parties: {_thu: const {}},
            ).copyWith(
              lunchboxes: {
                if (box != null)
                  BoxSlots.lunch(_thu): Lunchbox(
                    source: LunchboxSource.prepDay,
                    recipeId: box,
                  ),
              },
            ),
          );

          expect(find.byKey(HemTonightCard.partyKey), findsOneWidget);
          expect(find.byKey(HemTonightCard.allergenKey), findsNothing);
          for (final said in [
            'En rätt passar inte alla',
            'En rätt är inte kontrollerad',
          ]) {
            expect(
              find.text(said),
              said == line ? findsOneWidget : findsNothing,
            );
          }
        });
      });
    }
  });

  const unsafeLine = 'En rätt passar inte alla';
  const uncheckedLine = 'En rätt är inte kontrollerad';

  /// Tonight's party for guests who avoid nuts, with [starter] and [main].
  WeeklyMenuPlan nutFreeTonight({
    String starter = 'soup',
    String main = 'roast',
    Set<String> needs = nutFree,
    String? lunchbox,
  }) =>
      partyWeek(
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
      ).copyWith(
        lunchboxes: {
          if (lunchbox != null)
            BoxSlots.lunch(_thu): Lunchbox(
              source: LunchboxSource.prepDay,
              recipeId: lunchbox,
            ),
        },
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
    ('the lunchbox has nuts', nutFreeTonight(lunchbox: 'nut'), unsafeLine),
    (
      'the lunchbox\'s recipe is not on this phone',
      nutFreeTonight(lunchbox: 'gone'),
      uncheckedLine,
    ),
    ('the lunchbox is free too', nutFreeTonight(lunchbox: 'safe'), null),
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

  for (final (recipeId, line) in [
    ('nut', unsafeLine),
    ('unknown', uncheckedLine),
    ('safe', null),
  ]) {
    testWidgets('a $recipeId lunch the same day gives ${line ?? 'nothing'}, '
        'and is no dish of the party', (tester) async {
      await atNow(tester, () async {
        final plan = nutFreeTonight();
        final vm = await _World(
          plan.copyWith(
            entries: [
              ...plan.entries,
              partyDish('e-l', _thu, slot: MealSlot.lunch, recipeId: recipeId),
            ],
          ),
        ).vm();
        await tester.pumpWidget(_section(vm));
        await tester.pumpAndSettle();

        expect(find.text('2 rätter · 8 äter'), findsOneWidget);
        for (final text in [unsafeLine, uncheckedLine]) {
          expect(
            find.text(text),
            text == line ? findsOneWidget : findsNothing,
          );
        }
      });
    });
  }

  group('no recipes of one\'s own (S-97)', () {
    /// The household's week names dishes this phone has no recipe for.
    Future<HemViewModel> show(WidgetTester tester, WeeklyMenuPlan plan) async {
      final vm = await (_World(plan)..libraryLoaded = false).vm();
      await tester.pumpWidget(_section(vm, libraryEmpty: true));
      await tester.pumpAndSettle();
      expect(find.text('Välkommen, Malin'), findsOneWidget);
      return vm;
    }

    testWidgets('tonight\'s dish is on the card by name, not to be cooked, '
        'and the party is not checked', (tester) async {
      await atNow(tester, () async {
        await show(tester, nutFreeTonight());

        expect(find.byKey(HemTonightCard.cardKey), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('hem-tonight-title')))
              .data,
          'roast',
        );
        expect(find.text('Börja laga'), findsNothing);
        expect(find.text('2 rätter · 8 äter'), findsOneWidget);
        expect(find.text(uncheckedLine), findsOneWidget);
        expect(find.text(unsafeLine), findsNothing);
      });
    });

    testWidgets('a party without a main dish has its row', (tester) async {
      await atNow(tester, () async {
        await show(
          tester,
          partyWeek(parties: {_thu: nutFree}, counts: {_thu: 8}),
        );

        expect(find.byKey(HemTonightCard.partyKey), findsOneWidget);
        expect(find.byKey(HemTonightCard.cardKey), findsNothing);
      });
    });

    testWidgets('a dinner moved away can still be taken back', (tester) async {
      await atNow(tester, () async {
        final world = _World(
          partyWeek(entries: [partyDish('e', _thu, recipeId: 'roast')]),
        )..libraryLoaded = false;
        final vm = await world.vm();
        await tester.pumpWidget(_section(vm, libraryEmpty: true));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(HemTonightCard.notTonightKey));
        await tester.pumpAndSettle();
        world.plan = partyWeek();
        await vm.load();
        await tester.pumpAndSettle();

        expect(vm.hero, isNull);
        expect(find.byKey(HemDinnerMovedBand.undoKey), findsOneWidget);
      });
    });

    testWidgets('an empty week shows nothing', (tester) async {
      await atNow(tester, () async {
        await show(tester, partyWeek());

        expect(find.byKey(HemTonightCard.partyKey), findsNothing);
        expect(find.byKey(HemTonightCard.cardKey), findsNothing);
      });
    });
  });

  group('tonight\'s party without a main dish', () {
    /// Only a dessert, for guests who avoid nuts. [later] plans Friday, which
    /// is then the dinner on the card.
    WeeklyMenuPlan noMain({
      String dessert = 'cake',
      bool later = false,
      bool main = false,
    }) => partyWeek(
      entries: [
        if (main) partyDish('e-main', _thu, recipeId: 'roast'),
        partyDish(
          'e-end',
          _thu,
          recipeId: dessert,
          course: PartyCourse.dessert,
        ),
        if (later) partyDish('e-fri', DayOfWeek.fri, recipeId: 'soup'),
      ],
      parties: {_thu: nutFree},
      counts: {_thu: 8},
    );

    final row = find.byKey(HemTonightCard.partyKey);
    final card = find.byKey(HemTonightCard.cardKey);
    Finder said(String text) =>
        find.descendant(of: row, matching: find.text(text));

    for (final later in [false, true]) {
      for (final (dessert, line) in [
        ('nut', unsafeLine),
        ('unknown', uncheckedLine),
        ('gone', uncheckedLine),
        ('cake', null),
      ]) {
        testWidgets('has its row, says ${line ?? 'nothing'} for $dessert, '
            'later dinner $later', (tester) async {
          await atNow(tester, () async {
            final vm = await _World(
              noMain(dessert: dessert, later: later),
            ).vm();
            await tester.pumpWidget(_section(vm));
            await tester.pumpAndSettle();

            expect(row, findsOneWidget);
            expect(said('Bjudning'), findsOneWidget);
            expect(said('Ikväll · 1 rätt · 8 äter'), findsOneWidget);
            for (final text in [unsafeLine, uncheckedLine]) {
              expect(said(text), text == line ? findsOneWidget : findsNothing);
            }
            expect(card, later ? findsOneWidget : findsNothing);
          });
        });
      }
    }

    testWidgets('stands above the card of a later day, which stays as it was', (
      tester,
    ) async {
      await atNow(tester, () async {
        final vm = await _World(noMain(later: true)).vm();
        await tester.pumpWidget(_section(vm));
        await tester.pumpAndSettle();

        expect(find.descendant(of: card, matching: row), findsNothing);
        expect(
          tester.getBottomLeft(row).dy,
          lessThan(tester.getTopLeft(card).dy),
        );
        expect(
          find.descendant(of: card, matching: find.textContaining('FREDAG')),
          findsOneWidget,
        );
        expect(find.byKey(HemTonightCard.notTonightKey), findsNothing);
      });
    });

    testWidgets('warns of what the library says once it is read', (
      tester,
    ) async {
      await atNow(tester, () async {
        final world = _World(noMain(dessert: 'nut'))..libraryLoaded = false;
        final vm = await world.vm();
        await tester.pumpWidget(_section(vm));
        await tester.pumpAndSettle();
        expect(said(uncheckedLine), findsOneWidget);

        world.libraryLoaded = true;
        await vm.resolveRecipe();
        await tester.pumpAndSettle();

        expect(said(unsafeLine), findsOneWidget);
      });
    });

    testWidgets('has its row and no verdict with no dishes at all', (
      tester,
    ) async {
      await atNow(tester, () async {
        final vm = await _World(
          partyWeek(parties: {_thu: nutFree}, counts: {_thu: 8}),
        ).vm();
        await tester.pumpWidget(_section(vm));
        await tester.pumpAndSettle();

        expect(row, findsOneWidget);
        expect(said(unsafeLine), findsNothing);
        expect(said(uncheckedLine), findsNothing);
      });
    });

    /// Hem over [week] with a library to suggest from, for a household that
    /// avoids nothing itself.
    Future<HemViewModel> suggesting(
      PartyWeek week,
      List<Recipe> library,
    ) async {
      addTearDown(week.dispose);
      final vm = HemViewModel(
        readWeek: week.service.readWeek,
        recipeById: (id) => partyRecipes[id],
        pantry: () async => const [],
        isOnline: () => true,
        library: () => library,
        householdPrefs: () async => UserAllergenPreferences.none,
        // With a swap the pool is read while a dish is still on the card.
        replaceDish: (_) async => HemDishWrite.saved,
        moveDinner: (_) async => HemDishWrite.saved,
        strikeDinner: (strike, {required undo}) => hemStrikeDinner(
          week.service,
          strike,
          undo: undo,
          recipeById: (id) => partyRecipes[id],
          profile: () => null,
        ),
        moveEnabled: () => true,
        fixedDinnerDays: () => DayOfWeek.values.toSet(),
        isAdult: () => true,
        partyEnabled: () => true,
      );
      await vm.load();
      return vm;
    }

    for (final (needs, suggested) in [
      (nutFree, 'safe'),
      (const <String>{}, 'nut'),
    ]) {
      testWidgets('the suggestion under it follows the guests, needs $needs', (
        tester,
      ) async {
        await atNow(tester, () async {
          final vm = await suggesting(
            PartyWeek(partyWeek(parties: {_thu: needs})),
            needs.isEmpty ? [nutDish] : [nutDish, safeDish],
          );
          await tester.pumpWidget(_section(vm));
          await tester.pumpAndSettle();

          expect(row, findsOneWidget);
          expect(vm.hero?.recipe?.id, suggested);
        });
      });
    }

    testWidgets('has no suggestion under it when nothing suits the guests', (
      tester,
    ) async {
      await atNow(tester, () async {
        final vm = await suggesting(
          PartyWeek(partyWeek(parties: {_thu: nutFree})),
          [nutDish, unknownDish],
        );
        await tester.pumpWidget(_section(vm));
        await tester.pumpAndSettle();

        expect(row, findsOneWidget);
        expect(card, findsNothing);
      });
    });

    testWidgets('is still there after "Stryk" took the main dish, and goes '
        'back on the card with Ångra', (tester) async {
      await atNow(tester, () async {
        final week = PartyWeek(noMain(dessert: 'nut', main: true));
        final vm = await suggesting(week, [safeDish]);
        await tester.pumpWidget(_section(vm));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(HemTonightCard.notTonightKey));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(HemDinnerMovedBand.strikeKey));
        await tester.pumpAndSettle();

        expect(week.stored.entryAt(_thu, MealSlot.middag), isNull);
        expect(vm.hero?.recipe?.id, 'safe');
        expect(find.descendant(of: card, matching: row), findsNothing);
        expect(said('Ikväll · 1 rätt · 8 äter'), findsOneWidget);
        expect(said(unsafeLine), findsOneWidget);

        await tester.tap(find.byKey(HemDinnerMovedBand.undoKey));
        await tester.pumpAndSettle();

        expect(find.descendant(of: card, matching: row), findsOneWidget);
        expect(said('2 rätter · 8 äter'), findsOneWidget);
      });
    });

    testWidgets('opens its page', (tester) async {
      await atNow(tester, () async {
        final week = PartyWeek(noMain());
        addTearDown(week.service.onDispose);
        final vm = await _World(noMain()).vm();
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
        await tester.tap(row);
        await tester.pumpAndSettle();

        expect(find.byType(PartyDinnerView), findsOneWidget);
        expect(find.text('Kaka'), findsOneWidget);
      });
    });

    for (final (name, plan, on) in [
      ('with the flag off', noMain(), false),
      ('on another day', _openParty(), true),
      (
        'when a stored week has a box at the middag, as in the week',
        // withBox refuses it, so only a stored week can hold one.
        noMain().copyWith(
          lunchboxes: const {
            (day: _thu, slot: MealSlot.middag): Lunchbox(
              source: LunchboxSource.suggestion,
              recipeId: 'soup',
              recipeTitle: 'soup',
            ),
          },
        ),
        true,
      ),
    ]) {
      testWidgets('has no row $name', (tester) async {
        await atNow(tester, () async {
          final vm = await _World(plan).vm(partyOn: on);
          await tester.pumpWidget(_section(vm));
          await tester.pumpAndSettle();

          expect(row, findsNothing);
        });
      });
    }

    testWidgets('is still there after "Nästa vecka" took the main dish, and '
        'goes back on the card with Ångra', (tester) async {
      await atNow(tester, () async {
        final week = PartyWeek(noMain(dessert: 'nut', main: true));
        addTearDown(week.dispose);
        final nextWeek = _MockNextWeek();
        const mark = NextWeekMark(
          outcome: NextWeekMarkOutcome.marked,
          recipeId: 'roast',
          title: 'Stek',
          ownerId: 'u',
        );
        registerFallbackValue(week.stored);
        registerFallbackValue(week.stored.entries.first);
        registerFallbackValue(mark);
        when(() => nextWeek.canMarkEntry(any(), any())).thenReturn(true);
        when(
          () => nextWeek.markEntry(any(), any()),
        ).thenAnswer((_) async => mark);
        when(
          () => nextWeek.undo(any()),
        ).thenAnswer((_) async => NextWeekUndo.undone);
        final vm = HemViewModel(
          readWeek: week.service.readWeek,
          recipeById: (id) => partyRecipes[id],
          pantry: () async => const [],
          isOnline: () => true,
          moveDinner: (_) async => HemDishWrite.saved,
          strikeDinner: (strike, {required undo}) => hemStrikeDinner(
            week.service,
            strike,
            undo: undo,
            recipeById: (id) => partyRecipes[id],
            profile: () => null,
          ),
          moveEnabled: () => true,
          fixedDinnerDays: () => DayOfWeek.values.toSet(),
          isAdult: () => true,
          partyEnabled: () => true,
          nextWeek: () => nextWeek,
        );
        await vm.load();
        await tester.pumpWidget(_section(vm));
        await tester.pumpAndSettle();
        expect(find.descendant(of: card, matching: row), findsOneWidget);

        await tester.tap(find.byKey(HemTonightCard.notTonightKey));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(HemDinnerMovedBand.nextWeekKey));
        await tester.pumpAndSettle();

        expect(week.stored.entryAt(_thu, MealSlot.middag), isNull);
        expect(card, findsNothing);
        expect(said('Ikväll · 1 rätt · 8 äter'), findsOneWidget);
        expect(said(unsafeLine), findsOneWidget);

        await tester.tap(find.byKey(HemDinnerMovedBand.undoKey));
        await tester.pumpAndSettle();

        expect(find.descendant(of: card, matching: row), findsOneWidget);
        expect(said('2 rätter · 8 äter'), findsOneWidget);
      });
    });
  });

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

  testWidgets('the eyebrow above the party row reads over a white photo', (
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

      expect(metaContrastOverWhite(tester), greaterThanOrEqualTo(4.5));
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

  testWidgets('the app\'s own pick passes by an emptied evening whose box is '
      'eaten at a party the dish does not suit', (tester) async {
    await atNow(tester, () async {
      const box = Lunchbox(
        source: LunchboxSource.leftovers,
        fromDay: DayOfWeek.fri,
      );
      final week = PartyWeek(
        partyWeek(
          entries: [partyDish('e-tonight', _thu, recipeId: 'nut')],
          parties: {_sat: nutFree},
        ).copyWith(lunchboxes: {BoxSlots.lunch(_sat): box}),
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
        isAdult: () => true,
        partyEnabled: () => true,
      );
      await vm.load();
      await tester.pumpWidget(_section(vm));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(HemTonightCard.notTonightKey));
      await tester.pumpAndSettle();

      expect(
        week.stored.entryAt(DayOfWeek.sun, MealSlot.middag)?.id,
        'e-tonight',
      );
      expect(
        week.stored.lunchboxes[BoxSlots.lunch(_sat)]?.recipeIdIn(week.stored),
        isNull,
      );
    });
  });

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
