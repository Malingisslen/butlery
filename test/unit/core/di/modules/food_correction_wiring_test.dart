/// BUT-2483: `TaggingModule` registers the correction sender and hands it each
/// stored household answer. A dropped hand-off is silent, since nothing on
/// screen depends on it.
library;

import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/modules/tagging_module.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/household_meaning_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/tagging/food_correction_sender.dart';
import 'package:butlery/services/tagging/household_meaning_service.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';

import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../infrastructure/factories/mock_factory.dart';
import '../../../../infrastructure/helpers/registry_snapshot.dart';
import '../../../../test_support/base_unit_test.dart';

class _Meanings extends Fake implements HouseholdMeaningRepository {
  final households = StreamController<List<Household>>();

  @override
  Stream<List<Household>> watchForUser(String userId) => households.stream;

  @override
  Future<void> setMeaning({
    required String householdId,
    required String key,
    required String? ingredientId,
  }) async {}
}

class _Auth extends Fake implements AuthRepository {
  @override
  String? get currentUserId => 'malin';

  @override
  Stream<User?> authStateChanges() => const Stream.empty();
}

class _Sender extends Mock implements FoodCorrectionSender {}

void main() {
  late GetIt module;

  setUp(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    module = GetIt.asNewInstance();
    await TaggingModule().configure(module);
    module.allowReassignment = true;
  });

  tearDown(() async {
    await module.reset();
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  test('the sender is registered', () {
    expect(module<FoodCorrectionSender>(), isA<FoodCorrectionSender>());
  });

  test('a stored household answer reaches the sender', () async {
    final snapshot = await registrySnapshot();
    final meanings = _Meanings();
    final sender = _Sender();
    when(() => sender.ingredientSaid(any(), any())).thenAnswer((_) async {});
    // The service's own auth check reads the app's repository.
    TestServiceLocator.registerMock<AuthRepository>(
      MockFactory.createAuthRepository(isAuthenticated: true, userId: 'malin'),
    );
    TestServiceLocator.registerMock<IngredientLookupService>(
      IngredientLookupService(
        ingredientRepository: snapshot,
        userIngredientRepository: NoUserIngredients(),
      ),
    );
    module
      ..registerSingleton<HouseholdMeaningRepository>(meanings)
      ..registerSingleton<IngredientRepository>(snapshot)
      ..registerSingleton<AuthRepository>(_Auth())
      ..registerSingleton<FoodCorrectionSender>(sender);

    final service = module<HouseholdMeaningService>();
    await service.initialize();
    meanings.households.add([
      Household(
        id: 'home',
        name: 'home',
        members: [
          HouseholdMember(
            userId: 'malin',
            permission: SharedListPermission.admin,
            addedAt: DateTime.utc(2026),
          ),
        ],
        createdBy: 'malin',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    ]);
    await pumpEventQueue();

    await service.saveAnswer(rawLine: '2 msk zhoug', ingredientId: 'koriander');

    verify(() => sender.ingredientSaid('zhoug', 'koriander')).called(1);
    await meanings.households.close();
  });
}
