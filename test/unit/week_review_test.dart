/// "Hur gick veckan" (hushållet del 8, S-82): the service-level contract. The
/// repository is mocked; the service, its store (over mock SharedPreferences)
/// and the pure planners behind it are real. Time comes from `clock`, so each
/// test pins "now" with `withClock`.
///
/// The service uses `ErrorHandlingMixin` but no `executeServiceOperation`, so
/// it needs no production ServiceLocator.
library;

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart'
    show FirebaseException, Timestamp;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/week_review.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/week_review_repository.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/menu/week_review/week_review_service.dart';

import '../test_support/invited_recipes.dart';

class _MockRepo extends Mock implements WeekReviewRepository {}

// 2026-12-21 is a Monday: the card asks about the week of 2026-12-14 (W51).
final _monday = DateTime(2026, 12, 21, 12);
// Thursday 2026-12-24: the silent path for the same week.
final _thursday = DateTime(2026, 12, 24, 10);
const _weekKey = '2026-W51';

Recipe _recipe(String id, double dl, {DateTime? lastCookedAt}) => Recipe(
  core: RecipeCore(
    id: id,
    title: id,
    description: '',
    ingredients: ['$dl dl mjöl'],
    structuredIngredients: [
      RecipeIngredient(
        amount: dl,
        unit: 'dl',
        name: 'mjöl',
        raw: '$dl dl mjöl',
      ),
    ],
    instructions: const ['x'],
    mealType: 'Middag',
    portions: 4,
    lastCookedAt: lastCookedAt,
  ),
  type: RecipeType.personal,
);

WeeklyMenuPlanEntry _entry(
  String id,
  DayOfWeek day,
  String recipeId, {
  String? ownerId,
}) => WeeklyMenuPlanEntry(
  id: id,
  day: day,
  slot: MealSlot.middag,
  recipeId: recipeId,
  recipeTitle: recipeId,
  recipeOwnerId: ownerId,
);

WeeklyMenuPlan _week({
  List<WeeklyMenuPlanEntry>? entries,
  WeekReview? review,
  Set<String> cooked = const {},
  String? householdId,
  String revId = 'rev1',
  DateTime? weekStart,
}) => WeeklyMenuPlan(
  id: 'u1_$_weekKey',
  userId: householdId ?? 'u1',
  weekStartDate: weekStart ?? DateTime(2026, 12, 14),
  entries:
      entries ??
      [
        _entry('e1', DayOfWeek.mon, 'r1'),
        _entry('e2', DayOfWeek.tue, 'r2', ownerId: 'u2'),
      ],
  createdAt: DateTime(2026, 12, 1),
  updatedAt: DateTime(2026, 12, 1),
  revId: revId,
  householdId: householdId,
  review: review,
  cooked: WeekCookedMarks({for (final id in cooked) id: Timestamp.now()}),
);

WeekReview _review(DateTime at, {bool auto = false, bool undone = false}) =>
    WeekReview.fromFirestore({
      'at': Timestamp.fromDate(at),
      'auto': auto,
      'undone': undone,
    })!;

PantryItem _flour(double dl) => PantryItem(
  id: 'flour',
  ingredientName: 'Mjöl',
  quantity: dl,
  unit: 'dl',
  location: PantryLocation.pantry,
  addedAt: DateTime.utc(2026, 1, 1),
);

class _Call {
  _Call(this.args);
  final Map<Symbol, dynamic> args;
  T get<T>(Symbol name) => args[name] as T;
}

class _Harness {
  _Harness({bool wired = true}) {
    when(
      () => repo.readWeekFromServer(
        householdId: any(named: 'householdId'),
        ownerId: any(named: 'ownerId'),
        weekKey: any(named: 'weekKey'),
      ),
    ).thenAnswer((i) async {
      weekReads++;
      weekReadArgs.add(_Call(i.namedArguments));
      if (readWeekThrows != null) throw readWeekThrows!;
      return serverWeek;
    });
    when(() => repo.cookEventsBetween(any(), any(), any())).thenAnswer((
      i,
    ) async {
      eventReads.add((
        i.positionalArguments[1] as DateTime,
        i.positionalArguments[2] as DateTime,
      ));
      if (eventsThrows != null) throw eventsThrows!;
      return events;
    });
    when(
      () => repo.settle(
        userId: any(named: 'userId'),
        week: any(named: 'week'),
        auto: any(named: 'auto'),
        pantryHouseholdId: any(named: 'pantryHouseholdId'),
        takes: any(named: 'takes'),
        cooks: any(named: 'cooks'),
        marks: any(named: 'marks'),
        onLateRefusal: any(named: 'onLateRefusal'),
      ),
    ).thenAnswer((i) async {
      settles.add(_Call(i.namedArguments));
      final err = settleErrors.isEmpty ? null : settleErrors.removeAt(0);
      if (err != null) throw err;
    });
    when(
      () => repo.undo(
        userId: any(named: 'userId'),
        week: any(named: 'week'),
        pantryHouseholdId: any(named: 'pantryHouseholdId'),
        takes: any(named: 'takes'),
        eventIds: any(named: 'eventIds'),
        unbumps: any(named: 'unbumps'),
        marks: any(named: 'marks'),
      ),
    ).thenAnswer((i) async => undos.add(_Call(i.namedArguments)));
    when(
      () => repo.setCookedMark(
        week: any(named: 'week'),
        entryId: any(named: 'entryId'),
        cooked: any(named: 'cooked'),
      ),
    ).thenAnswer((i) async => marks.add(_Call(i.namedArguments)));
    service = WeekReviewService(
      repository: repo,
      currentUserId: () => uid,
      weekHouseholdIdFor: (_) async => householdId,
      pantryHouseholdIdFor: (_) async => pantryHouseholdId,
      readPantry: (_) async {
        pantryReads++;
        return pantry;
      },
      libraryRecipe: (id) => ownRecipes[id],
      otherRecipe: (owner, id) async {
        if (otherThrows) throw StateError('no access');
        return otherRecipes['$owner/$id'];
      },
      enabled: () => enabled,
      householdSize: (_) => 4,
      portionHousehold: wired ? (_) async => portions : null,
    );
  }

  final repo = _MockRepo();
  late final WeekReviewService service;

  String? uid = 'u1';
  String? householdId;
  String? pantryHouseholdId;
  bool enabled = true;

  /// Null where the household could not be read.
  PortionHousehold? portions = PortionHousehold.off;
  bool otherThrows = false;
  WeeklyMenuPlan? serverWeek = _week();
  Object? readWeekThrows;
  Object? eventsThrows;
  List<({String recipeId, DateTime cookedAt})> events = [];
  List<PantryItem> pantry = [_flour(10)];
  final ownRecipes = <String, Recipe>{
    'r1': _recipe('r1', 2, lastCookedAt: DateTime(2026, 11, 1)),
  };
  final otherRecipes = <String, Recipe>{'u2/r2': _recipe('r2', 3)};

  int weekReads = 0;
  final weekReadArgs = <_Call>[];
  int pantryReads = 0;
  final eventReads = <(DateTime, DateTime)>[];
  final settles = <_Call>[];
  final settleErrors = <Object?>[];
  final undos = <_Call>[];
  final marks = <_Call>[];

  List<WeekReviewCook> cooksOf(_Call c) => c.get<List<WeekReviewCook>>(#cooks);
  List<WeekReviewPantryTake> takesOf(_Call c) =>
      c.get<List<WeekReviewPantryTake>>(#takes);

  int get repoCalls =>
      weekReads +
      eventReads.length +
      settles.length +
      undos.length +
      marks.length;

  Future<WeekReviewCard> card() async {
    final s = await service.check(sundayDinnerCooked: false);
    expect(s, isA<WeekReviewCard>());
    return s as WeekReviewCard;
  }

  Set<String> get allIds => {'e1', 'e2'};
}

void main() {
  setUpAll(() {
    registerFallbackValue(
      const WeekReviewTarget(
        householdId: null,
        ownerId: '',
        weekKey: '',
        storedRevId: null,
      ),
    );
    registerFallbackValue(<WeekReviewPantryTake>[]);
    registerFallbackValue(<WeekReviewCook>[]);
    registerFallbackValue(<WeekReviewUnbump>[]);
    registerFallbackValue(<String>[]);
    registerFallbackValue(DateTime(2026));
    registerFallbackValue((Object e) {});
  });

  late _Harness h;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    h = _Harness();
  });

  tearDown(() => h.service.dispose());

  Future<T> at<T>(DateTime now, Future<T> Function() body) =>
      withClock(Clock.fixed(now), body);

  group('no double deduction', () {
    test('after the card is answered, the next check reads nothing and '
        'settles nothing; the band offers Ångra', () async {
      await at(_monday, () async {
        final card = await h.card();
        await h.service.answer(card, h.allIds);
        final reads = h.weekReads;

        final next = await h.service.check(sundayDinnerCooked: false);

        expect(h.settles, hasLength(1));
        expect(h.weekReads, reads);
        expect(h.eventReads, hasLength(1));
        expect(next, isA<WeekReviewBand>());
        expect((next as WeekReviewBand).canUndo, isTrue);
        expect(next.weekKey, _weekKey);
      });
    });

    test('a cook event of the person in the week keeps that dinner out of '
        'the pantry take (S-12)', () async {
      h.events = [(recipeId: 'r1', cookedAt: DateTime(2026, 12, 14, 19))];

      await at(_thursday, () async {
        await h.service.check(sundayDinnerCooked: false);
      });

      final takes = h.takesOf(h.settles.single);
      expect(takes.single.itemId, 'flour');
      expect(takes.single.amount, closeTo(3, 1e-9));
    });

    test('a household mark keeps that dinner out of the take, whoever '
        'answers', () async {
      h.serverWeek = _week(cooked: {'e1'});

      await at(_thursday, () async {
        await h.service.check(sundayDinnerCooked: false);
      });

      expect(h.takesOf(h.settles.single).single.amount, closeTo(3, 1e-9));
    });

    test('a dinner that was leftovers later in the week takes the bigger '
        'batch (BUT-2540)', () async {
      Future<double> taken({required bool evening}) async {
        final h = _Harness();
        addTearDown(h.service.dispose);
        SharedPreferences.setMockInitialValues({});
        h.serverWeek = _week(entries: [_entry('e1', DayOfWeek.mon, 'r1')])
            .copyWith(
              lunchboxes: {
                if (evening)
                  (day: DayOfWeek.wed, slot: MealSlot.middag): const Lunchbox(
                    source: LunchboxSource.leftovers,
                    fromDay: DayOfWeek.mon,
                    portions: 4,
                    dinner: LeftoverDinner.asked,
                  ),
              },
            );
        await at(
          _thursday,
          () => h.service.check(sundayDinnerCooked: false),
        );
        return h.takesOf(h.settles.single).single.amount;
      }

      final asWritten = await taken(evening: false);
      final portions = _recipe('r1', 2).portions!;

      expect(
        await taken(evening: true),
        closeTo(asWritten * 8 / portions, 1e-9),
      );
    });

    test('a dinner cooked with a swap takes the substitute from the '
        'pantry', () async {
      h.serverWeek = _week(
        entries: [
          _entry('e1', DayOfWeek.mon, 'r1').copyWith(
            variants: [
              EntryVariant(
                kind: EntryVariantKind.swap,
                ingredientIndex: 0,
                lineHash: LineChoices.hashOf('2.0 dl mjöl'),
                chosen: '2 dl havremjöl',
              ),
            ],
          ),
        ],
      );
      h.pantry = [
        _flour(10),
        PantryItem(
          id: 'oat',
          ingredientName: 'havremjöl',
          quantity: 10,
          unit: 'dl',
          location: PantryLocation.pantry,
          addedAt: DateTime.utc(2026, 1, 1),
        ),
      ];

      await at(_thursday, () async {
        await h.service.check(sundayDinnerCooked: false);
      });

      expect(h.takesOf(h.settles.single).map((t) => t.itemId), ['oat']);
    });

    group('a swap on one portion', () {
      WeeklyMenuPlan swapped({String line = '2.0 dl mjöl'}) => _week(
        entries: [
          _entry('e1', DayOfWeek.mon, 'r1').copyWith(
            variants: [
              EntryVariant(
                kind: EntryVariantKind.portionSwap,
                ingredientIndex: 0,
                lineHash: LineChoices.hashOf(line),
                chosen: '2 dl havremjöl',
                reasonKey: 'gluten',
              ),
            ],
          ),
        ],
      );
      final household = PortionHousehold(
        on: true,
        eaters: const [
          PortionEater(memberId: 'elsa', allergens: {'gluten'}, diets: {}),
        ],
        people: {
          for (final id in ['u1', 'erik', 'liv', 'elsa'])
            id: UserAllergenPreferences.none,
        },
      );
      final stock = [
        _flour(10),
        PantryItem(
          id: 'oat',
          ingredientName: 'havremjöl',
          quantity: 10,
          unit: 'dl',
          location: PantryLocation.pantry,
          addedAt: DateTime.utc(2026, 1, 1),
        ),
      ];

      Future<WeekReviewState> thursday(_Harness h) =>
          at(_thursday, () => h.service.check(sundayDinnerCooked: false));

      test('waits for a household that cannot be read, then takes both '
          'foods', () async {
        h
          ..serverWeek = swapped()
          ..pantry = stock
          ..portions = null;

        expect(await thursday(h), isA<WeekReviewNone>());
        expect(h.settles, isEmpty);

        h.portions = household;
        expect(await thursday(h), isA<WeekReviewBand>());
        expect(
          {for (final t in h.takesOf(h.settles.single)) t.itemId},
          {'flour', 'oat'},
        );
      });

      test('waits also where no household reader is wired', () async {
        final bare = _Harness(wired: false)
          ..serverWeek = swapped()
          ..pantry = stock;
        addTearDown(bare.service.dispose);

        expect(await thursday(bare), isA<WeekReviewNone>());
        expect(bare.settles, isEmpty);
      });

      test(
        'on a row rewritten since has lapsed and holds nothing up',
        () async {
          h
            ..serverWeek = swapped(line: '3 dl mjöl')
            ..pantry = stock
            ..portions = null;

          expect(await thursday(h), isA<WeekReviewBand>());
          expect(
            h.takesOf(h.settles.single).map((t) => t.itemId),
            ['flour'],
          );
        },
      );

      test('the answered card can be answered again once it is read', () async {
        h
          ..serverWeek = swapped()
          ..pantry = stock
          ..portions = null;

        await at(DateTime(2026, 12, 21, 10), () async {
          final card = await h.card();
          await expectLater(
            h.service.answer(card, {'e1'}),
            throwsStateError,
          );
          expect(h.settles, isEmpty);
          h.portions = household;
          await h.service.answer(await h.card(), {'e1'});
        });

        expect(h.settles, hasLength(1));
      });

      test('that nobody ticked as cooked holds nothing up', () async {
        h
          ..serverWeek = swapped()
          ..portions = null;

        await at(DateTime(2026, 12, 21, 10), () async {
          await h.service.answer(await h.card(), const {});
        });

        expect(h.settles, hasLength(1));
      });
    });

    test('every dinner already cooked: settles with nothing to take and '
        'never reads the pantry', () async {
      h.serverWeek = _week(cooked: {'e1', 'e2'});

      await at(_thursday, () async {
        await h.service.check(sundayDinnerCooked: false);
      });

      expect(h.takesOf(h.settles.single), isEmpty);
      expect(h.pantryReads, 0);
    });

    test(
      'Ångra twice puts back once',
      () async {
        await at(_thursday, () async {
          await h.service.check(sundayDinnerCooked: false);
          h.serverWeek = _week(
            review: _review(_thursday, auto: true),
            revId: 'rev2',
          );
          await h.service.undo();
          h.serverWeek = _week(
            review: _review(_thursday, auto: true, undone: true),
            revId: 'rev3',
          );
          await h.service.undo();
        });

        expect(h.undos, hasLength(1));
      },
    );

    test('Ångra on a week another phone already undid writes nothing and '
        'clears the record', () async {
      await at(_thursday, () async {
        await h.service.check(sundayDinnerCooked: false);
        h.serverWeek = _week(
          review: _review(_thursday, auto: true, undone: true),
          revId: 'rev3',
        );
        await h.service.undo();
        expect(h.undos, isEmpty);
        expect(
          await h.service.check(sundayDinnerCooked: false),
          isA<WeekReviewNone>(),
        );
      });
    });

    test(
      'a refused silent settling shows nothing and is tried again',
      () async {
        h.settleErrors.add(
          FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
          ),
        );
        await at(_thursday, () async {
          expect(
            await h.service.check(sundayDinnerCooked: false),
            isA<WeekReviewNone>(),
          );
          await h.service.check(sundayDinnerCooked: false);
        });
        expect(h.settles, hasLength(2));
      },
    );

    test(
      'cook events that cannot be read show nothing and settle nothing',
      () async {
        h.eventsThrows = FirebaseException(
          plugin: 'cloud_firestore',
          code: 'unavailable',
        );
        await at(_thursday, () async {
          expect(
            await h.service.check(sundayDinnerCooked: false),
            isA<WeekReviewNone>(),
          );
        });
        expect(h.settles, isEmpty);
      },
    );

    test(
      'Ångra before the settling reached the server keeps Ångra for later',
      () async {
        await at(_thursday, () async {
          await h.service.check(sundayDinnerCooked: false);
          // The server still shows the week without `review`.
          h.serverWeek = _week(revId: 'rev1');
          await expectLater(h.service.undo(), throwsStateError);
          final again = await h.service.check(sundayDinnerCooked: false);
          expect(again, isA<WeekReviewBand>());
          expect((again as WeekReviewBand).canUndo, isTrue);
        });

        expect(h.undos, isEmpty);
      },
    );

    test('two checks at once on Thursday settle once', () async {
      await at(_thursday, () async {
        await Future.wait([
          h.service.check(sundayDinnerCooked: false),
          h.service.check(sundayDinnerCooked: false),
        ]);
      });

      expect(h.settles, hasLength(1));
    });
  });

  group('the silent path (from Thursday)', () {
    test('settles with auto: true, writes NO cook events and takes the '
        'pantry rows; the band offers Ångra', () async {
      await at(_thursday, () async {
        final state = await h.service.check(sundayDinnerCooked: false);

        expect(state, isA<WeekReviewBand>());
        expect((state as WeekReviewBand).canUndo, isTrue);
      });

      final call = h.settles.single;
      expect(call.get<bool>(#auto), isTrue);
      expect(h.cooksOf(call), isEmpty);
      final takes = h.takesOf(call);
      expect(takes.single.itemId, 'flour');
      expect(takes.single.amount, closeTo(5, 1e-9));
      expect(call.get<WeekReviewTarget>(#week).weekKey, _weekKey);
      expect(call.get<WeekReviewTarget>(#week).storedRevId, 'rev1');
      expect(call.get<String>(#userId), 'u1');
    });

    test('Sunday before 21:00 settles the week BEFORE, silently', () async {
      await at(DateTime(2026, 12, 20, 20, 59), () async {
        await h.service.check(sundayDinnerCooked: false);
      });

      expect(h.settles.single.get<bool>(#auto), isTrue);
      expect(
        h.settles.single.get<WeekReviewTarget>(#week).weekKey,
        _weekKey,
      );
    });

    test('a dinner nobody was home for takes nothing silently, but a ticked '
        'one still does (BUT-2730)', () async {
      final nobodyMonday = _week().copyWith(
        presenceBySlot: {
          DayOfWeek.mon: {MealSlot.middag: const []},
        },
      );

      h.serverWeek = nobodyMonday;
      await at(_thursday, () async {
        await h.service.check(sundayDinnerCooked: false);
      });
      // Only Tuesday's 3 dl, not Monday's 2 dl as well.
      expect(h.takesOf(h.settles.single).single.amount, closeTo(3, 1e-9));

      SharedPreferences.setMockInitialValues({});
      final ticked = _Harness()..serverWeek = nobodyMonday;
      addTearDown(ticked.service.dispose);
      await at(_monday, () async {
        await ticked.service.answer(await ticked.card(), ticked.allIds);
      });
      expect(
        ticked.takesOf(ticked.settles.single).single.amount,
        closeTo(5, 1e-9),
      );
    });

    test('a dinner nobody was home for takes only what its lunchboxes took, '
        'silently and ticked (BUT-2733)', () async {
      final boxesOnly = _week().copyWith(
        presenceBySlot: {
          DayOfWeek.mon: {MealSlot.middag: const []},
        },
        lunchboxes: {
          (day: DayOfWeek.wed, slot: MealSlot.lunch): const Lunchbox(
            source: LunchboxSource.leftovers,
            fromDay: DayOfWeek.mon,
            portions: 2,
          ),
        },
      );
      // Half of Monday's four portions, so 1 dl, and Tuesday's 3 dl.
      h.serverWeek = boxesOnly;
      await at(_thursday, () async {
        await h.service.check(sundayDinnerCooked: false);
      });
      expect(h.takesOf(h.settles.single).single.amount, closeTo(4, 1e-9));

      SharedPreferences.setMockInitialValues({});
      final ticked = _Harness()..serverWeek = boxesOnly;
      addTearDown(ticked.service.dispose);
      await at(_monday, () async {
        await ticked.service.answer(await ticked.card(), ticked.allIds);
      });
      expect(
        ticked.takesOf(ticked.settles.single).single.amount,
        closeTo(4, 1e-9),
      );
    });

    test('nothing is settled on a week with no dinners: it is marked done '
        'and the next check reads nothing', () async {
      h.serverWeek = _week(entries: const []);

      await at(_thursday, () async {
        expect(
          await h.service.check(sundayDinnerCooked: false),
          isA<WeekReviewNone>(),
        );
        final reads = h.weekReads;
        await h.service.check(sundayDinnerCooked: false);
        expect(h.weekReads, reads);
      });
      expect(h.settles, isEmpty);
    });
  });

  group('the card', () {
    test(
      'Monday shows the card for last week with the open dinners counted',
      () async {
        await at(_monday, () async {
          final card = await h.card();

          expect(card.dinners.map((d) => d.entry.id), ['e1', 'e2']);
          expect(card.openCount, 2);
          expect(card.refusedBefore, isFalse);
          expect(h.eventReads.single.$1, DateTime(2026, 12, 14));
          expect(h.eventReads.single.$2, DateTime(2026, 12, 21));
        });
        expect(h.settles, isEmpty);
      },
    );

    test(
      'the cross hides the card on this phone and takes NOTHING (P2)',
      () async {
        await at(_monday, () async {
          final card = await h.card();
          await h.service.hide(card);

          expect(
            await h.service.check(sundayDinnerCooked: false),
            isA<WeekReviewNone>(),
          );
        });

        expect(h.settles, isEmpty);
        expect(h.weekReads, 1);
        expect(h.eventReads, hasLength(1));
      },
    );

    test('hidden on Monday, the silent deduction still happens from '
        'Thursday for that same week', () async {
      await at(_monday, () async {
        await h.service.hide(await h.card());
      });

      await at(_thursday, () async {
        final state = await h.service.check(sundayDinnerCooked: false);
        expect(state, isA<WeekReviewBand>());
      });

      expect(h.settles, hasLength(1));
      expect(h.settles.single.get<bool>(#auto), isTrue);
      expect(
        h.takesOf(h.settles.single).single.amount,
        closeTo(5, 1e-9),
      );
    });

    test('answering with every dinner ticked writes one event per day and '
        'takes the pantry once', () async {
      await at(_monday, () async {
        await h.service.answer(await h.card(), h.allIds);
      });

      final call = h.settles.single;
      expect(call.get<bool>(#auto), isFalse);
      expect(h.cooksOf(call).map((c) => c.recipeId), ['r1', 'r2']);
      expect(h.takesOf(call).single.amount, closeTo(5, 1e-9));
      expect(h.takesOf(call).single.emptiesRow, isFalse);
    });

    test(
      'a dinner left unticked is let go: no event, no pantry take',
      () async {
        await at(_monday, () async {
          await h.service.answer(await h.card(), {'e1'});
        });

        final call = h.settles.single;
        expect(h.cooksOf(call).map((c) => c.recipeId), ['r1']);
        expect(h.takesOf(call).single.amount, closeTo(2, 1e-9));
      },
    );

    test(
      'on a household week, ticked dishes another member owns get a cooked '
      'mark, and Ångra takes off those marks only',
      () async {
        final h = _Harness()..householdId = 'h1';
        h.serverWeek = _week(
          householdId: 'h1',
          cooked: {'e3'},
          entries: [
            _entry('e1', DayOfWeek.mon, 'r1', ownerId: 'u1'),
            _entry('e2', DayOfWeek.tue, 'r2', ownerId: 'u2'),
            _entry('e3', DayOfWeek.wed, 'r3', ownerId: 'u2'),
            _entry('e4', DayOfWeek.thu, 'r4', ownerId: 'u2'),
            _entry('e5', DayOfWeek.fri, 'r5'),
          ],
        );
        await withClock(Clock.fixed(_monday), () async {
          await h.service.answer(await h.card(), {'e1', 'e2', 'e3', 'e5'});
          h.serverWeek = _week(householdId: 'h1', review: _review(_monday));
          await h.service.undo();
        });
        expect(h.settles.single.get<List<String>>(#marks), ['e2']);
        expect(h.undos.single.get<List<String>>(#marks), ['e2']);
      },
    );

    for (final (name, now) in [
      ('the answer', _monday),
      ('the silent settling', _thursday),
    ]) {
      test('a dish the person cooked whose household mark was never written '
          'gets it with $name, takes nothing, and Ångra leaves it', () async {
        final h = _Harness()
          ..householdId = 'h1'
          ..events = [(recipeId: 'r2', cookedAt: DateTime(2026, 12, 15, 19))]
          ..serverWeek = _week(
            householdId: 'h1',
            entries: [_entry('e2', DayOfWeek.tue, 'r2', ownerId: 'u2')],
          );
        await withClock(Clock.fixed(now), () async {
          final state = await h.service.check(sundayDinnerCooked: false);
          if (state is WeekReviewCard) await h.service.answer(state, const {});
          h.serverWeek = _week(householdId: 'h1', review: _review(now));
          await h.service.undo();
        });
        final call = h.settles.single;
        expect(call.get<List<String>>(#marks), ['e2']);
        expect(h.takesOf(call), isEmpty);
        expect(h.cooksOf(call), isEmpty);
        expect(h.undos.single.get<List<String>>(#marks), isEmpty);
      });
    }

    test('the person\'s own week gets no marks', () async {
      final h = _Harness();
      await withClock(Clock.fixed(_monday), () async {
        await h.service.answer(await h.card(), h.allIds);
      });
      expect(h.settles.single.get<List<String>>(#marks), isEmpty);
    });

    test('answering with nothing ticked still closes the week without '
        'taking or writing anything', () async {
      await at(_monday, () async {
        await h.service.answer(await h.card(), const {});
      });

      expect(h.cooksOf(h.settles.single), isEmpty);
      expect(h.takesOf(h.settles.single), isEmpty);
      expect(h.pantryReads, 0);
    });

    test('a dinner already cooked is locked: ticking it again writes no '
        'event', () async {
      h.events = [(recipeId: 'r1', cookedAt: DateTime(2026, 12, 14, 19))];

      await at(_monday, () async {
        final card = await h.card();
        expect(card.openCount, 1);
        await h.service.answer(card, h.allIds);
      });

      expect(h.cooksOf(h.settles.single).map((c) => c.recipeId), ['r2']);
    });
  });

  group('whose recipe is counted', () {
    test(
      'only the person\'s own recipe is bumped; another member\'s recipe '
      'gives an event without a bump but still takes its pantry rows',
      () async {
        await at(_monday, () async {
          await h.service.answer(await h.card(), h.allIds);
        });

        final cooks = h.cooksOf(h.settles.single);
        expect(cooks.firstWhere((c) => c.recipeId == 'r1').bumpsRecipe, isTrue);
        final theirs = cooks.firstWhere((c) => c.recipeId == 'r2');
        expect(theirs.bumpsRecipe, isFalse);
        expect(theirs.previousLastCookedAt, isNull);
        expect(h.takesOf(h.settles.single).single.amount, closeTo(5, 1e-9));
      },
    );

    test('another member\'s recipe that cannot be read is left out of the '
        'take, and the week still settles', () async {
      h.otherThrows = true;

      await at(_monday, () async {
        await h.service.answer(await h.card(), h.allIds);
      });

      expect(h.settles, hasLength(1));
      expect(h.takesOf(h.settles.single).single.amount, closeTo(2, 1e-9));
    });

    test('the recipe\'s earlier lastCookedAt travels with the cook so only '
        'a later time can be set, and Ångra gives it back', () async {
      await at(_monday, () async {
        await h.service.answer(await h.card(), h.allIds);
      });
      final own = h
          .cooksOf(h.settles.single)
          .firstWhere(
            (c) => c.recipeId == 'r1',
          );
      expect(own.previousLastCookedAt, DateTime(2026, 11, 1));

      await at(_monday, () async {
        h.serverWeek = _week(review: _review(_monday), revId: 'rev2');
        await h.service.undo();
      });

      final unbump = h.undos.single
          .get<List<WeekReviewUnbump>>(#unbumps)
          .single;
      expect(unbump.recipeId, 'r1');
      expect(unbump.lastCookedAt, DateTime(2026, 11, 1));
      expect(unbump.eventId, own.eventId);
    });

    test(
      'a recipe that never had a lastCookedAt is unbumped to none',
      () async {
        h.ownRecipes['r1'] = _recipe('r1', 2);

        await at(_monday, () async {
          await h.service.answer(await h.card(), h.allIds);
          h.serverWeek = _week(review: _review(_monday), revId: 'rev2');
          await h.service.undo();
        });

        final unbump = h.undos.single
            .get<List<WeekReviewUnbump>>(#unbumps)
            .single;
        expect(unbump.lastCookedAt, isNull);
      },
    );

    test('a recipe deleted since it was loaded: settles again without any '
        'bump and Ångra then lowers nothing', () async {
      h.settleErrors.add(
        FirebaseException(plugin: 'cloud_firestore', code: 'not-found'),
      );

      await at(_monday, () async {
        await h.service.answer(await h.card(), h.allIds);
        h.serverWeek = _week(review: _review(_monday), revId: 'rev2');
        await h.service.undo();
      });

      expect(h.settles, hasLength(2));
      expect(h.cooksOf(h.settles[0]).any((c) => c.bumpsRecipe), isTrue);
      expect(h.cooksOf(h.settles[1]).any((c) => c.bumpsRecipe), isFalse);
      expect(h.cooksOf(h.settles[1]), hasLength(2));
      expect(h.undos.single.get<List<WeekReviewUnbump>>(#unbumps), isEmpty);
    });

    group('a dish the person is invited to (BUT-2660)', () {
      Future<void> answerThenUndo() => at(_monday, () async {
        await h.service.answer(await h.card(), h.allIds);
        h.serverWeek = _week(review: _review(_monday), revId: 'rev2');
        await h.service.undo();
      });

      List<WeekReviewUnbump> unbumps() =>
          h.undos.single.get<List<WeekReviewUnbump>>(#unbumps);

      final refused = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );

      setUp(() {
        h.ownRecipes['r2'] = invitedRecipe(
          'r2',
          lastCookedAt: DateTime(2026, 12, 2),
        );
      });

      test('is counted on the copy, and Ångra finds the copy and the date '
          'again', () async {
        await answerThenUndo();

        final cook = h.cooksOf(h.settles.single).last;
        expect((cook.recipeId, cook.bumpsRecipe), ('r2', true));
        expect(cook.invitedCopyId, 'anna_r2');
        expect(
          [for (final u in unbumps()) u.invitedCopyId],
          [null, 'anna_r2'],
        );
        expect(unbumps().last.lastCookedAt, DateTime(2026, 12, 2));
      });

      test('settles without that count alone when the invitation has '
          'ended', () async {
        h.settleErrors.add(refused);
        await answerThenUndo();

        expect(h.settles, hasLength(2));
        final again = h.cooksOf(h.settles.last);
        expect([for (final c in again) c.recipeId], ['r1', 'r2']);
        expect([for (final c in again) c.bumpsRecipe], [true, false]);
        expect([for (final u in unbumps()) u.recipeId], ['r1']);
      });

      test('a week the server refuses for another reason is still '
          'refused', () async {
        h.settleErrors.addAll([refused, refused]);
        await at(_monday, () async {
          final card = await h.card();
          await expectLater(
            h.service.answer(card, h.allIds),
            throwsA(refused),
          );
        });
        expect(h.settles, hasLength(2));
      });
    });

    test('any other refusal while waiting is thrown and nothing is marked '
        'settled', () async {
      h.settleErrors.add(
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      );

      await at(_monday, () async {
        final card = await h.card();
        await expectLater(
          h.service.answer(card, h.allIds),
          throwsA(isA<FirebaseException>()),
        );
        expect(await h.card(), isA<WeekReviewCard>());
      });
    });
  });

  group('reads', () {
    test('a first check costs one week read and one cook-event read', () async {
      await at(_monday, () async {
        await h.card();
      });

      expect(h.weekReads, 1);
      expect(h.eventReads, hasLength(1));
    });

    test('after an answer, a hide or a missing week no check reads anything '
        'more', () async {
      await at(_monday, () async {
        await h.service.hide(await h.card());
        final calls = h.repoCalls;
        for (var i = 0; i < 3; i++) {
          await h.service.check(sundayDinnerCooked: false);
        }
        expect(h.repoCalls, calls);
      });
    });

    test(
      'a week with no document is marked done and costs one read once',
      () async {
        h.serverWeek = null;

        await at(_thursday, () async {
          for (var i = 0; i < 3; i++) {
            expect(
              await h.service.check(sundayDinnerCooked: false),
              isA<WeekReviewNone>(),
            );
          }
        });

        expect(h.weekReads, 1);
        expect(h.eventReads, isEmpty);
        expect(h.settles, isEmpty);
      },
    );

    test('a week that cannot be read shows nothing and takes nothing, and '
        'is asked again next time', () async {
      h.readWeekThrows = StateError('offline');

      await at(_thursday, () async {
        expect(
          await h.service.check(sundayDinnerCooked: false),
          isA<WeekReviewNone>(),
        );
        h.readWeekThrows = null;
        expect(
          await h.service.check(sundayDinnerCooked: false),
          isA<WeekReviewBand>(),
        );
      });

      expect(h.weekReads, 2);
      expect(h.settles, hasLength(1));
    });

    test('signed out: nothing is read', () async {
      h.uid = null;

      await at(_monday, () async {
        expect(
          await h.service.check(sundayDinnerCooked: false),
          isA<WeekReviewNone>(),
        );
      });

      expect(h.repoCalls, 0);
    });
  });

  group('Ångra', () {
    test(
      'puts back exactly what the settling took and deletes its events',
      () async {
        await at(_monday, () async {
          await h.service.answer(await h.card(), h.allIds);
        });
        final settled = h.settles.single;

        await at(_monday, () async {
          h.serverWeek = _week(review: _review(_monday), revId: 'rev2');
          await h.service.undo();
        });

        final call = h.undos.single;
        final takes = call.get<List<WeekReviewPantryTake>>(#takes);
        expect(takes.single.itemId, 'flour');
        expect(takes.single.amount, h.takesOf(settled).single.amount);
        expect(
          call.get<List<String>>(#eventIds),
          h.cooksOf(settled).map((c) => c.eventId).toList(),
        );
        expect(call.get<WeekReviewTarget>(#week).storedRevId, 'rev2');
        expect(call.get<WeekReviewTarget>(#week).weekKey, _weekKey);
      },
    );

    test('after Ångra the undo record is gone, the week does not come back '
        'as a card and offers no second Ångra', () async {
      await at(_monday, () async {
        await h.service.answer(await h.card(), h.allIds);
        h.serverWeek = _week(review: _review(_monday), revId: 'rev2');
        await h.service.undo();

        final next = await h.service.check(sundayDinnerCooked: false);

        expect(next, isA<WeekReviewNone>());
        await h.service.undo();
      });

      expect(h.undos, hasLength(1));
    });

    test(
      'the silent path\'s Ångra deletes no events and lowers nothing',
      () async {
        await at(_thursday, () async {
          await h.service.check(sundayDinnerCooked: false);
          h.serverWeek = _week(
            review: _review(_thursday, auto: true),
            revId: 'rev2',
          );
          await h.service.undo();
        });

        final call = h.undos.single;
        expect(call.get<List<String>>(#eventIds), isEmpty);
        expect(call.get<List<WeekReviewUnbump>>(#unbumps), isEmpty);
        expect(
          call.get<List<WeekReviewPantryTake>>(#takes).single.amount,
          closeTo(5, 1e-9),
        );
      },
    );

    test('is relative: it hands back the amounts taken, never a pantry '
        'snapshot', () async {
      await at(_thursday, () async {
        await h.service.check(sundayDinnerCooked: false);
        h.pantry = [_flour(100)];
        h.serverWeek = _week(
          review: _review(_thursday, auto: true),
          revId: 'rev2',
        );
        await h.service.undo();
      });

      expect(
        h.undos.single.get<List<WeekReviewPantryTake>>(#takes).single.amount,
        closeTo(5, 1e-9),
      );
    });

    test('with no record on this phone there is nothing to undo', () async {
      await at(_monday, () async {
        await h.service.undo();
      });

      expect(h.undos, isEmpty);
      expect(h.weekReads, 0);
    });

    test('after three days the record has expired and Ångra is gone', () async {
      await at(_thursday, () async {
        await h.service.check(sundayDinnerCooked: false);
      });

      await at(_thursday.add(const Duration(days: 3)), () async {
        await h.service.undo();
      });

      expect(h.undos, isEmpty);
    });

    test('closing the band takes Ångra with it', () async {
      await at(_thursday, () async {
        final band = await h.service.check(sundayDinnerCooked: false);
        await h.service.closeBand(band as WeekReviewBand);

        final next = await h.service.check(sundayDinnerCooked: false);
        expect(next, isA<WeekReviewNone>());
        await h.service.undo();
      });

      expect(h.undos, isEmpty);
    });
  });

  group('what the band may say about the groceries (BUT-2723)', () {
    Future<WeekReviewBand> bandNow() async =>
        await h.service.check(sundayDinnerCooked: false) as WeekReviewBand;

    test('every dinner unticked: nothing was taken, and Ångra stays', () async {
      await at(_monday, () async {
        final card = await h.card();
        await h.service.answer(card, const {});

        final band = await bandNow();
        expect(h.takesOf(h.settles.single), isEmpty);
        expect(band.groceriesTaken, isFalse);
        expect(band.canUndo, isTrue);
      });
    });

    test('a ticked dinner that took from the pantry', () async {
      await at(_monday, () async {
        await h.service.answer(await h.card(), h.allIds);
        expect((await bandNow()).groceriesTaken, isTrue);
      });
    });

    test('a ticked dinner with none of its groceries at home', () async {
      h.pantry = [];
      await at(_monday, () async {
        await h.service.answer(await h.card(), h.allIds);
        expect((await bandNow()).groceriesTaken, isFalse);
      });
    });

    test('the silent settling, at once and on the next check', () async {
      for (final (pantry, taken) in [
        ([_flour(10)], true),
        (<PantryItem>[], false),
      ]) {
        SharedPreferences.setMockInitialValues({});
        final h = _Harness()..pantry = pantry;
        addTearDown(h.service.dispose);
        await at(_thursday, () async {
          for (var i = 0; i < 2; i++) {
            final band = await h.service.check(sundayDinnerCooked: false);
            expect((band as WeekReviewBand).groceriesTaken, taken);
          }
        });
      }
    });

    test('another phone claims nothing, also from its own memory', () async {
      final reviewAt = _monday.subtract(const Duration(hours: 14));
      for (final (auto, cooked) in [
        (false, <String>{}),
        (false, {'e1'}),
        (true, <String>{}),
      ]) {
        SharedPreferences.setMockInitialValues({});
        final h = _Harness()
          ..serverWeek = _week(
            review: _review(reviewAt, auto: auto),
            cooked: cooked,
          );
        addTearDown(h.service.dispose);
        await at(_monday, () async {
          for (var i = 0; i < 2; i++) {
            final band =
                await h.service.check(sundayDinnerCooked: false)
                    as WeekReviewBand;
            expect(band.groceriesTaken, isFalse, reason: '$auto $cooked');
            expect(band.canUndo, isFalse);
          }
          expect(h.weekReads, 1);
        });
      }
    });
  });

  group('another member settled the week (K10)', () {
    test('the band shows without Ångra while the review is under three days '
        'old, from one read, and again from none', () async {
      h.serverWeek = _week(
        review: _review(_monday.subtract(const Duration(hours: 14))),
      );

      await at(_monday, () async {
        final first = await h.service.check(sundayDinnerCooked: false);
        final reads = h.weekReads;
        final second = await h.service.check(sundayDinnerCooked: false);

        expect(first, isA<WeekReviewBand>());
        expect((first as WeekReviewBand).canUndo, isFalse);
        expect(second, isA<WeekReviewBand>());
        expect((second as WeekReviewBand).canUndo, isFalse);
        expect(second.weekKey, _weekKey);
        expect(h.weekReads, reads);
      });
      expect(h.settles, isEmpty);
      expect(h.eventReads, isEmpty);
      expect(h.undos, isEmpty);
    });

    test('the band lasts until three days after review.at, not after the '
        'first sight of it', () async {
      final reviewAt = DateTime(2026, 12, 21, 8);
      h.serverWeek = _week(review: _review(reviewAt));

      await at(_monday, () async {
        await h.service.check(sundayDinnerCooked: false);
      });

      await at(reviewAt.add(const Duration(days: 3, minutes: -1)), () async {
        expect(
          await h.service.check(sundayDinnerCooked: false),
          isA<WeekReviewBand>(),
        );
      });
      await at(reviewAt.add(const Duration(days: 3)), () async {
        expect(
          await h.service.check(sundayDinnerCooked: false),
          isA<WeekReviewNone>(),
        );
      });
    });

    test('a review older than three days shows no band', () async {
      h.serverWeek = _week(
        review: _review(_monday.subtract(const Duration(days: 4))),
      );

      await at(_monday, () async {
        expect(
          await h.service.check(sundayDinnerCooked: false),
          isA<WeekReviewNone>(),
        );
      });
    });

    test('an undone review shows no band and no card', () async {
      h.serverWeek = _week(review: _review(_monday, undone: true));

      await at(_monday, () async {
        expect(
          await h.service.check(sundayDinnerCooked: false),
          isA<WeekReviewNone>(),
        );
      });
      expect(h.settles, isEmpty);
    });

    test('a week with a review is never settled again from this phone, '
        'card or silent', () async {
      h.serverWeek = _week(
        review: _review(_monday.subtract(const Duration(days: 5))),
      );

      await at(_thursday, () async {
        await h.service.check(sundayDinnerCooked: false);
      });

      expect(h.settles, isEmpty);
    });
  });

  group('a settling the server refused late (K10)', () {
    void Function(Object) lateRefusal(_Call c) =>
        c.get<void Function(Object)>(#onLateRefusal);

    test('clears Ångra and the done mark, emits the week and shows the card '
        'again with refusedBefore', () async {
      await at(_monday, () async {
        await h.service.answer(await h.card(), h.allIds);
        final emitted = h.service.lateRefusals.first;

        lateRefusal(h.settles.single)(StateError('denied'));
        expect(await emitted, _weekKey);
        await pumpEventQueue();

        h.serverWeek = _week();
        final again = await h.service.check(sundayDinnerCooked: false);
        expect(again, isA<WeekReviewCard>());
        expect((again as WeekReviewCard).refusedBefore, isTrue);
        await h.service.undo();
      });

      expect(h.undos, isEmpty);
    });

    test(
      'the refused card is answered afresh and then settles again once',
      () async {
        await at(_monday, () async {
          await h.service.answer(await h.card(), h.allIds);
          lateRefusal(h.settles.single)(StateError('denied'));
          await pumpEventQueue();

          h.serverWeek = _week();
          final again = await h.card();
          await h.service.answer(again, h.allIds);
        });

        expect(h.settles, hasLength(2));
      },
    );

    test('the cross on the reopened card hides it: the refused flag is '
        'cleared', () async {
      await at(_monday, () async {
        await h.service.answer(await h.card(), h.allIds);
        lateRefusal(h.settles.single)(StateError('denied'));
        await pumpEventQueue();

        h.serverWeek = _week();
        await h.service.hide(await h.card());

        expect(
          await h.service.check(sundayDinnerCooked: false),
          isA<WeekReviewNone>(),
        );
      });
    });

    test('on the silent path it reopens as the silent path (a card is only '
        'for Sunday to Wednesday)', () async {
      await at(_thursday, () async {
        await h.service.check(sundayDinnerCooked: false);
        lateRefusal(h.settles.single)(StateError('denied'));
        await pumpEventQueue();

        h.serverWeek = _week();
        final again = await h.service.check(sundayDinnerCooked: false);
        expect(again, isA<WeekReviewBand>());
      });

      expect(h.settles, hasLength(2));
    });
  });

  group('guards', () {
    test('answering the same card twice settles once (a double tap must not '
        'take the pantry twice)', () async {
      await at(_monday, () async {
        final card = await h.card();
        await h.service.answer(card, h.allIds);
        await h.service.answer(card, h.allIds);
      });

      expect(h.settles, hasLength(1));
    });

    test('two overlapping answers to one card settle once', () async {
      await at(_monday, () async {
        final card = await h.card();
        await Future.wait([
          h.service.answer(card, h.allIds),
          h.service.answer(card, h.allIds),
        ]);
      });

      expect(h.settles, hasLength(1));
    });

    test(
      'a not-found refusal with no own recipe bumped is not retried',
      () async {
        h.settleErrors.add(
          FirebaseException(plugin: 'cloud_firestore', code: 'not-found'),
        );

        await at(_monday, () async {
          await expectLater(
            h.service.answer(await h.card(), {'e2'}),
            throwsA(isA<FirebaseException>()),
          );
        });
        expect(h.settles, hasLength(1));
      },
    );

    test('flag off: check returns none without any repository call', () async {
      h.enabled = false;

      await at(_thursday, () async {
        expect(h.service.isEnabled, isFalse);
        expect(
          await h.service.check(sundayDinnerCooked: false),
          isA<WeekReviewNone>(),
        );
      });

      expect(h.repoCalls, 0);
    });
  });

  group('"Lagat idag" on the household\'s week', () {
    // Wednesday 2026-12-16 18:00, inside W51.
    final wednesday = DateTime(2026, 12, 16, 18);

    WeeklyMenuPlan household({Set<String> cooked = const {}}) => _week(
      householdId: 'hh1',
      cooked: cooked,
      revId: 'rev7',
      entries: [
        _entry('mon', DayOfWeek.mon, 'r1'),
        _entry('wed', DayOfWeek.wed, 'r1'),
        _entry('fri', DayOfWeek.fri, 'r1'),
        _entry('tue', DayOfWeek.tue, 'r9'),
      ],
    );

    test('marks today\'s dish of the recipe, on the household week built on '
        'the stored revision', () async {
      h.householdId = 'hh1';
      h.serverWeek = household();

      final ref = await at(wednesday, () => h.service.markCooked('r1'));

      expect(ref!.entryId, 'wed');
      expect(ref.householdId, 'hh1');
      expect(ref.weekKey, _weekKey);
      final call = h.marks.single;
      expect(call.get<String>(#entryId), 'wed');
      expect(call.get<bool>(#cooked), isTrue);
      expect(call.get<WeekReviewTarget>(#week).storedRevId, 'rev7');
      expect(call.get<WeekReviewTarget>(#week).householdId, 'hh1');
    });

    test('when today\'s dish is already marked, the latest EARLIER unmarked '
        'day is taken, never a later one', () async {
      h.householdId = 'hh1';
      h.serverWeek = household(cooked: {'wed'});

      final ref = await at(wednesday, () => h.service.markCooked('r1'));

      expect(ref!.entryId, 'mon');
    });

    test('with only a future dish of the recipe nothing is marked', () async {
      h.householdId = 'hh1';
      h.serverWeek = household(cooked: {'mon', 'wed'});

      final ref = await at(wednesday, () => h.service.markCooked('r1'));

      expect(ref, isNull);
      expect(h.marks, isEmpty);
    });

    test('a recipe that is not in the week is not marked', () async {
      h.householdId = 'hh1';
      h.serverWeek = household();

      expect(await at(wednesday, () => h.service.markCooked('nope')), isNull);
      expect(h.marks, isEmpty);
    });

    test(
      'a person\'s own week is never marked: no household, no read',
      () async {
        h.householdId = null;

        expect(await at(wednesday, () => h.service.markCooked('r1')), isNull);
        expect(h.repoCalls, 0);
      },
    );

    test('flag off: nothing is read or marked', () async {
      h.householdId = 'hh1';
      h.enabled = false;

      expect(await at(wednesday, () => h.service.markCooked('r1')), isNull);
      expect(h.repoCalls, 0);
    });

    test('a failed read or write is swallowed: the cook is recorded either '
        'way', () async {
      h.householdId = 'hh1';
      h.readWeekThrows = StateError('offline');

      expect(await at(wednesday, () => h.service.markCooked('r1')), isNull);
    });

    test(
      'Ångra takes the mark off again, built on the current revision',
      () async {
        h.householdId = 'hh1';
        h.serverWeek = household();
        final ref = await at(wednesday, () => h.service.markCooked('r1'));
        h.serverWeek = household(cooked: {'wed'});
        h.marks.clear();

        await at(wednesday, () => h.service.unmarkCooked(ref!));

        final call = h.marks.single;
        expect(call.get<String>(#entryId), 'wed');
        expect(call.get<bool>(#cooked), isFalse);
        expect(call.get<WeekReviewTarget>(#week).storedRevId, 'rev7');
      },
    );

    test('Ångra of a mark that is no longer there writes nothing', () async {
      h.serverWeek = household();

      await h.service.unmarkCooked(
        const WeekCookedMarkRef('hh1', _weekKey, 'wed'),
      );

      expect(h.marks, isEmpty);
    });
  });

  group('household weeks', () {
    test('the week, the settling and Ångra go to the household week and the '
        'pantry household, each by its own id', () async {
      h.householdId = 'hh1';
      h.pantryHouseholdId = 'hp2';
      h.serverWeek = _week(householdId: 'hh1');

      await at(_thursday, () async {
        await h.service.check(sundayDinnerCooked: false);
        h.serverWeek = _week(
          householdId: 'hh1',
          review: _review(_thursday, auto: true),
          revId: 'rev2',
        );
        await h.service.undo();
      });

      final read = h.weekReadArgs.first;
      expect(read.get<String?>(#householdId), 'hh1');
      expect(read.get<String>(#ownerId), 'hh1');

      final settled = h.settles.single;
      final settledWeek = settled.get<WeekReviewTarget>(#week);
      expect(settledWeek.householdId, 'hh1');
      expect(settledWeek.ownerId, 'hh1');
      expect(settled.get<String?>(#pantryHouseholdId), 'hp2');

      final undone = h.undos.single;
      final undoneWeek = undone.get<WeekReviewTarget>(#week);
      expect(undoneWeek.householdId, 'hh1');
      expect(undoneWeek.ownerId, 'hh1');
      expect(undone.get<String?>(#pantryHouseholdId), 'hp2');
    });
  });
}
