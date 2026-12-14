/// BUT-2561 del 3b: when the "Dela mina recept" row shows, and what it does
/// with the server's answer.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/household.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/household_recipe_index_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/services/family/household_recipe_pool_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/family/household_recipe_share_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/base_unit_test.dart';

class _MockHouseholds extends Mock implements HouseholdRepository {}

class _MockProfile extends Mock implements OwnProfileReader {}

class _FakeIndex extends Fake implements HouseholdRecipeIndexRepository {
  bool indexReady = true;
  Object? error;
  final calls = <(String, bool)>[];

  @override
  Future<HouseholdRecipeShareResult> setShare({
    required String householdId,
    required bool on,
  }) async {
    calls.add((householdId, on));
    final e = error;
    if (e != null) throw e;
    return HouseholdRecipeShareResult(
      on: on,
      householdIds: on ? [householdId] : const [],
      indexReady: indexReady,
    );
  }
}

class _FakePool extends Fake implements HouseholdRecipePoolService {
  List<Recipe> recipes = const [];
  int invalidations = 0;
  final sharedReads = <String>[];

  @override
  Future<List<Recipe>> sharedRecipesFor(String userId) async {
    sharedReads.add(userId);
    return recipes;
  }

  @override
  void invalidate() => invalidations++;
}

/// A shared-row look-alike; a stale generator version is what makes it unsafe
/// for a household that tracks nothing.
Recipe _shared(String id, {bool stale = false}) {
  final base = RecipeFactory.build(id: id, title: id, mealType: 'Middag');
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: const {},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026),
        generatorVersion: stale ? '1.0.0' : kTagGeneratorVersion,
      ),
    ),
    type: base.type,
  );
}

Household _household(List<String> sharers) => Household(
  id: 'hh',
  name: 'Vi',
  members: [
    for (final m in ['me', 'anna'])
      HouseholdMember(
        userId: m,
        permission: SharedListPermission.edit,
        addedAt: DateTime(2026),
      ),
  ],
  createdBy: 'me',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  recipeSharerIds: sharers,
);

void main() {
  late _MockHouseholds households;
  late _MockProfile profile;
  late _FakeIndex index;
  late _FakePool pool;
  late String? scopeResult;
  late Object? scopeError;

  HouseholdRecipeShareViewModel build() => HouseholdRecipeShareViewModel(
    scope: HouseholdWeekScope(
      enabled: () => true,
      resolve: (_) async {
        final e = scopeError;
        if (e != null) throw e;
        return scopeResult;
      },
    ),
    households: households,
    index: index,
    pool: pool,
    profile: profile,
  );

  UserProfile user({bool minor = false}) =>
      MockFactory.createUserProfile(userId: 'me').copyWith(isMinor: minor);

  setUp(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    households = _MockHouseholds();
    profile = _MockProfile();
    index = _FakeIndex();
    pool = _FakePool();
    scopeResult = 'hh';
    scopeError = null;
    when(() => profile.currentUserProfile).thenReturn(user());
    when(() => households.read('hh')).thenAnswer((_) async => _household([]));
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  group('visibility', () {
    test('hidden when the week has no household scope', () async {
      scopeResult = null;
      final vm = build();
      await vm.load();
      expect(vm.isVisible, isFalse);
      verifyNever(() => households.read(any()));
    });

    test('hidden for an account that is not an adult', () async {
      when(() => profile.currentUserProfile).thenReturn(user(minor: true));
      final vm = build();
      await vm.load();
      expect(vm.isVisible, isFalse);
    });

    test('hidden when the scope throws', () async {
      scopeError = StateError('boom');
      final vm = build();
      await vm.load();
      expect(vm.isVisible, isFalse);
    });

    test('visible for an adult in a household week', () async {
      final vm = build();
      await vm.load();
      expect(vm.isVisible, isTrue);
    });
  });

  group('load', () {
    test('isSharing follows recipeSharerIds', () async {
      when(() => households.read('hh')).thenAnswer(
        (_) async => _household(['me']),
      );
      final vm = build();
      await vm.load();
      expect(vm.isSharing, isTrue);

      when(() => households.read('hh')).thenAnswer(
        (_) async => _household(['anna']),
      );
      final other = build();
      await other.load();
      expect(other.isSharing, isFalse);
    });

    test('sharedWithMeCount is null when nobody else shares', () async {
      when(() => households.read('hh')).thenAnswer(
        (_) async => _household(['me']),
      );
      final vm = build();
      await vm.load();
      expect(vm.sharedWithMeCount, isNull);
    });
    test('household filter on: the count is read and set', () async {
      when(() => households.read('hh')).thenAnswer(
        (_) async => _household(['anna']),
      );
      final vm = build();
      await vm.load();
      expect(pool.sharedReads, ['me'], reason: 'positive control');
      expect(vm.sharedWithMeCount, 0);
    });

    test('only the recipes that pass the household are counted', () async {
      pool.recipes = [_shared('safe'), _shared('unsafe', stale: true)];
      when(() => profile.currentUserProfile).thenReturn(
        user().copyWith(allergenPreferences: UserAllergenPreferences.none),
      );
      when(() => households.read('hh')).thenAnswer(
        (_) async => _household(['anna']),
      );
      final vm = build();
      await vm.load();
      expect(pool.sharedReads, ['me'], reason: 'positive control');
      expect(vm.sharedWithMeCount, 1);
    });

    test('a sharer who is no longer a member counts for nothing and the pool '
        'is not read', () async {
      when(() => households.read('hh')).thenAnswer(
        (_) async => _household(['ghost']),
      );
      final vm = build();
      await vm.load();
      expect(vm.isVisible, isTrue);
      expect(vm.sharedWithMeCount, isNull);
      expect(pool.sharedReads, isEmpty);
    });

    test('household filter off: no count, pool never asked', () async {
      when(() => profile.currentUserProfile).thenReturn(
        user().copyWith(useHouseholdAllergens: false),
      );
      when(() => households.read('hh')).thenAnswer(
        (_) async => _household(['anna']),
      );
      final vm = build();
      await vm.load();
      expect(vm.isVisible, isTrue);
      expect(vm.sharedWithMeCount, isNull);
      expect(pool.sharedReads, isEmpty);
    });
  });

  group('setSharing', () {
    test('success with a built index keeps indexPending off', () async {
      final vm = build();
      await vm.load();

      await vm.setSharing(true);

      expect(index.calls, [('hh', true)]);
      expect(vm.isSharing, isTrue);
      expect(vm.indexPending, isFalse);
      expect(vm.isSaving, isFalse);
      expect(pool.invalidations, 1);
    });

    test(
      'success before the server built the index sets indexPending',
      () async {
        index.indexReady = false;
        final vm = build();
        await vm.load();

        await vm.setSharing(true);

        expect(vm.isSharing, isTrue);
        expect(vm.indexPending, isTrue);
        expect(pool.invalidations, 1);
      },
    );

    test('turning it off clears indexPending', () async {
      index.indexReady = false;
      final vm = build();
      await vm.load();
      await vm.setSharing(true);

      await vm.setSharing(false);

      expect(vm.isSharing, isFalse);
      expect(vm.indexPending, isFalse);
    });

    test('failure reverts the switch and sets saveFailed', () async {
      index.error = StateError('offline');
      final vm = build();
      await vm.load();

      await vm.setSharing(true);

      expect(vm.isSharing, isFalse);
      expect(vm.saveFailed, isTrue);
      expect(vm.isSaving, isFalse);
      expect(pool.invalidations, 0);
    });

    test('a retry clears saveFailed', () async {
      index.error = StateError('offline');
      final vm = build();
      await vm.load();
      await vm.setSharing(true);

      index.error = null;
      await vm.setSharing(true);

      expect(vm.saveFailed, isFalse);
      expect(vm.isSharing, isTrue);
    });
  });
}
