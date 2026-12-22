/// BUT-2607: whose confirmations count, and when. Until they are read none
/// does, and one account's never count for another on the same phone.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/interfaces/allergen_confirmation_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/tagging/allergen_confirmation_service.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/correction_reader.dart';
import '../../../test_support/base_unit_test.dart';

class _FakeRepository implements AllergenConfirmationRepository {
  final streams = <String, StreamController<AllergenConfirmations>>{};
  final writes = <(String, String, String, String?)>[];
  Object? refusal;

  @override
  Stream<AllergenConfirmations> watch(String userId) =>
      (streams[userId] = StreamController<AllergenConfirmations>()).stream;

  @override
  Future<void> set({
    required String userId,
    required String recipeId,
    required String allergenKey,
    required String? fingerprint,
  }) async {
    if (refusal case final refusal?) throw refusal;
    writes.add((userId, recipeId, allergenKey, fingerprint));
  }
}

Recipe _friendsRecipe() => RecipeFactory.build(id: 'r1', title: 'Gryta')
    .copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: const {'gluten': TriState.contains},
        dietaryStatus: const {},
        coverage: 1,
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
      tagOverrides: const TagOverrides(
        allergenOverrides: {'gluten': TriState.free},
      ),
    )
    .correctedBy('friend');

void main() {
  late _FakeRepository repository;
  late StreamController<String?> account;
  late String? uid;
  late AllergenConfirmationService service;
  final recipe = _friendsRecipe();
  final print = CorrectionTrust.fingerprint(recipe, 'gluten');

  TriState gluten() => AllergenVerdict.forAllergen(recipe, 'gluten').effective;

  setUp(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    TestServiceLocator.registerMock<AuthRepository>(
      MockFactory.createAuthRepository(isAuthenticated: true, userId: 'me'),
    );
    repository = _FakeRepository();
    account = StreamController<String?>();
    uid = 'me';
    service = AllergenConfirmationService(
      repository: repository,
      currentUserId: () => uid,
      accountChanges: account.stream,
    );
    await service.initialize();
  });

  tearDown(() async {
    service.dispose();
    CorrectionTrust.readAs(null);
    await account.close();
    await TestServiceLocator.reset();
  });

  Future<void> load(String userId) async {
    repository.streams[userId]!.add({
      'r1': {'gluten': print},
    });
    await pumpEventQueue();
  }

  test('none counts until they are read, then the stored one does', () async {
    expect(gluten(), TriState.contains);

    var told = 0;
    void tell() => told++;
    CorrectionTrust.changes.addListener(tell);
    addTearDown(() => CorrectionTrust.changes.removeListener(tell));
    await load('me');

    expect(gluten(), TriState.free);
    expect(told, 1);
  });

  test("another account on the phone does not get the first one's", () async {
    await load('me');
    expect(gluten(), TriState.free);

    // The account changes before the stream says so.
    uid = 'someone-else';
    expect(gluten(), TriState.contains);

    account.add('someone-else');
    await pumpEventQueue();
    expect(repository.streams['me']!.hasListener, isFalse);
    expect(gluten(), TriState.contains);
    await load('someone-else');
    expect(gluten(), TriState.free);
  });

  test('a signed-out reader has none and can store none', () async {
    await load('me');
    uid = null;
    account.add(null);
    await pumpEventQueue();

    expect(gluten(), TriState.contains);
    expect(
      await service.setConfirmed(recipe, 'gluten', confirmed: true),
      isFalse,
    );
    expect(repository.writes, isEmpty);
  });

  test('a failed read leaves none counting', () async {
    await load('me');
    repository.streams['me']!.addError(StateError('permission-denied'));
    await pumpEventQueue();

    expect(gluten(), TriState.contains);
  });

  test(
    'a yes stores what was answered, and taking it back removes it',
    () async {
      expect(
        await service.setConfirmed(recipe, 'gluten', confirmed: true),
        isTrue,
      );
      expect(
        await service.setConfirmed(recipe, 'gluten', confirmed: false),
        isTrue,
      );

      expect(repository.writes, [
        ('me', 'r1', 'gluten', print),
        ('me', 'r1', 'gluten', null),
      ]);
    },
  );

  test('a refused write is reported', () async {
    repository.refusal = StateError('permission-denied');

    expect(
      await service.setConfirmed(recipe, 'gluten', confirmed: true),
      isFalse,
    );
  });

  test('nothing but contains counts once the service is gone', () async {
    await load('me');
    expect(gluten(), TriState.free);

    service.dispose();
    await pumpEventQueue();

    expect(CorrectionTrust.viewerId, isNull);
    expect(gluten(), TriState.contains);
  });
}
