/// The household's shared shopping list as the app reads and writes it (del 4).
///
/// Runs on `FakeFirebaseFirestore`: it has no security rules (so a refused row
/// in `writeSync` cannot be staged here) and its `runTransaction` is a
/// passthrough, so these tests prove what a tick writes and reports, never
/// that two ticks cannot interleave.
library;

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/firebase/household_shopping_repository.dart';
import 'package:butlery/repositories/firebase/modules/household_list_merge.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart';
import 'package:butlery/services/shopping/week_list_reconciler.dart';

import '../../test_support/fake_field_value_platform.dart';

const _hid = 'household-1';
const _a = 'adult-a';
const _b = 'adult-b';
final _now = DateTime.utc(2026, 12, 16, 12);

UnifiedShoppingItem _item(
  String id, {
  String name = 'Mjölk',
  bool bought = false,
  String? addedBy,
  String? purchasedBy,
  DateTime? purchasedAt,
}) => UnifiedShoppingItem(
  id: id,
  name: name,
  amount: 1,
  unit: 'l',
  bought: bought,
  addedByUserId: addedBy,
  addedAt: addedBy == null ? null : DateTime.utc(2026, 12, 15, 8),
  purchasedByUserId: purchasedBy,
  purchasedAt: purchasedAt,
);

void main() {
  late FakeFirebaseFirestore firestore;

  setUpAll(installFakeFieldValuePlatform);

  setUp(() {
    firestore = FakeFirebaseFirestore();
  });

  CollectionReference<Map<String, dynamic>> rows() => firestore
      .collection(FirestoreCollections.households)
      .doc(_hid)
      .collection(FirestoreCollections.householdLists)
      .doc(FirestoreCollections.householdMainList)
      .collection(FirestoreCollections.householdListItems);

  Future<void> seed(UnifiedShoppingItem item) =>
      rows().doc(item.id).set(item.toFirestore());

  FirebaseHouseholdShoppingRepository repoFor(String uid) =>
      FirebaseHouseholdShoppingRepository(
        _hid,
        currentUserId: () => uid,
        currentUserDisplayName: () => 'Namn $uid',
        firestore: firestore,
      );

  Future<Map<String, dynamic>?> stored(String id) async =>
      (await rows().doc(id).get()).data();

  group('addBatch', () {
    test('Ångra on a row others ticked and edited keeps the tick and names '
        'nobody but the writer, as the rules demand of a new row', () async {
      final others = UnifiedShoppingItem.fromFirestore({
        ..._item(
          'milk',
          bought: true,
          addedBy: _b,
          purchasedBy: _b,
          purchasedAt: DateTime.utc(2026, 12, 16, 9),
        ).toFirestore(),
        'purchasedByDisplayName': 'Bo',
        'lastModifiedByUserId': _b,
        'lastModifiedByDisplayName': 'Bo',
      });

      await repoFor(_a).addBatch([others]);

      final row = (await stored('milk'))!;
      expect(row['bought'], isTrue);
      expect(row['purchasedAt'], isNotNull);
      expect(row['addedByUserId'], _a);
      expect(row['purchasedByUserId'], isNull);
      expect(row['purchasedByDisplayName'], isNull);
      expect(row['lastModifiedByUserId'], isNull);
      expect(row['lastModifiedByDisplayName'], isNull);
    });

    test('a row the writer ticked keeps them as its buyer', () async {
      await repoFor(_a).addBatch([
        _item(
          'milk',
          bought: true,
          purchasedBy: _a,
          purchasedAt: DateTime.utc(2026, 12, 16, 9),
        ),
      ]);

      expect((await stored('milk'))!['purchasedByUserId'], _a);
    });
  });

  group('watch', () {
    test('merges the unticked rows with rows ticked inside the window and '
        'leaves out older ticked rows', () async {
      await withClock(Clock.fixed(_now), () async {
        await seed(_item('open'));
        await seed(
          _item(
            'recent',
            bought: true,
            purchasedBy: _a,
            purchasedAt: _now.subtract(const Duration(days: 1)),
          ),
        );
        await seed(
          _item(
            'old',
            bought: true,
            purchasedBy: _a,
            purchasedAt: _now.subtract(const Duration(days: 15)),
          ),
        );

        final list = await repoFor(_b).watch().first;

        expect(list.map((r) => r.id).toSet(), {'open', 'recent'});
        expect(list.firstWhere((r) => r.id == 'recent').bought, isTrue);
      });
    });
  });

  group('reads on opening (H-46)', () {
    // What opening the list costs is the documents its two queries return,
    // per member who opens it. A row matched by both queries would be read
    // twice, and a row ticked before the window would be read for nothing.
    test('three members each read every shown row once and nothing else, '
        'an unticked row included', () async {
      await withClock(Clock.fixed(_now), () async {
        await seed(_item('open-1'));
        await seed(_item('open-2', name: 'Ägg'));
        await seed(
          _item(
            'recent',
            name: 'Smör',
            bought: true,
            purchasedBy: _a,
            purchasedAt: _now.subtract(const Duration(days: 13)),
          ),
        );
        await seed(
          _item(
            'old',
            name: 'Mjöl',
            bought: true,
            purchasedBy: _a,
            purchasedAt: _now.subtract(const Duration(days: 15)),
          ),
        );
        // Ticked and unticked again through the app's own write path, so
        // the untick is what decides whether the row still matches the
        // ticked-rows query.
        final repoA = repoFor(_a);
        final shown = await repoA.watch().first;
        final ticked = shown
            .firstWhere((r) => r.id == 'open-2')
            .togglePurchased(userId: _a, userDisplayName: 'Namn $_a');
        await repoA.update(
          ticked,
          before: shown.firstWhere((r) => r.id == 'open-2'),
        );
        await repoA.update(
          ticked.togglePurchased(userId: _a, userDisplayName: 'Namn $_a'),
          before: ticked,
        );

        const expected = {'open-1', 'open-2', 'recent'};
        for (final uid in const [_a, _b, 'adult-c']) {
          final repo = repoFor(uid);
          final queries = repo.listQueries(_now);
          final open = (await queries.open.get()).docs.map((d) => d.id);
          final recent = (await queries.recent.get()).docs.map((d) => d.id);
          final all = [...open, ...recent];
          expect(all.toSet(), expected, reason: '$uid reads only shown rows');
          expect(
            all,
            hasLength(expected.length),
            reason: '$uid reads each once',
          );
          final list = await repo.watch().first;
          expect(list.map((r) => r.id).toSet(), expected);
        }
      });
    });
  });

  group('writeSync', () {
    test('creates a new row naming the writer as its creator, stamped with '
        'a server time', () async {
      await repoFor(_b).writeSync(
        add: [_item('hh-new', name: 'Smör', addedBy: _a)],
        update: const [],
        remove: const [],
      );

      final data = await stored('hh-new');
      expect(data, isNotNull);
      expect(data!['name'], 'Smör');
      expect(data['addedByUserId'], _b);
      expect(data['updatedAt'], isNotNull);
    });

    test('a row the last snapshot shows is merged with the generated fields '
        'only, so creator, tick and buyer stay', () async {
      await withClock(Clock.fixed(_now), () async {
        await seed(
          _item(
            'hh-1',
            bought: true,
            addedBy: _a,
            purchasedBy: _a,
            purchasedAt: _now.subtract(const Duration(hours: 1)),
          ),
        );
        final repo = repoFor(_b);
        await repo.watch().first;
        expect(repo.holds('hh-1'), isTrue);

        await repo.writeSync(
          add: [_item('hh-1', name: 'Havremjölk', addedBy: _b)],
          update: [_item('hh-1', name: 'Havremjölk 2', addedBy: _b)],
          remove: const [],
        );

        final data = await stored('hh-1');
        expect(data!['name'], 'Havremjölk 2');
        expect(data['addedByUserId'], _a);
        expect(data['bought'], isTrue);
        expect(data['purchasedByUserId'], _a);
      });
    });

    test('a dish that is no longer a swap loses the mark: the merge write '
        'does not keep the old one (V-104)', () async {
      ShoppingItemOrigins origins(String? insteadOf) => ShoppingItemOrigins.of([
        ShoppingItemOrigin(
          recipeId: 'kaka',
          recipeName: 'Kaka',
          insteadOf: insteadOf,
        ),
      ]).withWeek('2026-W51');
      final row = _item('hh-1', name: 'margarin', addedBy: _a);
      await seed(row.copyWith(origins: origins('smör')));
      final repo = repoFor(_b);
      final shown = (await repo.watch().first).single;
      expect(shown.origins!.insteadOf, 'smör');

      await repo.writeSync(
        add: const [],
        update: [row.copyWith(origins: origins(null))],
        remove: const [],
      );

      final data = await stored('hh-1');
      expect(ShoppingItemOrigins.fromMap(data!['origins']), origins(null));
    });

    group('a row going from purchase 2 to purchase 1 (BUT-2545)', () {
      const plan = ShoppingRowOrigin.plan;
      UnifiedShoppingItem purchase(int part) => WeekListReconciler.stamp([
        _item('hh-1', name: 'kyckling', addedBy: _a).copyWith(
          origins: ShoppingItemOrigins.of(const [
            ShoppingItemOrigin(recipeId: 'gryta', recipeName: 'Gryta'),
          ]).withWeek('2026-W51').withPart(part),
        ),
      ], plan).single;

      Future<Object?> storedPart() async =>
          ((await stored('hh-1'))!['origins'] as Map)['part'];

      test('is stored as 1, and the same sync again updates nothing', () async {
        await seed(purchase(2));
        expect(await storedPart(), 2);
        final repo = repoFor(_b);

        Future<PersonalMergeResult> sync() async => HouseholdListMerge.apply(
          repo,
          UnifiedShoppingList(
            id: UnifiedShoppingList.householdListId,
            name: 'Hushållet',
            ownerId: _hid,
            ownerDisplayName: '',
            items: await repo.watch().first,
            type: ListType.household,
          ),
          PersonalMergeRequest(
            generatedForWeek: '2026-W51',
            sync: (rows) => WeekListReconciler.reconcile(
              listRows: rows,
              fresh: [purchase(1)],
              origin: plan,
              neededParts: const {
                'kyckling': {1},
              },
            ),
          ),
        );

        expect((await sync()).updated.map((r) => r.id), ['hh-1']);
        expect(await storedPart(), 1);

        final again = await sync();
        expect(again.updated, isEmpty);
        expect(again.added, isEmpty);
        expect(again.removed, isEmpty);
      });

      test('is stored as 1 when the sync adds a row the server already '
          'holds', () async {
        await seed(purchase(2));
        final repo = repoFor(_b);
        await repo.watch().first;
        expect(repo.holds('hh-1'), isTrue);

        await repo.writeSync(
          add: [purchase(1)],
          update: const [],
          remove: const [],
        );

        expect(await storedPart(), 1);
      });
    });

    test(
      'takes off a row shown unticked and keeps a row shown ticked',
      () async {
        await withClock(Clock.fixed(_now), () async {
          await seed(_item('open', addedBy: _a));
          await seed(
            _item(
              'bought',
              bought: true,
              addedBy: _a,
              purchasedBy: _a,
              purchasedAt: _now.subtract(const Duration(hours: 1)),
            ),
          );
          final repo = repoFor(_b);
          await repo.watch().first;

          await repo.writeSync(
            add: const [],
            update: const [],
            remove: [_item('open'), _item('bought')],
          );

          expect(await stored('open'), isNull);
          expect(await stored('bought'), isNotNull);
        });
      },
    );

    test('never deletes a row the phone has no snapshot of', () async {
      await seed(_item('unseen', addedBy: _a));

      await repoFor(_b).writeSync(
        add: const [],
        update: const [],
        remove: [_item('unseen')],
      );

      expect(await stored('unseen'), isNotNull);
    });
  });

  group('ticking', () {
    test('a tick of a row nobody else ticked writes the writer as buyer '
        'and counts', () async {
      await withClock(Clock.fixed(_now), () async {
        final row = _item('r1', addedBy: _a);
        await seed(row);
        final repo = repoFor(_b);
        await repo.watch().first;

        await repo.update(row.copyWith(bought: true));

        final data = await stored('r1');
        expect(data!['bought'], isTrue);
        expect(data['purchasedByUserId'], _b);
        expect(repo.tookTick('r1'), isTrue);
      });
    });

    test('a tick of a row another member already ticked is not counted and '
        'leaves their tick', () async {
      await withClock(Clock.fixed(_now), () async {
        final row = _item('r1', addedBy: _a);
        await seed(row);
        final repo = repoFor(_b);
        await repo.watch().first;

        // Member A's tick reaches the server after this phone's last snapshot.
        await rows().doc('r1').set({
          ...row.toFirestore(),
          'bought': true,
          'purchasedByUserId': _a,
          'purchasedAt': Timestamp.fromDate(_now),
        });

        await repo.update(row.copyWith(bought: true));

        expect(repo.tookTick('r1'), isFalse);
        expect((await stored('r1'))!['purchasedByUserId'], _a);
      });
    });

    test('with no connection the tick is written as a plain write and this '
        'phone counts it', () async {
      final offline = _OfflineTransactions();
      await withClock(Clock.fixed(_now), () async {
        final row = _item('r1', addedBy: _a);
        final rowRef = offline
            .collection(FirestoreCollections.households)
            .doc(_hid)
            .collection(FirestoreCollections.householdLists)
            .doc(FirestoreCollections.householdMainList)
            .collection(FirestoreCollections.householdListItems)
            .doc('r1');
        await rowRef.set(row.toFirestore());
        final repo = FirebaseHouseholdShoppingRepository(
          _hid,
          currentUserId: () => _b,
          currentUserDisplayName: () => 'Namn $_b',
          firestore: offline,
        );
        await repo.watch().first;

        await repo.update(row.copyWith(bought: true));

        expect(offline.transactionsTried, 1);
        final data = (await rowRef.get()).data();
        expect(data!['bought'], isTrue);
        expect(data['purchasedByUserId'], _b);
        expect(repo.tookTick('r1'), isTrue);
      });
    });

    test('a transaction failure other than no connection is not swallowed', () {
      final broken = _OfflineTransactions(code: 'permission-denied');
      return withClock(Clock.fixed(_now), () async {
        final row = _item('r1', addedBy: _a);
        await broken
            .collection(FirestoreCollections.households)
            .doc(_hid)
            .collection(FirestoreCollections.householdLists)
            .doc(FirestoreCollections.householdMainList)
            .collection(FirestoreCollections.householdListItems)
            .doc('r1')
            .set(row.toFirestore());
        final repo = FirebaseHouseholdShoppingRepository(
          _hid,
          currentUserId: () => _b,
          currentUserDisplayName: () => 'Namn $_b',
          firestore: broken,
        );
        await repo.watch().first;

        await expectLater(
          repo.update(row.copyWith(bought: true)),
          throwsA(
            isA<FirebaseException>().having(
              (e) => e.code,
              'code',
              'permission-denied',
            ),
          ),
        );
      });
    });
  });
}

/// A Firestore whose transactions fail as they do with no connection, while
/// plain writes go through (in production they wait in Firestore's queue).
class _OfflineTransactions extends FakeFirebaseFirestore {
  _OfflineTransactions({this.code = 'unavailable'});

  final String code;
  int transactionsTried = 0;

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    transactionsTried++;
    throw FirebaseException(plugin: 'cloud_firestore', code: code);
  }
}
