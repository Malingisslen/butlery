/// BUT-2561 del 3b: which other adults' index documents are read for the
/// household week, and how rarely. A failure anywhere means no shared recipes,
/// never a failed suggestion.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/household.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/household_recipe_index_repository.dart';
import 'package:butlery/services/family/household_recipe_pool_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/base_unit_test.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';

class _FakeIndex extends Fake implements HouseholdRecipeIndexRepository {
  final reads = <String>[];
  final Map<String, List<Recipe>> byOwner = {};
  bool throws = false;

  @override
  Future<List<Recipe>> readSharedRecipes(String ownerId) async {
    reads.add(ownerId);
    if (throws) throw StateError('boom');
    return byOwner[ownerId] ?? const [];
  }
}

Household _household(List<String> members, List<String> sharers) => Household(
  id: 'hh',
  name: 'Vi',
  members: [
    for (final m in members)
      HouseholdMember(
        userId: m,
        permission: SharedListPermission.edit,
        addedAt: DateTime(2026),
      ),
  ],
  createdBy: members.first,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  recipeSharerIds: sharers,
);

void main() {
  late _FakeIndex index;
  late Household? household;
  late String? householdId;
  late int householdReads;
  late int idLookups;
  late HouseholdRecipePoolService service;

  setUp(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    // executeServiceOperation's auth pre-flight; unauthenticated returns the
    // default value and the closure never runs.
    TestServiceLocator.registerMock<AuthRepository>(
      MockFactory.createAuthRepository(isAuthenticated: true, userId: 'me'),
    );
    index = _FakeIndex()
      ..byOwner['anna'] = [
        RecipeFactory.build(id: 'a1', title: 'A1'),
        RecipeFactory.build(id: 'a1', title: 'A1 again'),
        RecipeFactory.build(id: 'a2', title: 'A2'),
      ]
      ..byOwner['stranger'] = [RecipeFactory.build(id: 's1', title: 'S1')];
    household = _household(['me', 'anna'], ['me', 'anna', 'stranger']);
    householdId = 'hh';
    householdReads = 0;
    idLookups = 0;
    service = HouseholdRecipePoolService(
      householdIdFor: (_) async {
        idLookups++;
        return householdId;
      },
      readHousehold: (_) async {
        householdReads++;
        return household;
      },
      indexRepository: index,
    );
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  test(
    'only a sharing member other than the caller is read, once per id',
    () async {
      final out = await service.sharedRecipesFor('me');

      expect(index.reads, ['anna']);
      expect(out.map((r) => r.id), ['a1', 'a2']);
    },
  );

  test('no household week reads nothing at all', () async {
    householdId = null;

    final out = await service.sharedRecipesFor('me');

    expect(out, isEmpty);
    expect(idLookups, 1, reason: 'the lookup ran, so the null was reached');
    expect(householdReads, 0);
    expect(index.reads, isEmpty);
  });

  test('a caller who is not a member of the household gets nothing', () async {
    final out = await service.sharedRecipesFor('outsider');

    expect(out, isEmpty);
    expect(index.reads, isEmpty);
  });

  test('a failing index read yields no shared recipes, not an error', () async {
    index.throws = true;

    final out = await service.sharedRecipesFor('me');

    expect(out, isEmpty);
    expect(index.reads, ['anna'], reason: 'the read was attempted');
  });

  test('a second call within cacheFor does not read again', () async {
    await service.sharedRecipesFor('me');
    await service.sharedRecipesFor('me');

    expect(index.reads, ['anna']);
    expect(householdReads, 1);
  });

  test('invalidate forces a re-read', () async {
    await service.sharedRecipesFor('me');
    service.invalidate();
    await service.sharedRecipesFor('me');

    expect(index.reads, ['anna', 'anna']);
    expect(householdReads, 2);
  });

  test(
    'remembers by owner and id what it handed out, also after invalidate',
    () async {
      index.byOwner['anna'] = [
        RecipeFactory.build(id: 'a1', title: 'A1', createdBy: 'anna'),
      ];
      final sameIdOtherOwner = RecipeFactory.build(
        id: 'a1',
        title: 'Min',
        createdBy: 'me',
      );
      final annas = RecipeFactory.build(
        id: 'a1',
        title: 'A1',
        createdBy: 'anna',
      );
      expect(service.handedOut(annas), isFalse, reason: 'nothing read yet');

      await service.sharedRecipesFor('me');
      service.invalidate();

      expect(service.handedOut(annas), isTrue);
      expect(service.handedOut(sameIdOtherOwner), isFalse);
    },
  );

  test('markHandedOut counts a dish wish read from its owner, by owner and '
      'id, without a read', () {
    final bobs = RecipeFactory.build(id: 'r9', title: 'R9', createdBy: 'bob');
    final mine = RecipeFactory.build(id: 'r9', title: 'R9', createdBy: 'me');

    service.markHandedOut('bob', 'r9');

    expect(service.handedOut(bobs), isTrue);
    expect(service.handedOut(mine), isFalse);
    expect(index.reads, isEmpty);
    expect(householdReads, 0);
  });
}
