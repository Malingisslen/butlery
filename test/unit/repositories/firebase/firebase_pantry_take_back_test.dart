/// BUT-2491: Ångra on what a check-off or "Har hemma" wrote, in the person's
/// own pantry and in the household's. The fake's transaction is a passthrough,
/// so atomicity against a concurrent writer is not proved here.
library;

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/repositories/firebase/firebase_pantry_repository.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';
import 'package:butlery/services/pantry/pantry_purchase.dart';

import '../../../test_support/fake_field_value_platform.dart';

const _me = 'user-alice';
final _old = DateTime.utc(2026, 11, 1, 8);
final _first = DateTime.utc(2026, 12, 20, 8);
final _later = DateTime.utc(2026, 12, 20, 9);
final _expiry = DateTime.utc(2026, 12, 1);

Matcher get _refused => throwsA(isA<PantryRowChangedByOtherException>());

PantryItem _item(
  String id, {
  String name = 'mjöl',
  double? quantity = 2,
  DateTime? addedAt,
  DateTime? expiry,
}) => PantryItem(
  id: id,
  ingredientName: name,
  quantity: quantity,
  unit: 'kg',
  location: PantryLocation.pantry,
  addedAt: addedAt ?? _old,
  expiryDate: expiry,
);

void main() {
  setUpAll(installFakeFieldValuePlatform);

  for (final household in [false, true]) {
    group(household ? "the household's pantry" : 'the own pantry', () {
      late FakeFirebaseFirestore db;
      late FirebasePantryRepository repo;
      final path = household
          ? 'households/h1/household_pantry'
          : 'users/$_me/pantry';

      setUp(() {
        db = FakeFirebaseFirestore();
        repo = household
            ? FirebasePantryRepository.household(
                'h1',
                currentUserId: () => _me,
                firestore: db,
              )
            : FirebasePantryRepository(firestore: db);
      });

      Future<Map<String, dynamic>?> data(String id) async =>
          (await db.doc('$path/$id').get()).data();

      Future<PantryItem> stored(String id) async =>
          (await repo.getAll(_me)).singleWhere((i) => i.id == id);

      /// A purchase of [amount] kg of flour at [at], written as the check-off
      /// writes it.
      Future<PantryRowChange> buy(String id, double amount, DateTime at) async {
        final row = await stored(id);
        final real = withClock(
          Clock.fixed(at),
          () => PantryPurchase.checkOff(
            UnifiedShoppingItem(name: 'mjöl', amount: amount, unit: 'kg'),
            [row],
            at,
          ),
        )!;
        await repo.updateRows(_me, {real.itemId: real.changes});
        return real;
      }

      test('gives the row back its amount, addedAt and passed date', () async {
        await repo.add(_me, _item('p1', expiry: _expiry));
        final before = await data('p1');
        // A passed date is replaced, so amount and date both change.
        final change = await buy('p1', 1, _first);
        expect((await data('p1'))!['quantity'], 1);
        expect((await data('p1'))!.containsKey('expiryDate'), isFalse);

        await repo.takeBack(_me, [change]);

        final after = (await data('p1'))!;
        expect(after['quantity'], before!['quantity']);
        expect(after['addedAt'], Timestamp.fromDate(_old));
        expect(after['expiryDate'], Timestamp.fromDate(_expiry));
      });

      test('a later purchase keeps its date and only the amount of this one '
          'is taken off', () async {
        await repo.add(_me, _item('p1'));
        final first = await buy('p1', 1, _first);
        await buy('p1', 3, _later);

        await repo.takeBack(_me, [first]);

        final after = (await data('p1'))!;
        expect(after['quantity'], 5);
        expect(after['addedAt'], Timestamp.fromDate(_later));
      });

      test('a row it created is deleted while untouched', () async {
        await repo.add(_me, _item('p1', addedAt: _first));

        await repo.takeBack(_me, [
          PantryRowChange.created(await stored('p1')),
        ]);

        expect(await data('p1'), isNull);
      });

      test('a row it created and that was bought again only loses its '
          'amount', () async {
        await repo.add(_me, _item('p1', addedAt: _first));
        final created = PantryRowChange.created(await stored('p1'));
        await buy('p1', 3, _later);

        await repo.takeBack(_me, [created]);

        expect((await data('p1'))!['quantity'], 3);
      });

      test('a removed row is put back with its dates and previous '
          'version', () async {
        await repo.add(_me, _item('p1', expiry: _expiry));
        await db.doc('$path/p1').update({
          'previous': {
            'fields': {'quantity': 9},
            'at': Timestamp.fromDate(_old),
          },
        });
        final row = await stored('p1');
        await repo.removeRows(_me, [row]);
        expect(await data('p1'), isNull);

        await repo.takeBack(_me, [PantryRowChange.removed(row)]);

        final after = (await data('p1'))!;
        expect(after['quantity'], 2);
        expect(after['addedAt'], Timestamp.fromDate(_old));
        expect(after['expiryDate'], Timestamp.fromDate(_expiry));
        expect(after['previous'], {
          'fields': {'quantity': 9},
          'at': Timestamp.fromDate(_old),
        });
        expect(after['updatedBy'], _me);
      });

      test('a removed row without a date is put back without one', () async {
        await repo.add(_me, _item('p1'));
        await db.doc('$path/p1').update({'addedAt': FieldValue.delete()});
        final row = await stored('p1');
        final removed = await repo.removeRows(_me, [row]);
        expect(await data('p1'), isNull);

        await repo.takeBack(_me, [PantryRowChange.removed(removed.single)]);

        expect((await data('p1'))!.containsKey('addedAt'), isFalse);
      });

      test('"Slut" leaves a row bought since the sheet was opened, and one '
          'already gone', () async {
        for (final id in ['p1', 'p2', 'p3']) {
          await repo.add(_me, _item(id));
        }
        final shown = [
          for (final id in ['p1', 'p2', 'p3']) await stored(id),
        ];
        await buy('p2', 1, _first);
        await repo.remove(_me, 'p3');

        final removed = await repo.removeRows(_me, shown);

        expect([for (final item in removed) item.id], ['p1']);
        expect(await data('p1'), isNull);
        expect((await data('p2'))!['addedAt'], Timestamp.fromDate(_first));
      });

      // Only the own pantry's batch shows all-or-none here: the fake applies
      // a transaction's writes as they are made.
      test('a removed row that is there again is refused', () async {
        await repo.add(_me, _item('p1'));
        await repo.add(_me, _item('p2'));
        final rows = [
          PantryRowChange.removed(await stored('p1')),
          PantryRowChange.removed(await stored('p2')),
        ];
        await repo.removeRows(_me, [for (final r in rows) r.before!]);
        await repo.add(_me, _item('p2', quantity: 7));

        await expectLater(repo.takeBack(_me, rows), _refused);

        if (!household) expect(await data('p1'), isNull);
        expect((await data('p2'))!['quantity'], 7);
      });

      test('a changed row that is gone is refused', () async {
        await repo.add(_me, _item('p1'));
        await repo.add(_me, _item('p2'));
        final first = await buy('p1', 1, _first);
        final second = await buy('p2', 1, _first);
        await repo.remove(_me, 'p2');

        await expectLater(repo.takeBack(_me, [first, second]), _refused);

        expect(await data('p2'), isNull);
        if (!household) expect((await data('p1'))!['quantity'], 3);
      });

      test('a created row that is already gone is '
          '${household ? 'refused' : 'no error'}', () async {
        final created = PantryRowChange.created(_item('p1'));

        await expectLater(
          repo.takeBack(_me, [created]),
          household ? _refused : completes,
        );
        expect(await data('p1'), isNull);
      });

      if (household) {
        test('a row another member wrote last is refused and left as it '
            'is', () async {
          await repo.add(_me, _item('p1'));
          await repo.add(_me, _item('p2'));
          final first = await buy('p1', 1, _first);
          final second = await buy('p2', 1, _first);
          await db.doc('$path/p2').update({'updatedBy': 'user-bob'});

          await expectLater(repo.takeBack(_me, [first, second]), _refused);

          expect((await data('p2'))!['quantity'], 3);
        });
      }
    });
  }
}
