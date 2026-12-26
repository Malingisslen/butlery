/// BUT-2491: "Har hemma" through the check-off service.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/shopping/shopping_checkoff_pantry_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../../test_support/pantry_receipts.dart';
import '../../../test_support/pantry_age_rows.dart';

class _Pantry extends Mock implements PantryService {}

class _Users extends Mock implements UserService {}

FirebaseException _error(String code) =>
    FirebaseException(plugin: 'cloud_firestore', code: code);

void main() {
  late _Pantry pantry;
  late ShoppingCheckoffPantryService service;
  late List<PantryItem> stored;

  final item = UnifiedShoppingItem(name: 'mjölk', amount: 2, unit: 'l');

  setUpAll(() {
    registerFallbackValue(item);
    registerFallbackValue(createdReceipt());
  });

  setUp(() {
    pantry = _Pantry();
    final users = _Users();
    // The switch for bought items is off: an answer is not a purchase.
    when(() => users.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'u1',
        displayName: 'Test',
        email: 't@example.com',
        joinedAt: DateTime(2024),
        lastActiveAt: DateTime(2024),
        autoAddBoughtToPantry: false,
        pantryAutoAddPrompted: true,
      ),
    );
    service = ShoppingCheckoffPantryService(
      pantryService: pantry,
      userService: users,
    );
    stored = [];
    when(() => pantry.watchAllWithSource('u1')).thenAnswer(
      (_) => Stream.value((items: stored, fromCache: false)),
    );
    when(() => pantry.writeRows(any(), any())).thenAnswer((_) async {});
    when(() => pantry.receiptFor(any(), any())).thenAnswer(
      (inv) async => PantryCheckoffReceipt(
        inv.positionalArguments[1] as List<PantryRowChange>,
      ),
    );
    when(
      () => pantry.addFromShoppingItem(
        any(),
        any(),
        withAmount: any(named: 'withAmount'),
      ),
    ).thenAnswer((_) async => agedRow('mjölk', id: 'added'));
  });

  tearDown(() => service.dispose());

  test('adds an item that is not there without an amount, with the switch for '
      'bought items off', () async {
    final receipt = await service.haveAtHome('u1', item);

    verify(
      () => pantry.addFromShoppingItem('u1', item, withAmount: false),
    ).called(1);
    expect(receipt.rows.single.before, isNull);
    expect(receipt.rows.single.itemId, 'added');
  });

  test('adds its own amount when another part of the food is on the list '
      '(BUT-2545)', () async {
    UnifiedShoppingItem part(String id, int part) => UnifiedShoppingItem(
      id: id,
      name: 'mjölk',
      amount: 2,
      unit: 'l',
      generatedFrom: 'plan',
      origins: ShoppingItemOrigins.of(const []).withPart(part),
    );
    final sunday = part('b', 2);
    await service.haveAtHome('u1', sunday, rows: [part('a', 1), sunday]);

    verify(
      () => pantry.addFromShoppingItem('u1', sunday, withAmount: true),
    ).called(1);
  });

  test('confirms the row that is there instead of adding one', () async {
    stored = [agedRow('mjölk', quantity: 3, unit: 'l')];

    final receipt = await service.haveAtHome('u1', item);

    expect(receipt.rows.single.before, stored.single);
    verify(() => pantry.writeRows('u1', receipt.rows)).called(1);
    verifyNever(
      () => pantry.addFromShoppingItem(
        any(),
        any(),
        withAmount: any(named: 'withAmount'),
      ),
    );
  });

  test('a row deleted elsewhere is read again once, and the answer is then '
      'written', () async {
    stored = [agedRow('mjölk', quantity: 3, unit: 'l')];
    var writes = 0;
    when(() => pantry.writeRows(any(), any())).thenAnswer((_) async {
      writes++;
      if (writes == 1) {
        stored = [];
        throw _error('not-found');
      }
    });

    final receipt = await service.haveAtHome('u1', item);

    // Read again: the row is gone, so it is added.
    expect(receipt.rows.single.itemId, 'added');
    verify(() => pantry.watchAllWithSource('u1')).called(2);
  });

  for (final (code, tries) in [('not-found', 2), ('permission-denied', 1)]) {
    test('a write that keeps failing with $code is tried $tries time(s) and '
        'thrown', () async {
      stored = [agedRow('mjölk', quantity: 3, unit: 'l')];
      when(
        () => pantry.writeRows(any(), any()),
      ).thenAnswer((_) async => throw _error(code));

      await expectLater(
        service.haveAtHome('u1', item),
        throwsA(isA<FirebaseException>().having((e) => e.code, 'code', code)),
      );

      verify(() => pantry.writeRows(any(), any())).called(tries);
    });
  }

  test('takeBack hands the receipt to the pantry', () async {
    final receipt = createdReceipt();
    when(
      () => pantry.takeBackCheckoff(any(), any()),
    ).thenAnswer((_) async => throw const PantryRowChangedByOtherException());

    await expectLater(
      service.takeBack('u1', receipt),
      throwsA(isA<PantryRowChangedByOtherException>()),
    );
    verify(() => pantry.takeBackCheckoff('u1', receipt)).called(1);
  });
}
