/// Återställ in a household's pantry: another member's change must reach the
/// caller as its own type, not as the generic "restore failed" StateError.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/repositories/firebase/firebase_pantry_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';
import 'package:butlery/services/ingredient_match_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';

import '../../../test_support/fake_field_value_platform.dart';

class _Auth extends Mock implements AuthRepository {}

class _Ingredients extends Mock implements IngredientRepository {}

class _Match extends Mock implements IngredientMatchService {}

void main() {
  late FakeFirebaseFirestore db;
  late PantryService service;
  late PantryItem stored;

  setUp(() async {
    final auth = _Auth();
    when(() => auth.currentUserId).thenReturn('u1');
    await GetIt.instance.reset();
    GetIt.instance.registerSingleton<AuthRepository>(auth);
    ServiceLocator.initialize(DIContainer());
    installFakeFieldValuePlatform();
    db = FakeFirebaseFirestore();
    final repo = FirebasePantryRepository.household(
      'h1',
      currentUserId: () => 'u1',
      firestore: db,
    );
    service = PantryService(
      pantryRepository: repo,
      ingredientRepository: _Ingredients(),
      matchService: _Match(),
    );
    final base = PantryItem(
      id: 'p1',
      ingredientName: 'Mjölk',
      quantity: 2,
      unit: 'l',
      location: PantryLocation.fridge,
      addedAt: DateTime.utc(2026, 1, 1),
    );
    await repo.add('u1', base);
    await service.updateItem('u1', base.copyWith(note: 'ny'), previous: base);
    stored = (await repo.getAll('u1')).single;
  });

  tearDown(() => GetIt.instance.reset());

  // H-39: Ångra after a check-off, over the real repository.
  for (final (name, quantity, left) in [
    ('an added amount', 2.0 as double?, 0.5 as double?),
    ('a filled "har hemma" row', null, null),
  ]) {
    test('taking back $name leaves quantity $left', () async {
      final ref = db.doc('households/h1/household_pantry/p1');
      if (quantity == null) {
        await ref.update({'quantity': null});
      }
      final row = (await ref.get()).data()!;
      final before = PantryItem.fromMap(row, 'p1');
      final now = DateTime.utc(2026, 1, 2);
      final change = PantryRowChange.changed(
        before,
        before.copyWith(addedAt: now, quantity: (before.quantity ?? 0) + 1.5),
        changes: {
          'addedAt': Timestamp.fromDate(now),
          'quantity': FieldValue.increment(1.5),
        },
        amount: 1.5,
      );
      await service.writeRows('u1', [change]);
      expect((await ref.get()).data()!['quantity'], (quantity ?? 0) + 1.5);

      await service.takeBackCheckoff(
        'u1',
        PantryCheckoffReceipt([change], household: true),
      );

      final data = (await ref.get()).data()!;
      expect(data['quantity'], quantity);
      expect(data['addedAt'], Timestamp.fromDate(before.addedAt));
    });
  }

  test('another member writing last reaches the caller as its own type, and '
      'their change stands', () async {
    await db.doc('households/h1/household_pantry/p1').update({
      'note': 'andras',
      'updatedBy': 'u2',
    });
    await expectLater(
      service.restorePrevious('u1', stored),
      throwsA(isA<PantryRowChangedByOtherException>()),
    );
    expect(
      (await db.doc('households/h1/household_pantry/p1').get()).data()?['note'],
      'andras',
    );
  });

  test('a row that is gone is refused the same way', () async {
    await db.doc('households/h1/household_pantry/p1').delete();
    await expectLater(
      service.restorePrevious('u1', stored),
      throwsA(isA<PantryRowChangedByOtherException>()),
    );
  });
}
