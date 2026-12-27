/// Hushållet del 6b: wished dishes in the household week's suggestion. The
/// wishes are read once, through the service (so its 28-day limit holds),
/// ordered most hearts then oldest, checked against the whole household by
/// the shared pool's strict check, and put on the free middag places after
/// the fixed days, each in place of a generated dish.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/household_dish_wish_repository.dart';
import 'package:butlery/repositories/interfaces/household_recipe_index_repository.dart';
import 'package:butlery/services/family/household_dish_wish_service.dart';
import 'package:butlery/services/family/household_recipe_pool_service.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/viewmodels/menu/menu_generator/dish_wish_placement.dart';
import 'package:butlery/viewmodels/menu/menu_generator/shared_household_pool.dart';

import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../infrastructure/factories/recipe_factory.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../test_support/base_unit_test.dart';

class _MockRepo extends Mock implements HouseholdDishWishRepository {}

const _hid = 'h1';
const _me = 'alice';
final _now = DateTime(2026, 12, 29, 12);

const _prefs = UserAllergenPreferences(
  trackedAllergens: {'gluten'},
  trackedDietary: {},
);

/// Monday to Friday get a middag, counted from Monday.
const _scope = MenuWeekScope(dinnerDays: {1, 2, 3, 4, 5}, fromWeekday: 1);

/// A recipe owned by [owner] whose tagging is current and complete, gluten
/// [gluten] and with [tags].
Recipe _recipe(
  String id, {
  String owner = _me,
  TriState gluten = TriState.free,
  Set<String> tags = const {},
}) {
  final base = RecipeFactory.build(
    id: id,
    title: id,
    mealType: 'Middag',
    createdBy: owner,
  );
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: tags,
        allergenStatus: {'gluten': gluten},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
    ),
    type: base.type,
  );
}

HouseholdDishWish _wish(
  String recipeId, {
  String owner = _me,
  List<String> votes = const ['bob'],
  List<String> kids = const [],
  int ageDays = 1,
  String? proposedBy = 'bob',
}) => HouseholdDishWish(
  id: HouseholdDishWish.idFor(owner, recipeId),
  recipeId: recipeId,
  recipeOwnerId: owner,
  recipeTitle: recipeId,
  proposedBy: proposedBy,
  votedInBy: votes,
  forProfileIds: kids,
  createdAt: _now.subtract(Duration(days: ageDays)),
);

List<String> _ids(List<Recipe>? recipes) =>
    (recipes ?? const []).map((r) => r.id).toList();

void main() {
  late _MockRepo repo;
  late HouseholdDishWishService service;
  late Map<String, Recipe> readable;
  late List<DayPin> pins;
  late String? household;
  late List<String> handedOut;
  late bool canHandOut;
  late List<Recipe> marked;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(<String>[]);
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    repo = _MockRepo();
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: _me);
    service = HouseholdDishWishService(repository: repo);
    readable = {};
    pins = const [];
    household = _hid;
    handedOut = [];
    canHandOut = true;
    marked = [];
    when(
      () => repo.dishesInSavedWeeksFrom(any(), any()),
    ).thenAnswer((_) async => const []);
    when(() => repo.deleteWishes(any(), any())).thenAnswer((_) async {});
  });

  void stored(List<HouseholdDishWish> wishes) =>
      when(() => repo.list(_hid)).thenAnswer((_) async => wishes);

  DishWishPlacement placement({
    List<Recipe> shared = const [],
    WeekWish? weekWish,
  }) => DishWishPlacement(
    weekWish: weekWish == null ? null : () async => weekWish,
    householdIdFor: () async => household,
    wishes: service,
    sharedPool: () async => shared,
    readRecipe: (owner, id) async {
      if (id == 'denied') throw Exception('permission-denied');
      return readable[id];
    },
    householdPrefs: () async => _prefs,
    handOut: canHandOut ? (owner, id) => handedOut.add('$owner/$id') : null,
    dayPins: () async => pins,
    currentUserId: _me,
    ownMarks: () => marked,
    now: () => _now,
  );

  Future<DishWishPlaced> place(
    Map<String, List<Recipe>> generated, {
    MenuWeekScope? scope = _scope,
    List<Recipe> shared = const [],
  }) => withClock(
    Clock.fixed(_now),
    () => placement(shared: shared).place(generated, scope: scope),
  );

  final generated = {
    'middag': [_recipe('g1'), _recipe('g2'), _recipe('g3'), _recipe('g4')],
  };

  test('most hearts first, then the oldest, each in place of a generated '
      'dish so the week asks for as many dishes as before', () async {
    stored([
      _wish('newer', ageDays: 2),
      _wish('loved', votes: ['bob'], kids: ['kid1'], ageDays: 1),
      _wish('older', ageDays: 10),
    ]);
    readable.addAll({
      'newer': _recipe('newer'),
      'loved': _recipe('loved'),
      'older': _recipe('older'),
    });
    final placed = await place(generated);
    expect(_ids(placed.menu['middag']), ['loved', 'older', 'newer', 'g1']);
    expect(placed.result.count, 3);
    expect(placed.result.householdId, _hid);
  });

  test('a wished dish with nuts waits when the week is "utan nötter" '
      '(BUT-2628)', () async {
    final lexicon = await const CodeLexiconProvider().load();
    // The household's own gluten check passes both: only the wish differs.
    Recipe withNuts(String id, TriState nuts) {
      final base = _recipe(id);
      final tags = base.tagResult!;
      return base.copyWith(
        tagResult: TagResult(
          tags: tags.tags,
          allergenStatus: {...tags.allergenStatus, 'nötter': nuts},
          dietaryStatus: tags.dietaryStatus,
          coverage: 1.0,
          generatedAt: DateTime(2026),
          generatorVersion: kTagGeneratorVersion,
        ),
      );
    }

    stored([
      _wish('cashew', votes: ['a', 'b']),
      _wish('safe'),
    ]);
    readable.addAll({
      'cashew': withNuts('cashew', TriState.contains),
      'safe': withNuts('safe', TriState.free),
    });
    final nutFree = WeekWish([
      MenuConstraintParser.parse('utan nötter', lexicon),
    ]);

    Future<DishWishPlaced> run(WeekWish? wish) => withClock(
      Clock.fixed(_now),
      () => placement(weekWish: wish).place(generated, scope: _scope),
    );

    expect(
      (await run(null)).result.placed.map((w) => w.recipeId),
      ['cashew', 'safe'],
    );
    expect(
      (await run(nutFree)).result.placed.map((w) => w.recipeId),
      ['safe'],
    );
  });

  test('a wished dish that is in the other week of a wish for two is planned '
      'already (BUT-2548)', () async {
    stored([
      _wish('planned', votes: ['a', 'b']),
      _wish('open'),
    ]);
    readable.addAll({'planned': _recipe('planned'), 'open': _recipe('open')});

    final placed = await place(
      generated,
      scope: _scope.besideWeek(null, const {'planned'}),
    );
    expect(placed.result.placed.map((w) => w.recipeId), ['open']);
  });

  test('never more wishes than free middag places', () async {
    stored([_wish('w1'), _wish('w2'), _wish('w3')]);
    readable.addAll({
      'w1': _recipe('w1'),
      'w2': _recipe('w2'),
      'w3': _recipe('w3'),
    });
    final placed = await place(
      generated,
      scope: const MenuWeekScope(dinnerDays: {4, 5}, fromWeekday: 4),
    );
    expect(placed.result.count, 2);
    expect(_ids(placed.menu['middag']).take(2), ['w1', 'w2']);
  });

  test('a wish goes after the dishes the fixed days take, never on '
      'them', () async {
    pins = const [
      DayPin(
        weekdayIndex: 5,
        mealType: 'middag',
        constraint: RecipeConstraint(count: 1, requiredTags: {'tacos'}),
      ),
    ];
    stored([_wish('w1')]);
    readable['w1'] = _recipe('w1');
    final placed = await place({
      'middag': [
        _recipe('taco', tags: {'tacos'}),
        _recipe('g1'),
        _recipe('g2'),
      ],
    });
    expect(_ids(placed.menu['middag']), ['taco', 'w1', 'g1']);
  });

  test(
    'a wish that fails the household\'s allergens is skipped and stays',
    () async {
      stored([
        _wish('gluteny', votes: ['a', 'b']),
        _wish('safe'),
      ]);
      readable.addAll({
        'gluteny': _recipe('gluteny', gluten: TriState.contains),
        'safe': _recipe('safe'),
      });
      final placed = await place(generated);
      expect(_ids(placed.menu['middag']).first, 'safe');
      expect(placed.result.placed.map((w) => w.recipeId), ['safe']);
      verifyNever(() => repo.deleteWishes(any(), any()));
    },
  );

  test(
    'an unknown allergen verdict is no pass either: the strict check',
    () async {
      stored([_wish('unsure')]);
      readable['unsure'] = _recipe('unsure', gluten: TriState.unknown);
      final placed = await place(generated);
      expect(placed.result.count, 0);
      expect(_ids(placed.menu['middag']), ['g1', 'g2', 'g3', 'g4']);
    },
  );

  test('a wish whose recipe cannot be read is skipped and stays', () async {
    stored([
      _wish('gone', owner: 'bob'),
      _wish('denied', owner: 'bob'),
      _wish('other', owner: 'bob'),
    ]);
    readable['other'] = _recipe('other', owner: 'bob');
    final placed = await place(generated);
    expect(placed.result.placed.map((w) => w.recipeId), ['other']);
    verifyNever(() => repo.deleteWishes(any(), any()));
  });

  test(
    'a recipe read from the household\'s shared pool needs no read',
    () async {
      stored([_wish('pooled', owner: 'bob')]);
      final placed = await place(
        generated,
        shared: [_recipe('pooled', owner: 'bob')],
      );
      expect(placed.result.count, 1);
    },
  );

  test('a recipe that names another owner than the wish is skipped', () async {
    stored([_wish('r1', owner: 'bob')]);
    readable['r1'] = _recipe('r1', owner: 'carol');
    final placed = await place(generated);
    expect(placed.result.count, 0);
  });

  test('a wish older than 28 days is not placed', () async {
    stored([_wish('stale', ageDays: 29), _wish('fresh', ageDays: 28)]);
    readable.addAll({'stale': _recipe('stale'), 'fresh': _recipe('fresh')});
    final placed = await place(generated);
    expect(placed.result.placed.map((w) => w.recipeId), ['fresh']);
  });

  test('a wish whose dish is already in the week is left alone', () async {
    stored([_wish('there'), _wish('w1')]);
    readable.addAll({'there': _recipe('there'), 'w1': _recipe('w1')});
    final placed = await place(
      generated,
      scope: const MenuWeekScope(
        dinnerDays: {1, 2, 3, 4, 5},
        fromWeekday: 1,
        excludeRecipeIds: {'there'},
      ),
    );
    expect(placed.result.placed.map((w) => w.recipeId), ['w1']);
    verifyNever(() => repo.deleteWishes(any(), any()));
  });

  test('a wish whose dish stands in a saved household week from this week '
      'on is deleted and not placed', () async {
    stored([_wish('saved'), _wish('w1')]);
    readable.addAll({'saved': _recipe('saved'), 'w1': _recipe('w1')});
    when(
      () => repo.dishesInSavedWeeksFrom(_hid, '2026-W53'),
    ).thenAnswer(
      (_) async => [
        (
          wishId: 'alice_saved',
          weekStart: DateTime(2027, 1, 4),
          proposedBy: null,
          changedAt: null,
        ),
      ],
    );
    final placed = await place(generated);
    expect(placed.result.placed.map((w) => w.recipeId), ['w1']);
    final ids =
        verify(() => repo.deleteWishes(_hid, captureAny())).captured.single
            as Iterable<String>;
    expect(ids.toSet(), {'alice_saved'});
  });

  test('a dish the generator also drew is not put in twice', () async {
    stored([_wish('g3')]);
    readable['g3'] = _recipe('g3');
    final placed = await place(generated);
    expect(_ids(placed.menu['middag']), ['g3', 'g1', 'g2', 'g4']);
    expect(placed.result.count, 1);
  });

  test('outside a household week nothing is read', () async {
    household = null;
    final placed = await place(generated);
    expect(identical(placed.menu, generated), isTrue);
    expect(placed.result.count, 0);
    verifyNever(() => repo.list(any()));
  });

  test('a suggestion without middag reads nothing', () async {
    final placed = await place({
      'lunch': [_recipe('l1')],
    });
    expect(placed.result.count, 0);
    verifyNever(() => repo.list(any()));
  });

  test('a failed wish read leaves the suggestion as it was', () async {
    when(() => repo.list(_hid)).thenThrow(Exception('offline'));
    final placed = await place(generated);
    expect(identical(placed.menu, generated), isTrue);
    expect(placed.result.count, 0);
  });

  test('stamp gives the placed dish the wish\'s proposer and account '
      'hearts, and no other dish', () async {
    stored([
      _wish('w1', votes: ['bob', 'carol'], kids: ['kid1']),
    ]);
    readable['w1'] = _recipe('w1');
    final placed = await place(generated);
    WeeklyMenuPlanEntry entry(String recipeId) => WeeklyMenuPlanEntry(
      id: 'e-$recipeId',
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: recipeId,
      recipeTitle: recipeId,
      recipeOwnerId: _me,
    );
    final stamped = placed.result.stamp([entry('w1'), entry('g1')]);
    expect(stamped[0].proposedBy, 'bob');
    expect(stamped[0].votedInBy, ['bob', 'carol']);
    expect(stamped[1].proposedBy, isNull);
    expect(stamped[1].votedInBy, isEmpty);
  });

  group('another member\'s recipe', () {
    test('a placed one is handed out, so a saved or sent menu leaves it '
        'out; my own is not', () async {
      final pool = HouseholdRecipePoolService(
        householdIdFor: (_) async => null,
        readHousehold: (_) async => null,
        indexRepository: _NoIndex(),
      );
      stored([
        _wish('theirs', owner: 'bob', votes: ['a', 'b']),
        _wish('own'),
      ]);
      readable.addAll({
        'theirs': _recipe('theirs', owner: 'bob'),
        'own': _recipe('own'),
      });
      final placed = await withClock(
        Clock.fixed(_now),
        () => DishWishPlacement(
          householdIdFor: () async => _hid,
          wishes: service,
          sharedPool: () async => const [],
          readRecipe: (owner, id) async => readable[id],
          householdPrefs: () async => _prefs,
          handOut: pool.markHandedOut,
          dayPins: () async => const [],
          currentUserId: _me,
          now: () => _now,
        ).place(generated, scope: _scope),
      );
      expect(_ids(placed.menu['middag']).take(2), ['theirs', 'own']);

      final saved = SharedHouseholdPool.withoutShared(
        placed.menu,
        isShared: pool.handedOut,
      );
      expect(_ids(saved['middag']), ['own', 'g1', 'g2']);
    });

    test('is never placed when it cannot be handed out', () async {
      canHandOut = false;
      stored([_wish('theirs', owner: 'bob'), _wish('own')]);
      readable.addAll({
        'theirs': _recipe('theirs', owner: 'bob'),
        'own': _recipe('own'),
      });
      final placed = await place(generated);
      expect(placed.result.placed.map((w) => w.recipeId), ['own']);
    });

    test(
      'a recipe from the shared pool is marked again, by owner and id',
      () async {
        stored([_wish('pooled', owner: 'bob')]);
        await place(generated, shared: [_recipe('pooled', owner: 'bob')]);
        expect(handedOut, ['bob/pooled']);
      },
    );
  });

  test(
    'a wished dish nobody has cooked takes a new dish\'s place, a cooked one '
    'the last (BUT-2537)',
    () async {
      Recipe cooked(String id) {
        final base = _recipe(id);
        return Recipe(
          core: base.core.copyWith(lastCookedAt: DateTime(2026, 11)),
          type: base.type,
        );
      }

      final drawn = {
        'middag': [cooked('c1'), _recipe('new'), cooked('c2'), cooked('c3')],
      };
      stored([_wish('w1')]);
      readable['w1'] = _recipe('w1');
      expect(_ids((await place(drawn)).menu['middag']), [
        'w1',
        'c1',
        'c2',
        'c3',
      ]);

      readable['w1'] = cooked('w1');
      expect(_ids((await place(drawn)).menu['middag']), [
        'w1',
        'c1',
        'new',
        'c2',
      ]);
    },
  );

  group('own marked recipes (BUT-2541)', () {
    test('are placed without a household, oldest first, without a '
        'read', () async {
      household = null;
      marked = [_marked('b', ageDays: 2), _marked('a', ageDays: 9)];
      final placed = await place(generated);
      expect(_ids(placed.menu['middag']), ['a', 'b', 'g1', 'g2']);
      expect(placed.result.placedMarks.map((m) => m.recipeId), ['a', 'b']);
      expect(placed.result.count, 2);
      verifyZeroInteractions(repo);
    });

    test('count as one heart beside the wishes', () async {
      marked = [_marked('mine', ageDays: 5)];
      stored([
        _wish('loved', votes: ['a', 'b']),
        _wish('older', ageDays: 9),
        _wish('newer', ageDays: 2),
      ]);
      readable.addAll({
        for (final id in ['loved', 'older', 'newer']) id: _recipe(id),
      });
      final placed = await place(generated);
      expect(_ids(placed.menu['middag']), ['loved', 'older', 'mine', 'newer']);
    });

    test(
      'a dish both marked and wished for is one dish, as the wish',
      () async {
        marked = [_marked('both')];
        stored([_wish('both')]);
        readable['both'] = _recipe('both');
        final placed = await place(generated);
        expect(placed.result.count, 1);
        expect(placed.result.placed.single.recipeId, 'both');
      },
    );

    test('a mark older than 28 days, or already in the week, is left '
        'out', () async {
      household = null;
      marked = [_marked('old', ageDays: 29), _marked('there')];
      final placed = await place(
        generated,
        scope: const MenuWeekScope(
          dinnerDays: {1, 2, 3, 4, 5},
          fromWeekday: 1,
          excludeRecipeIds: {'there'},
        ),
      );
      expect(identical(placed.menu, generated), isTrue);
      expect(placed.result.waitingTitles, isEmpty);
    });

    test('more than fit: the right number come and the rest wait', () async {
      household = null;
      marked = [
        for (var i = 1; i <= 4; i++) _marked('m$i', ageDays: 10 - i),
      ];
      final placed = await place(
        generated,
        scope: const MenuWeekScope(dinnerDays: {4, 5}, fromWeekday: 4),
      );
      expect(placed.result.placedMarks.map((m) => m.recipeId), ['m1', 'm2']);
      expect(placed.result.waitingTitles, ['m3', 'm4']);
      expect(placed.menu['middag'], hasLength(4));
    });

    test('one the week cannot have is told apart from one that could not be '
        'checked, and neither is placed', () async {
      household = null;
      marked = [
        _marked('wheat', gluten: TriState.contains),
        _marked('unsure', gluten: TriState.unknown),
      ];
      final placed = await place(generated);
      expect(identical(placed.menu, generated), isTrue);
      expect(placed.result.unsuitedTitles, ['wheat']);
      expect(placed.result.uncheckedTitles, ['unsure']);
      expect(placed.result.waitingTitles, isEmpty);
    });
  });
}

Recipe _marked(
  String id, {
  int ageDays = 1,
  TriState gluten = TriState.free,
}) => _recipe(id, gluten: gluten).copyWith(
  nextWeekAt: _now.subtract(Duration(days: ageDays)),
);

class _NoIndex extends Fake implements HouseholdRecipeIndexRepository {}
