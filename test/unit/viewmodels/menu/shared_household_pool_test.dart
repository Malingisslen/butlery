/// BUT-2561 del 3b: other adults' shared recipes join the household week's
/// suggestion pool only when the index row proves them safe. The own pool lets
/// an UNKNOWN verdict through under `includeUnknownInMenu`; a shared row never
/// does, because its owner is not the one who can see and fix it.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/family/household_recipe_pool_service.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/viewmodels/menu/menu_generator.dart';
import 'package:butlery/viewmodels/menu/menu_generator/shared_household_pool.dart';
import 'package:butlery/viewmodels/menu/menu_generator/strict_safe_pool.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/own_preferences_stub.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/mocks/service_mocks.dart';
import '../../../infrastructure/helpers/correction_reader.dart';

const _prefs = UserAllergenPreferences(
  trackedAllergens: {'gluten'},
  trackedDietary: {'vegetarisk'},
);

/// A shared-row look-alike: current tagging, full coverage, everything the
/// household tracks FREE, unless the arguments say otherwise.
Recipe _dish(
  String id, {
  TriState gluten = TriState.free,
  TriState diet = TriState.free,
  double coverage = 1.0,
  bool tagged = true,
  String? generatorVersion,
  List<EmbeddedPart>? parts,
  TagOverrides? overrides,
}) {
  final base = RecipeFactory.build(id: id, title: id, mealType: 'Middag');
  final core = base.core.copyWith(
    embeddedParts: parts,
    tagOverrides: overrides,
  );
  return Recipe(
    core: tagged
        ? core.copyWith(
            tagResult: TagResult(
              tags: const {},
              allergenStatus: {'gluten': gluten},
              dietaryStatus: {'vegetarisk': diet},
              coverage: coverage,
              generatedAt: DateTime(2026),
              generatorVersion: generatorVersion ?? kTagGeneratorVersion,
            ),
          )
        : core.copyWith(tagResult: null),
    type: base.type,
  );
}

List<String> _admit(
  List<Recipe> shared, {
  UserAllergenPreferences prefs = _prefs,
  Set<String> ownIds = const {},
}) => SharedHouseholdPool.admit(
  shared,
  prefs,
  ownIds: ownIds,
).map((r) => r.id).toList();

class _FakePoolService extends Fake implements HouseholdRecipePoolService {
  _FakePoolService(this.recipes);
  final List<Recipe> recipes;
  final calls = <String>[];

  @override
  Future<List<Recipe>> sharedRecipesFor(String userId) async {
    calls.add(userId);
    return recipes;
  }
}

class _FakeHousehold extends Fake implements HouseholdService {
  @override
  Future<bool?> checkHousehold() async => untold ? null : hasHousehold;

  _FakeHousehold({this.inHousehold = true, this.untold = false});
  final bool inHousehold;
  final bool untold;

  @override
  bool get hasHousehold => inHousehold;

  @override
  Future<HouseholdAllergenAggregate> aggregateAllergenPreferences() async =>
      HouseholdAllergenAggregate.complete(_prefs);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('admit', () {
    test("a sharer's free from waits for the reader's own yes", () {
      final dish = _dish(
        'corrected',
        gluten: TriState.contains,
        overrides: const TagOverrides(
          allergenOverrides: {'gluten': TriState.free},
        ),
      ).correctedBy('anna');
      final reader = readRecipesAs('me');

      expect(_admit([dish]), isEmpty);
      reader.confirm(dish, 'gluten');
      expect(_admit([dish]), ['corrected']);
    });

    test('a current, complete row free of everything tracked is admitted', () {
      expect(_admit([_dish('ok')]), ['ok']);
    });

    test('UNKNOWN gluten is refused even though the own pool would let it '
        'through', () {
      expect(_prefs.includeUnknownInMenu, isTrue, reason: 'premise');
      expect(_admit([_dish('u', gluten: TriState.unknown)]), isEmpty);
    });

    test('CONTAINS gluten is refused', () {
      expect(_admit([_dish('c', gluten: TriState.contains)]), isEmpty);
    });

    test('UNKNOWN diet is refused, CONTAINS diet is refused', () {
      expect(_admit([_dish('u', diet: TriState.unknown)]), isEmpty);
      expect(_admit([_dish('c', diet: TriState.contains)]), isEmpty);
    });

    test('coverage under 1.0 is refused', () {
      expect(_admit([_dish('p', coverage: 0.9)]), isEmpty);
    });

    test('a row with no tagResult is refused', () {
      expect(_admit([_dish('n', tagged: false)]), isEmpty);
    });

    test('tagging from an older generator is refused', () {
      expect(_admit([_dish('old', generatorVersion: '1.0.0')]), isEmpty);
    });

    test('a baked-in part that is missing is refused, ready parts pass', () {
      final ready = EmbeddedPart.fromRaw({'status': 'ready'});
      final missing = EmbeddedPart.fromRaw({'status': 'missing'});
      expect(
        _admit([
          _dish('m', parts: [ready, missing]),
        ]),
        isEmpty,
      );
      expect(
        _admit([
          _dish('r', parts: [ready]),
        ]),
        ['r'],
      );
    });

    test('when the household tracks nothing, current+complete is admitted '
        'and stale or incomplete is still refused', () {
      const none = UserAllergenPreferences.none;
      expect(
        _admit([
          _dish('ok', gluten: TriState.unknown),
          _dish('stale', generatorVersion: '1.0.0'),
          _dish('partial', coverage: 0.5),
          _dish('untagged', tagged: false),
        ], prefs: none),
        ['ok'],
      );
    });

    test('an id the person already has comes from their own copy, and a '
        'repeated shared id comes once', () {
      expect(
        _admit([_dish('mine'), _dish('a'), _dish('a')], ownIds: {'mine'}),
        ['a'],
      );
    });

    test('a manual override making gluten CONTAINS beats a FREE row', () {
      final overridden = _dish(
        'o',
        overrides: const TagOverrides(
          allergenOverrides: {'gluten': TriState.contains},
        ),
      );
      expect(_admit([overridden]), isEmpty);
    });
  });

  group('merge and MenuGenerator', () {
    late MockUserService users;

    setUp(() async {
      await TestServiceLocator.initialize();
      production.ServiceLocator.initialize(DIContainer());
      users = MockUserService();
      stubOwnPreferences(users, _prefs);
      TestServiceLocator.registerSingleton<HouseholdService>(_FakeHousehold());
    });

    void stubProfile({bool householdFilter = true, bool minor = false}) {
      stubOwnPreferences(
        users,
        _prefs,
        useHouseholdAllergens: householdFilter,
      );
      final base = users.currentUserProfile!;
      when(
        () => users.currentUserProfile,
      ).thenReturn(base.copyWith(isMinor: minor));
    }

    Future<void> expectOwnUnchanged(_FakePoolService service) async {
      final own = [_dish('own-1')];
      final merged = await SharedHouseholdPool.merge(
        own,
        _prefs,
        users,
        presentScoped: false,
      );
      expect(merged, same(own));
      expect(service.calls, isEmpty);
    }

    test(
      'household filter off: own pool unchanged, service never asked',
      () async {
        final service = _FakePoolService([_dish('anna-1')]);
        TestServiceLocator.registerSingleton<HouseholdRecipePoolService>(
          service,
        );
        stubProfile(householdFilter: false);
        await expectOwnUnchanged(service);
      },
    );

    test(
      'not an adult account: own pool unchanged, service never asked',
      () async {
        final service = _FakePoolService([_dish('anna-1')]);
        TestServiceLocator.registerSingleton<HouseholdRecipePoolService>(
          service,
        );
        stubProfile(minor: true);
        await expectOwnUnchanged(service);
      },
    );

    test('no HouseholdService registered: own pool unchanged', () async {
      TestServiceLocator.unregister<HouseholdService>();
      final service = _FakePoolService([_dish('anna-1')]);
      TestServiceLocator.registerSingleton<HouseholdRecipePoolService>(service);
      await expectOwnUnchanged(service);
    });

    test('hasHousehold false: own pool unchanged', () async {
      TestServiceLocator.unregister<HouseholdService>();
      TestServiceLocator.registerSingleton<HouseholdService>(
        _FakeHousehold(inHousehold: false),
      );
      final service = _FakePoolService([_dish('anna-1')]);
      TestServiceLocator.registerSingleton<HouseholdRecipePoolService>(service);
      await expectOwnUnchanged(service);
    });

    test('a household that cannot be told apart from none: own pool '
        'unchanged, service never asked', () async {
      TestServiceLocator.unregister<HouseholdService>();
      TestServiceLocator.registerSingleton<HouseholdService>(
        _FakeHousehold(untold: true),
      );
      final service = _FakePoolService([_dish('anna-1')]);
      TestServiceLocator.registerSingleton<HouseholdRecipePoolService>(service);
      await expectOwnUnchanged(service);
    });

    tearDown(() => TestServiceLocator.reset());

    test('own comes first, then the admitted shared recipes', () async {
      final service = _FakePoolService([
        _dish('bad', gluten: TriState.contains),
        _dish('anna-1'),
        _dish('own-1'),
      ]);
      TestServiceLocator.registerSingleton<HouseholdRecipePoolService>(service);

      final merged = await SharedHouseholdPool.merge(
        [_dish('own-1'), _dish('own-2')],
        _prefs,
        users,
        presentScoped: false,
      );

      expect(merged.map((r) => r.id), ['own-1', 'own-2', 'anna-1']);
      expect(service.calls, ['u1']);
    });

    test(
      'with no service registered the own pool is returned unchanged',
      () async {
        final own = [_dish('own-1')];
        final merged = await SharedHouseholdPool.merge(
          own,
          _prefs,
          users,
          presentScoped: false,
        );
        expect(merged, same(own));
      },
    );

    test('with no signed-in profile the service is not asked', () async {
      final service = _FakePoolService([_dish('anna-1')]);
      TestServiceLocator.registerSingleton<HouseholdRecipePoolService>(service);
      when(() => users.currentUserProfile).thenReturn(null);
      final own = [_dish('own-1')];

      final merged = await SharedHouseholdPool.merge(
        own,
        _prefs,
        users,
        presentScoped: false,
      );

      expect(merged, same(own));
      expect(service.calls, isEmpty);
    });

    test('a per-meal narrowed pool is judged against the whole household, '
        'not the narrowed prefs', () async {
      TestServiceLocator.registerSingleton<HouseholdRecipePoolService>(
        _FakePoolService([_dish('gluteny', gluten: TriState.contains)]),
      );

      final merged = await SharedHouseholdPool.merge(
        const [],
        UserAllergenPreferences.none,
        users,
        presentScoped: true,
      );

      expect(merged, isEmpty);
    });

    Future<MenuGenerator> generator(Recipe own, {required bool shared}) async {
      final recipes = MockUnifiedRecipeService()
        ..setRecipeState(isInitialized: true, recipes: [own]);
      return MenuGenerator(
        menuService: MockMenuService(),
        recipeService: recipes,
        userService: users,
        filterByAllergens: true,
        filterByDietary: true,
      )..includeHouseholdShared = shared;
    }

    test('includeHouseholdShared adds the admitted shared recipe to the '
        'pool', () async {
      final service = _FakePoolService([
        _dish('anna-1'),
        _dish('anna-bad', gluten: TriState.contains),
      ]);
      TestServiceLocator.registerSingleton<HouseholdRecipePoolService>(service);
      final g = await generator(_dish('own-1'), shared: true);

      final pool = await g.getAvailableRecipesAsync();

      expect(pool.map((r) => r.id), ['own-1', 'anna-1']);
    });

    test('by default the shared service is not even called', () async {
      final service = _FakePoolService([_dish('anna-1')]);
      TestServiceLocator.registerSingleton<HouseholdRecipePoolService>(service);
      final g = await generator(_dish('own-1'), shared: false);

      final pool = await g.getAvailableRecipesAsync();

      expect(pool.map((r) => r.id), ['own-1']);
      expect(service.calls, isEmpty);
    });

    test('readHouseholdSafePool (the overflow restore) draws in the admitted '
        'shared recipe and not the unsafe one', () async {
      TestServiceLocator.registerSingleton<HouseholdRecipePoolService>(
        _FakePoolService([
          _dish('anna-1'),
          _dish('anna-bad', gluten: TriState.contains),
        ]),
      );
      final recipes = MockUnifiedRecipeService()
        ..setRecipeState(isInitialized: true, recipes: [_dish('own-1')]);

      final pool = await MenuGenerator.readHouseholdSafePool(
        menuService: MockMenuService(),
        recipeService: recipes,
        userService: users,
      );

      expect(pool.map((r) => r.id), ['own-1', 'anna-1']);
    });

    test('StrictSafePool (the one-day suggestion) draws in the admitted '
        'shared recipe, not the unsafe one, and still drops an own recipe '
        'that is only UNKNOWN', () async {
      TestServiceLocator.registerSingleton<HouseholdRecipePoolService>(
        _FakePoolService([
          _dish('anna-1'),
          _dish('anna-bad', gluten: TriState.contains),
        ]),
      );
      final recipes = MockUnifiedRecipeService()
        ..setRecipeState(
          isInitialized: true,
          recipes: [
            _dish('own-free'),
            _dish('own-unknown', gluten: TriState.unknown),
          ],
        );

      final pool = await StrictSafePool.read(
        menuService: MockMenuService(),
        recipeService: recipes,
        userService: users,
      );

      expect(pool.map((r) => r.id), ['own-free', 'anna-1']);
    });

    test('with the allergen filter off the shared service is never asked, '
        'even with includeHouseholdShared on', () async {
      final service = _FakePoolService([_dish('anna-1')]);
      TestServiceLocator.registerSingleton<HouseholdRecipePoolService>(service);
      final recipes = MockUnifiedRecipeService()
        ..setRecipeState(isInitialized: true, recipes: [_dish('own-1')]);
      final g = MenuGenerator(
        menuService: MockMenuService(),
        recipeService: recipes,
        userService: users,
        filterByDietary: true,
      )..includeHouseholdShared = true;

      final pool = await g.getAvailableRecipesAsync();

      expect(pool.map((r) => r.id), ['own-1']);
      expect(service.calls, isEmpty);
    });
  });

  group('withoutShared', () {
    final own = RecipeFactory.build(id: 'own', title: 'Egen');
    final theirs = RecipeFactory.build(id: 'anna', title: 'Annas');
    bool isShared(Recipe r) => r.id == 'anna';

    test('drops the shared dishes and keeps the others', () {
      final result = SharedHouseholdPool.withoutShared({
        'Middag': [own, theirs],
      }, isShared: isShared);

      expect(result['Middag']!.map((r) => r.id), ['own']);
    });

    test('keeps every category key, also one left with no dish', () {
      final result = SharedHouseholdPool.withoutShared({
        'Middag': [own],
        'Lunch': [theirs],
      }, isShared: isShared);

      expect(result.keys, containsAll(['Middag', 'Lunch']));
      expect(result['Lunch'], isEmpty);
    });

    test('an empty menu stays empty', () {
      expect(
        SharedHouseholdPool.withoutShared({}, isShared: isShared),
        isEmpty,
      );
    });
  });
}
