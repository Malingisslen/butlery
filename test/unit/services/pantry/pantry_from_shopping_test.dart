// claude:large-file-ok — one suite for ShoppingCheckoffPantryService: the dedup rules and the per-visit listener share the serve() harness (BUT-2558).
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/shopping/shopping_checkoff_pantry_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../../test_support/pantry_receipts.dart';

class MockPantryService extends Mock implements PantryService {}

class MockUserService extends Mock implements UserService {}

UserProfile _profile({required bool autoAdd, bool prompted = false}) =>
    UserProfile(
      uid: 'u1',
      displayName: 'Test',
      email: 't@example.com',
      joinedAt: DateTime(2024, 1, 1),
      lastActiveAt: DateTime(2024, 1, 1),
      autoAddBoughtToPantry: autoAdd,
      pantryAutoAddPrompted: prompted,
    );

/// One row in the receipt: [itemId] got [amount] more, or was [created] with
/// it.
Matcher _receipt(String itemId, double amount, {bool created = false}) =>
    isA<PantryCheckoffReceipt>().having(
      (r) => [for (final c in r.rows) (c.itemId, c.amount, c.before == null)],
      'rows',
      [(itemId, amount, created)],
    );

PantryItem _pantryItem({
  required String name,
  required double? qty,
  String unit = 'st',
  String? ingredientId,
}) => PantryItem(
  id: 'p_$name',
  ingredientName: name,
  ingredientId: ingredientId,
  quantity: qty,
  unit: unit,
  location: PantryLocation.pantry,
  // Bought yesterday: older fresh food is replaced rather than grown.
  addedAt: clock.now().subtract(const Duration(days: 1)),
);

UnifiedShoppingItem _shoppingItem({
  required String name,
  double amount = 1,
  String unit = 'st',
  bool bought = true,
}) =>
    UnifiedShoppingItem(name: name, amount: amount, unit: unit, bought: bought);

void main() {
  late MockPantryService pantry;
  late MockUserService users;
  late ShoppingCheckoffPantryService service;
  late List<StreamController<PantrySnapshot>> controllers;
  late List<PantryRowChange> written;

  /// The single row written since the last call.
  PantryRowChange oneRowWritten() {
    final row = written.single;
    written.clear();
    return row;
  }

  /// The row was grown by [amount] as a relative change, never as a total
  /// computed on this device (P5-U28).
  void expectGrown(PantryRowChange row, double amount) {
    expect(row.amount, amount);
    expect(row.changes['quantity'], isA<FieldValue>());
    expect(row.after!.quantity, (row.before!.quantity ?? 0) + amount);
  }

  StreamController<PantrySnapshot> serve(
    List<PantryItem> items, {
    String userId = 'u1',
    bool fromCache = false,
  }) {
    final c = StreamController<PantrySnapshot>();
    controllers.add(c);
    c.add((items: items, fromCache: fromCache));
    when(
      () => pantry.watchAllWithSource(userId),
    ).thenAnswer((_) => c.stream);
    return c;
  }

  setUpAll(() {
    registerFallbackValue(_pantryItem(name: 'fallback', qty: 1));
    registerFallbackValue(_shoppingItem(name: 'fallback'));
    registerFallbackValue(createdReceipt());
  });

  setUp(() {
    controllers = [];
    pantry = MockPantryService();
    users = MockUserService();
    service = ShoppingCheckoffPantryService(
      pantryService: pantry,
      userService: users,
    );
    written = [];
    when(() => pantry.writeRows(any(), any())).thenAnswer((inv) async {
      written.addAll(inv.positionalArguments[1] as List<PantryRowChange>);
    });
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
    ).thenAnswer((_) async => _pantryItem(name: 'added', qty: 1));
  });

  tearDown(() async {
    await service.dispose();
    for (final c in controllers) {
      unawaited(c.close());
    }
  });

  group('ShoppingCheckoffPantryService.onItemCheckedOff (BUT-1050)', () {
    test('aggregates quantity into a matching pantry item instead of adding a '
        'duplicate (dedup)', () async {
      // Intent: checking off an item already in the pantry (same name + unit)
      // must NOT create a second entry — it grows the existing one's quantity.
      when(() => users.currentUserProfile).thenReturn(_profile(autoAdd: true));
      serve([_pantryItem(name: 'Mjölk', qty: 2, unit: 'l')]);

      await service.onItemCheckedOff(
        'u1',
        // Different case + a bought amount of 3 — must match 'Mjölk'/'l'.
        _shoppingItem(name: 'mjölk', amount: 3, unit: 'l'),
        wasBought: false,
      );

      final row = oneRowWritten();
      expect(row.before!.ingredientName, 'Mjölk');
      expectGrown(row, 3);
      verifyNever(
        () => pantry.addFromShoppingItem(
          any(),
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      );
    });

    test('a bought plain name grows the prepared pantry row', () async {
      when(() => users.currentUserProfile).thenReturn(_profile(autoAdd: true));
      serve([_pantryItem(name: 'hackad lök', qty: 2)]);

      await service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'lök', amount: 3),
        wasBought: false,
      );

      expectGrown(oneRowWritten(), 3);
      verifyNever(
        () => pantry.addFromShoppingItem(
          any(),
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      );
    });

    test('a bought row grows the pantry row of the same registry entry, '
        'whatever its name', () async {
      when(() => users.currentUserProfile).thenReturn(_profile(autoAdd: true));
      serve([_pantryItem(name: 'lök', qty: 2, ingredientId: 'onion')]);

      await service.onItemCheckedOff(
        'u1',
        UnifiedShoppingItem(
          name: 'rödlök',
          amount: 3,
          unit: 'st',
          bought: true,
          ingredientId: 'onion',
        ),
        wasBought: false,
      );

      expectGrown(oneRowWritten(), 3);
      verifyNever(
        () => pantry.addFromShoppingItem(
          any(),
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      );
    });

    // BUT-2639: the list writes the cleaned name, the pantry keeps what was
    // typed, and "3 ägg" has no unit where the pantry says "st".
    for (final (pantryName, pantryUnit, name, unit) in [
      ('smör, rumsvarmt', 'g', 'smör', 'g'),
      ('Svenskt Smör från Arla®', 'g', 'smör', 'g'),
      ('smör', 'g', 'smör, rumsvarmt', 'g'),
      ('citron', 'st', 'citron, finrivet skal', 'st'),
      ('vitlöksklyftor', 'st', 'vitlök', 'klyfta'),
      ('ägg', 'st', 'ägg', ''),
      ('ägg', '', 'ägg', 'st'),
    ]) {
      test('"$name" ($unit) grows the pantry row "$pantryName" '
          '($pantryUnit)', () async {
        when(
          () => users.currentUserProfile,
        ).thenReturn(_profile(autoAdd: true));
        serve([_pantryItem(name: pantryName, qty: 2, unit: pantryUnit)]);

        await service.onItemCheckedOff(
          'u1',
          _shoppingItem(name: name, amount: 3, unit: unit),
          wasBought: false,
        );

        expectGrown(oneRowWritten(), 3);
        verifyNever(
          () => pantry.addFromShoppingItem(
            any(),
            any(),
            withAmount: any(named: 'withAmount'),
          ),
        );
      });
    }

    // BUT-2491 rule 7: oil by the spoon is confirmed, not counted up.
    test('"olivolja" (msk) confirms the pantry row "olive oil" (tbsp) '
        'without adding a second one', () async {
      when(() => users.currentUserProfile).thenReturn(_profile(autoAdd: true));
      serve([_pantryItem(name: 'olive oil', qty: 2, unit: 'tbsp')]);

      await service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'olivolja', amount: 3, unit: 'msk'),
        wasBought: false,
      );

      final row = oneRowWritten();
      expect(row.itemId, 'p_olive oil');
      expect(row.changes.keys, ['addedAt']);
      expect(row.after!.quantity, 2);
      verifyNever(
        () => pantry.addFromShoppingItem(
          any(),
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      );
    });

    for (final (name, unit, withAmount) in [
      ('spiskummin', 'tsk', false),
      ('pasta', 'g', true),
    ]) {
      test('bought $name in $unit, new to the pantry, is added '
          '${withAmount ? 'with' : 'without'} its amount', () async {
        when(
          () => users.currentUserProfile,
        ).thenReturn(_profile(autoAdd: true));
        serve([]);

        await service.onItemCheckedOff(
          'u1',
          _shoppingItem(name: name, amount: 2, unit: unit),
          wasBought: false,
        );

        verify(
          () => pantry.addFromShoppingItem(
            'u1',
            any(),
            withAmount: withAmount,
          ),
        ).called(1);
      });
    }

    test('a lactose-free row never grows the ordinary one', () async {
      when(() => users.currentUserProfile).thenReturn(_profile(autoAdd: true));
      serve([
        _pantryItem(name: 'smör, rumsvarmt', qty: 2, unit: 'g'),
        _pantryItem(name: 'växtbaserat smör', qty: 2, unit: 'g'),
      ]);

      await service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'laktosfritt smör, rumsvarmt', unit: 'g'),
        wasBought: false,
      );

      verify(
        () => pantry.addFromShoppingItem(
          'u1',
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      ).called(1);
      expect(written, isEmpty);
    });

    test('fills an amount-less row whose name matches once cleaned', () async {
      when(() => users.currentUserProfile).thenReturn(_profile(autoAdd: true));
      serve([_pantryItem(name: 'smör, rumsvarmt', qty: null, unit: 'st')]);

      await service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'smör', amount: 50, unit: 'g'),
        wasBought: false,
      );

      final row = oneRowWritten();
      expectGrown(row, 50);
      expect(row.changes['unit'], 'g');
      verifyNever(
        () => pantry.addFromShoppingItem(
          any(),
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      );
    });

    test(
      'bought garlic heads do not fill an amount-less row of cloves',
      () async {
        when(
          () => users.currentUserProfile,
        ).thenReturn(_profile(autoAdd: true));
        serve([_pantryItem(name: 'vitlöksklyftor', qty: null, unit: 'st')]);

        await service.onItemCheckedOff(
          'u1',
          _shoppingItem(name: 'vitlök', amount: 2, unit: 'st'),
          wasBought: false,
        );

        verify(
          () => pantry.addFromShoppingItem(
            'u1',
            any(),
            withAmount: any(named: 'withAmount'),
          ),
        ).called(1);
        expect(written, isEmpty);
      },
    );

    test('adds a new pantry item when no matching entry exists', () async {
      when(() => users.currentUserProfile).thenReturn(_profile(autoAdd: true));
      serve([]);

      final item = _shoppingItem(name: 'Bröd', amount: 1);
      await service.onItemCheckedOff('u1', item, wasBought: false);

      verify(
        () => pantry.addFromShoppingItem(
          'u1',
          item,
          withAmount: any(named: 'withAmount'),
        ),
      ).called(1);
      expect(written, isEmpty);
    });

    test('does nothing once the person has said no', () async {
      when(
        () => users.currentUserProfile,
      ).thenReturn(_profile(autoAdd: false, prompted: true));

      final receipt = await service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'Bröd'),
        wasBought: false,
      );

      expect(receipt, isNull);
      // Gated off before any pantry I/O — proves the toggle actually gates.
      verifyNever(() => pantry.watchAllWithSource(any()));
      verifyNever(
        () => pantry.addFromShoppingItem(
          any(),
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      );
      verifyNever(() => pantry.writeRows(any(), any()));
    });

    test('a person who was never asked gets the item in the pantry '
        '(on from the start)', () async {
      when(
        () => users.currentUserProfile,
      ).thenReturn(_profile(autoAdd: false, prompted: false));
      serve([]);
      final item = _shoppingItem(name: 'Bröd', amount: 2);

      final receipt = await service.onItemCheckedOff(
        'u1',
        item,
        wasBought: false,
      );

      verify(
        () => pantry.addFromShoppingItem(
          'u1',
          item,
          withAmount: any(named: 'withAmount'),
        ),
      ).called(1);
      expect(receipt, _receipt('p_added', 1, created: true));
    });

    test('growing a row returns a receipt for the bought amount on that '
        'row', () async {
      when(() => users.currentUserProfile).thenReturn(_profile(autoAdd: true));
      serve([_pantryItem(name: 'Mjölk', qty: 2, unit: 'l')]);

      final receipt = await service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'Mjölk', amount: 3, unit: 'l'),
        wasBought: false,
      );

      expect(receipt, _receipt('p_Mjölk', 3));
    });

    test('a refused quantity write returns no receipt, so Ångra is not '
        'offered for something that was never added', () async {
      when(() => users.currentUserProfile).thenReturn(_profile(autoAdd: true));
      when(
        () => pantry.writeRows(any(), any()),
      ).thenAnswer((_) async => throw StateError('refused'));
      serve([_pantryItem(name: 'Mjölk', qty: 2, unit: 'l')]);

      await expectLater(
        service.onItemCheckedOff(
          'u1',
          _shoppingItem(name: 'Mjölk', unit: 'l'),
          wasBought: false,
        ),
        throwsA(isA<StateError>()),
      );
      verifyNever(() => pantry.receiptFor(any(), any()));
    });

    test(
      'does nothing when re-toggling an already-bought item (wasBought=true)',
      () async {
        when(
          () => users.currentUserProfile,
        ).thenReturn(_profile(autoAdd: true));

        await service.onItemCheckedOff(
          'u1',
          _shoppingItem(name: 'Bröd', bought: true),
          wasBought: true,
        );

        // Only a genuine false→true checkoff may fire — a re-toggle is a no-op.
        verifyNever(() => pantry.watchAllWithSource(any()));
        verifyNever(
          () => pantry.addFromShoppingItem(
            any(),
            any(),
            withAmount: any(named: 'withAmount'),
          ),
        );
      },
    );

    test('adds a new item when name matches but unit differs — unit mismatch '
        'must NOT aggregate', () async {
      // Intent: the dedup predicate requires BOTH name (case-insensitive) AND
      // unit to match. A unit mismatch (e.g. pantry has "Mjölk l", we bought
      // "Mjölk dl") must route to addFromShoppingItem, not updateItem.
      // Dropping the unit check from the predicate would make this fail.
      when(() => users.currentUserProfile).thenReturn(_profile(autoAdd: true));
      serve([_pantryItem(name: 'Mjölk', qty: 2, unit: 'l')]);

      final item = _shoppingItem(name: 'Mjölk', amount: 1, unit: 'dl');
      await service.onItemCheckedOff('u1', item, wasBought: false);

      verify(
        () => pantry.addFromShoppingItem(
          'u1',
          item,
          withAmount: any(named: 'withAmount'),
        ),
      ).called(1);
      expect(written, isEmpty);
    });

    test('aggregates into a pantry row whose unit is a long spelling of the '
        'bought unit', () async {
      // Intent: shopping rows carry the short form ("msk") while older pantry
      // rows keep what the user typed ("matsked"). They are one unit, so the
      // purchase grows the existing row instead of creating a second one.
      when(() => users.currentUserProfile).thenReturn(_profile(autoAdd: true));
      serve([_pantryItem(name: 'Grädde', qty: 4, unit: 'matsked')]);

      await service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'grädde', amount: 2, unit: 'msk'),
        wasBought: false,
      );

      final row = oneRowWritten();
      expectGrown(row, 2);
      expect(row.after!.unit, 'matsked');
      expect(row.changes.containsKey('unit'), isFalse);
      verifyNever(
        () => pantry.addFromShoppingItem(
          any(),
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      );
    });

    test('does nothing when user profile is null (not yet loaded)', () async {
      // Intent: the null-profile guard must fire before any pantry I/O, just
      // like the preference-OFF guard. Ensures the service doesn't crash or
      // write when called before the profile stream has arrived.
      when(() => users.currentUserProfile).thenReturn(null);

      await service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'Bröd'),
        wasBought: false,
      );

      verifyNever(() => pantry.watchAllWithSource(any()));
      verifyNever(
        () => pantry.addFromShoppingItem(
          any(),
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      );
      verifyNever(() => pantry.writeRows(any(), any()));
    });
  });

  // Q5-02 = A (produktbeslut 2026-09-24): buying something the pantry has as
  // "har hemma" (no amount) gives that row the bought amount.
  group('a pantry row without an amount (Q5-02)', () {
    PantryItem atHome({String unit = 'st'}) => PantryItem(
      id: 'p_agg',
      ingredientName: 'Ägg',
      quantity: null,
      unit: unit,
      location: PantryLocation.fridge,
      addedAt: clock.now().subtract(const Duration(days: 1)),
    );

    setUp(() {
      when(() => users.currentUserProfile).thenReturn(_profile(autoAdd: true));
    });

    test('filling the row returns a receipt for that row', () async {
      serve([atHome()]);

      final receipt = await service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'ägg', amount: 12),
        wasBought: false,
      );

      expect(receipt, _receipt('p_agg', 12));
    });

    test('a refused fill returns no receipt', () async {
      when(
        () => pantry.writeRows(any(), any()),
      ).thenAnswer((_) async => throw StateError('refused'));
      serve([atHome()]);

      await expectLater(
        service.onItemCheckedOff(
          'u1',
          _shoppingItem(name: 'ägg', amount: 12),
          wasBought: false,
        ),
        throwsA(isA<StateError>()),
      );
      verifyNever(() => pantry.receiptFor(any(), any()));
    });

    // Sent relatively: two purchases landing on one
    // "har hemma" row at once add up, none overwrites the other.
    test('takes the bought amount', () async {
      final row = atHome();
      serve([row]);

      await service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'ägg', amount: 12),
        wasBought: false,
      );

      final change = oneRowWritten();
      expect(change.before, same(row));
      expectGrown(change, 12);
      verifyNever(
        () => pantry.addFromShoppingItem(
          any(),
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      );
    });

    test('takes the bought unit when the row had another one', () async {
      final row = atHome(unit: '');
      serve([row]);

      await service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'Ägg', amount: 6, unit: 'st'),
        wasBought: false,
      );

      final change = oneRowWritten();
      expectGrown(change, 6);
      expect(change.changes['unit'], 'st');
      verifyNever(
        () => pantry.addFromShoppingItem(
          any(),
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      );
    });

    // BUT-2491: the purchase still says when the item was last bought.
    test('a bought item without an amount leaves "har hemma" without one and '
        'writes only when it was bought', () async {
      serve([atHome()]);

      await service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'Ägg', amount: 0),
        wasBought: false,
      );

      final change = oneRowWritten();
      expect(change.changes.keys, ['addedAt']);
      expect(change.after!.quantity, isNull);
      verifyNever(
        () => pantry.addFromShoppingItem(
          any(),
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      );
    });

    test('a pantry listener that fails before its first snapshot adds '
        'nothing: the throw reaches the caller and no duplicate row is '
        'written', () async {
      when(() => pantry.watchAllWithSource('u1')).thenAnswer(
        (_) => Stream<PantrySnapshot>.error(StateError('read')),
      );

      await expectLater(
        service.onItemCheckedOff(
          'u1',
          _shoppingItem(name: 'Mjölk'),
          wasBought: false,
        ),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', 'read'),
        ),
      );

      verifyNever(
        () => pantry.addFromShoppingItem(
          any(),
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      );
      verifyNever(() => pantry.writeRows(any(), any()));
    });
  });

  // BUT-2558: a shopping trip reads the pantry once, through a listener.
  group('one pantry listener per shopping visit (BUT-2558)', () {
    setUp(() {
      when(() => users.currentUserProfile).thenReturn(_profile(autoAdd: true));
      when(
        () => pantry.addFromShoppingItem(
          any(),
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      ).thenAnswer((
        inv,
      ) async {
        final item = inv.positionalArguments[1] as UnifiedShoppingItem;
        return _pantryItem(name: item.name, qty: item.amount, unit: item.unit);
      });
    });

    test('ten check-offs open one listener and never call getAll', () async {
      serve([]);

      for (var i = 0; i < 10; i++) {
        await service.onItemCheckedOff(
          'u1',
          _shoppingItem(name: 'Vara$i'),
          wasBought: false,
        );
      }

      verify(() => pantry.watchAllWithSource('u1')).called(1);
      verifyNever(() => pantry.getAll(any()));
      verify(
        () => pantry.addFromShoppingItem(
          'u1',
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      ).called(10);
    });

    test('a cache snapshot is followed by the server one: the server copy '
        'decides', () {
      fakeAsync((async) {
        // Built inside the fake zone: its check-off queue must schedule its
        // microtasks there.
        service = ShoppingCheckoffPantryService(
          pantryService: pantry,
          userService: users,
        );
        final c = serve([], fromCache: true);

        service.onItemCheckedOff(
          'u1',
          _shoppingItem(name: 'Mjölk', amount: 3, unit: 'l'),
          wasBought: false,
        );
        async.flushMicrotasks();
        // Waiting: the cache lacks the row another device added.
        verifyNever(
          () => pantry.addFromShoppingItem(
            any(),
            any(),
            withAmount: any(named: 'withAmount'),
          ),
        );

        c.add((
          items: [_pantryItem(name: 'Mjölk', qty: 2, unit: 'l')],
          fromCache: false,
        ));
        async.flushMicrotasks();

        expectGrown(oneRowWritten(), 3);
        verifyNever(
          () => pantry.addFromShoppingItem(
            any(),
            any(),
            withAmount: any(named: 'withAmount'),
          ),
        );
      });
    });

    test('only a cache snapshot is used once the server wait is over', () {
      fakeAsync((async) {
        // Built inside the fake zone: its check-off queue must schedule its
        // microtasks there.
        service = ShoppingCheckoffPantryService(
          pantryService: pantry,
          userService: users,
        );
        serve([_pantryItem(name: 'Mjölk', qty: 2, unit: 'l')], fromCache: true);

        service.onItemCheckedOff(
          'u1',
          _shoppingItem(name: 'Mjölk', amount: 3, unit: 'l'),
          wasBought: false,
        );
        async.elapse(
          ShoppingCheckoffPantryService.serverWait -
              const Duration(milliseconds: 1),
        );
        verifyNever(() => pantry.writeRows(any(), any()));

        async.elapse(const Duration(milliseconds: 1));
        async.flushMicrotasks();

        expectGrown(oneRowWritten(), 3);
        verifyNever(
          () => pantry.addFromShoppingItem(
            any(),
            any(),
            withAmount: any(named: 'withAmount'),
          ),
        );
      });
    });

    test('two quick check-offs of the same new item add one row and then '
        'grow it', () async {
      serve([]);
      final item = _shoppingItem(name: 'Bröd');

      // Neither is awaited before the other starts.
      final first = service.onItemCheckedOff('u1', item, wasBought: false);
      final second = service.onItemCheckedOff('u1', item, wasBought: false);
      await Future.wait([first, second]);

      verify(
        () => pantry.addFromShoppingItem(
          'u1',
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      ).called(1);
      expectGrown(oneRowWritten(), 1);
    });

    test('a refused quantity write leaves the copy unknown: the next '
        'check-off opens a new listener', () async {
      when(
        () => pantry.writeRows(any(), any()),
      ).thenAnswer((_) async => throw StateError('refused'));
      final snapshot = (
        items: [_pantryItem(name: 'Mjölk', qty: 2, unit: 'l')],
        fromCache: false,
      );
      when(
        () => pantry.watchAllWithSource('u1'),
      ).thenAnswer((_) => Stream.value(snapshot));
      final item = _shoppingItem(name: 'Mjölk', unit: 'l');

      for (var i = 0; i < 2; i++) {
        await expectLater(
          service.onItemCheckedOff('u1', item, wasBought: false),
          throwsA(isA<StateError>()),
        );
      }

      verify(() => pantry.watchAllWithSource('u1')).called(2);
    });

    test('a successful write grows the local copy, so the next check-off '
        'keeps adding to the same row', () async {
      serve([_pantryItem(name: 'Mjölk', qty: 2, unit: 'l')]);
      final item = _shoppingItem(name: 'Mjölk', unit: 'l');

      await service.onItemCheckedOff('u1', item, wasBought: false);
      await service.onItemCheckedOff('u1', item, wasBought: false);

      expect([for (final r in written) r.amount], [1, 1]);
      // The second one is counted on top of the first.
      expect(written.last.after!.quantity, 4);
      verifyNever(
        () => pantry.addFromShoppingItem(
          any(),
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      );
    });

    test('a row a later snapshot removed is not matched', () async {
      final c = serve([_pantryItem(name: 'Mjölk', qty: 2, unit: 'l')]);
      await service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'Bröd'),
        wasBought: false,
      );
      c.add((items: <PantryItem>[], fromCache: false));
      await pumpEventQueue();

      await service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'Mjölk', unit: 'l'),
        wasBought: false,
      );

      verifyNever(() => pantry.writeRows(any(), any()));
      verify(
        () => pantry.addFromShoppingItem(
          'u1',
          any(
            that: isA<UnifiedShoppingItem>().having(
              (i) => i.name,
              'name',
              'Mjölk',
            ),
          ),
          withAmount: any(named: 'withAmount'),
        ),
      ).called(1);
    });

    test('another user gets a listener of their own', () async {
      final first = serve([], userId: 'u1');
      serve([], userId: 'u2');

      await service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'Bröd'),
        wasBought: false,
      );
      await service.onItemCheckedOff(
        'u2',
        _shoppingItem(name: 'Bröd'),
        wasBought: false,
      );

      verify(() => pantry.watchAllWithSource('u1')).called(1);
      verify(() => pantry.watchAllWithSource('u2')).called(1);
      expect(first.hasListener, isFalse);
    });

    test('the listener closes after ten minutes without a check-off', () {
      fakeAsync((async) {
        // Built inside the fake zone: its check-off queue must schedule its
        // microtasks there.
        service = ShoppingCheckoffPantryService(
          pantryService: pantry,
          userService: users,
        );
        final c = serve([]);
        service.onItemCheckedOff(
          'u1',
          _shoppingItem(name: 'Bröd'),
          wasBought: false,
        );
        async.flushMicrotasks();
        expect(c.hasListener, isTrue);

        async.elapse(
          ShoppingCheckoffPantryService.visitIdle - const Duration(seconds: 1),
        );
        async.flushMicrotasks();
        expect(c.hasListener, isTrue);

        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
        expect(c.hasListener, isFalse);
      });
    });

    test('dispose closes the listener', () async {
      final c = serve([]);
      await service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'Bröd'),
        wasBought: false,
      );
      expect(c.hasListener, isTrue);

      await service.dispose();

      expect(c.hasListener, isFalse);
    });

    test(
      'dispose fails a check-off still waiting for the first copy',
      () async {
        final silent = StreamController<PantrySnapshot>();
        controllers.add(silent);
        when(
          () => pantry.watchAllWithSource('u1'),
        ).thenAnswer((_) => silent.stream);

        final pending = service.onItemCheckedOff(
          'u1',
          _shoppingItem(name: 'Bröd'),
          wasBought: false,
        );
        await Future<void>.delayed(Duration.zero);
        expect(silent.hasListener, isTrue);

        await service.dispose();

        await expectLater(
          pending,
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              'Pantry listener closed',
            ),
          ),
        );
        verifyNever(
          () => pantry.addFromShoppingItem(
            any(),
            any(),
            withAmount: any(named: 'withAmount'),
          ),
        );
      },
    );

    test('a failed add reaches the caller, and the next check-off opens a new '
        'listener and still runs', () async {
      serve([]);
      when(
        () => pantry.addFromShoppingItem(
          any(),
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      ).thenThrow(StateError('write'));

      await expectLater(
        service.onItemCheckedOff(
          'u1',
          _shoppingItem(name: 'Bröd'),
          wasBought: false,
        ),
        throwsA(isA<StateError>()),
      );

      serve([]);
      when(
        () => pantry.addFromShoppingItem(
          any(),
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      ).thenAnswer((_) async => _pantryItem(name: 'Ost', qty: 1));
      await service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'Ost'),
        wasBought: false,
      );

      verify(() => pantry.watchAllWithSource('u1')).called(2);
      verify(
        () => pantry.addFromShoppingItem(
          any(),
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      ).called(2);
    });
  });

  group('takeBack (Ångra, H-39)', () {
    final receipt = createdReceipt();

    setUp(() {
      when(() => users.currentUserProfile).thenReturn(_profile(autoAdd: true));
      when(
        () => pantry.takeBackCheckoff(any(), any()),
      ).thenAnswer((_) async {});
    });

    test('waits for a check-off still in the queue, takes back the receipt '
        'and drops the kept pantry copy', () async {
      final c = serve([]);
      final added = Completer<PantryItem>();
      when(
        () => pantry.addFromShoppingItem(
          any(),
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      ).thenAnswer((_) => added.future);

      final checkOff = service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'Bröd'),
        wasBought: false,
      );
      final undo = service.takeBack('u1', receipt);
      await pumpEventQueue();
      verifyNever(() => pantry.takeBackCheckoff(any(), any()));

      added.complete(_pantryItem(name: 'added', qty: 1));
      await Future.wait([checkOff, undo]);

      verify(() => pantry.takeBackCheckoff('u1', receipt)).called(1);
      expect(c.hasListener, isFalse);
    });

    test('a refused take-back reaches the caller and the queue still runs the '
        'next check-off', () async {
      when(
        () => pantry.takeBackCheckoff(any(), any()),
      ).thenAnswer((_) async => throw const PantryRowChangedByOtherException());

      await expectLater(
        service.takeBack('u1', receipt),
        throwsA(isA<PantryRowChangedByOtherException>()),
      );

      serve([]);
      await service.onItemCheckedOff(
        'u1',
        _shoppingItem(name: 'Ost'),
        wasBought: false,
      );
      verify(
        () => pantry.addFromShoppingItem(
          'u1',
          any(),
          withAmount: any(named: 'withAmount'),
        ),
      ).called(1);
    });
  });
}
