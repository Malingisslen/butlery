/// BUT-2491: "Har hemma" on a list row, and its Ångra.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';
import 'package:butlery/services/analytics/trackers/shopping_events_tracker.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/shopping/shopping_checkoff_pantry_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';

import '../../infrastructure/factories/shopping_list_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/pantry_receipts.dart';
import '../../test_support/pantry_age_rows.dart';

class _Checkoff extends Mock implements ShoppingCheckoffPantryService {}

class _Analytics extends Mock implements AnalyticsService {}

class _Tracker extends Mock implements ShoppingEventsTracker {}

const _me = 'test-user-123';
const _listId = 'list-1';

void main() {
  late MockUnifiedShoppingService shopping;
  late _Checkoff checkoff;
  late _Tracker tracker;
  late FakePermissionService permissions;
  late UnifiedShoppingViewModel viewModel;

  final row = ShoppingListFactory.buildItem(id: 'i1', name: 'mjölk');
  final boughtRow = ShoppingListFactory.buildItem(
    id: 'i2',
    name: 'ägg',
    bought: true,
  );

  setUpAll(() {
    ServiceLocator.initialize(DIContainer());
    registerFallbackValue(row);
    registerFallbackValue(createdReceipt());
  });

  void seed(ListType type, {String id = _listId}) {
    final list = ShoppingListFactory.build(
      id: id,
      ownerId: _me,
      type: type,
      items: [row, boughtRow],
    );
    shopping.setShoppingState(
      lists: [list],
      personalLists: [list],
      activeListId: id,
      isInitialized: true,
      currentUserId: _me,
    );
  }

  setUp(() async {
    await GetIt.instance.reset();
    shopping = MockUnifiedShoppingService();
    permissions = FakePermissionService()
      ..setPermissionState(
        currentUserId: _me,
        isAuthenticated: true,
        defaultHasPermission: true,
      );
    checkoff = _Checkoff();
    tracker = _Tracker();
    final analytics = _Analytics();
    when(() => analytics.shopping).thenReturn(tracker);
    when(
      () => tracker.logPantryHaveAtHomeTapped(
        inPantry: any(named: 'inPantry'),
        age: any(named: 'age'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => checkoff.haveAtHome(
        any(),
        any(),
        rows: any(named: 'rows'),
      ),
    ).thenAnswer((_) async => createdReceipt());
    when(() => checkoff.takeBack(any(), any())).thenAnswer((_) async {});
    when(
      () => shopping.removeItemsFrom(any(), any()),
    ).thenAnswer((_) async => true);
    when(
      () => shopping.restoreItemsTo(any(), any()),
    ).thenAnswer((_) async => true);
    GetIt.instance
      ..registerSingleton<UnifiedShoppingService>(shopping)
      ..registerSingleton<PermissionService>(permissions)
      ..registerSingleton<ShoppingCheckoffPantryService>(checkoff)
      ..registerSingleton<AnalyticsService>(analytics);
    seed(ListType.personal);
    viewModel = UnifiedShoppingViewModel();
  });

  tearDown(() async {
    viewModel.dispose();
    await GetIt.instance.reset();
  });

  for (final (type, id) in [
    (ListType.personal, _listId),
    (ListType.household, UnifiedShoppingList.householdListId),
  ]) {
    test('on a ${type.name} list the pantry is written first, then the row '
        'leaves the list', () async {
      seed(type, id: id);

      final marked = await viewModel.markAtHome('i1');

      expect(marked!.item, row);
      expect(marked.listId, id);
      final sent = verifyInOrder([
        () => checkoff.haveAtHome(_me, row, rows: captureAny(named: 'rows')),
        () => shopping.removeItemsFrom(id, ['i1']),
      ]).captured;
      expect(sent.first.single, [row, boughtRow]);
    });
  }

  test('the rows sent along are those of the list the row is on, not of the '
      'open one', () async {
    final other = ShoppingListFactory.build(
      id: 'other',
      ownerId: _me,
      type: ListType.personal,
      items: [ShoppingListFactory.buildItem(id: 'o1', name: 'lax')],
    );
    final list = ShoppingListFactory.build(
      id: _listId,
      ownerId: _me,
      type: ListType.personal,
      items: [row, boughtRow],
    );
    shopping.setShoppingState(
      lists: [other, list],
      personalLists: [other, list],
      activeListId: 'other',
      isInitialized: true,
      currentUserId: _me,
    );

    await viewModel.markAtHome('i1', listId: _listId);

    final sent = verify(
      () => checkoff.haveAtHome(_me, row, rows: captureAny(named: 'rows')),
    ).captured;
    expect(sent.single, [row, boughtRow]);
  });

  test('refused on a list shared with others: nothing is written', () async {
    seed(ListType.collaborative);

    expect(await viewModel.markAtHome('i1'), isNull);

    verifyNever(
      () => checkoff.haveAtHome(
        any(),
        any(),
        rows: any(named: 'rows'),
      ),
    );
    verifyNever(() => shopping.removeItemsFrom(any(), any()));
  });

  test('refused on a bought row', () async {
    expect(await viewModel.markAtHome('i2'), isNull);

    verifyNever(
      () => checkoff.haveAtHome(
        any(),
        any(),
        rows: any(named: 'rows'),
      ),
    );
  });

  test('refused when the list cannot be edited', () async {
    permissions.setPermissionState(
      currentUserId: _me,
      isAuthenticated: true,
      defaultHasPermission: false,
    );

    expect(await viewModel.markAtHome('i1'), isNull);

    verifyNever(
      () => checkoff.haveAtHome(
        any(),
        any(),
        rows: any(named: 'rows'),
      ),
    );
  });

  test('a pantry that cannot be written leaves the row on the list', () async {
    when(
      () => checkoff.haveAtHome(
        any(),
        any(),
        rows: any(named: 'rows'),
      ),
    ).thenAnswer((_) async => throw StateError('refused'));

    expect(await viewModel.markAtHome('i1'), isNull);

    verifyNever(() => shopping.removeItemsFrom(any(), any()));
  });

  test('a row that cannot be removed takes the pantry back', () async {
    final receipt = createdReceipt();
    when(
      () => checkoff.haveAtHome(
        any(),
        any(),
        rows: any(named: 'rows'),
      ),
    ).thenAnswer((_) async => receipt);
    when(
      () => shopping.removeItemsFrom(any(), any()),
    ).thenAnswer((_) async => false);

    expect(await viewModel.markAtHome('i1'), isNull);

    verify(() => checkoff.takeBack(_me, receipt)).called(1);
    verifyNever(
      () => tracker.logPantryHaveAtHomeTapped(
        inPantry: any(named: 'inPantry'),
        age: any(named: 'age'),
      ),
    );
  });

  test(
    'an item that was not in the pantry is measured without an age',
    () async {
      await viewModel.markAtHome('i1');

      verify(
        () => tracker.logPantryHaveAtHomeTapped(inPantry: false, age: null),
      ).called(1);
    },
  );

  test(
    'an item that was there is measured with the age it had before',
    () async {
      final before = agedRow('mjölk', daysAgo: 9);
      when(
        () => checkoff.haveAtHome(
          any(),
          any(),
          rows: any(named: 'rows'),
        ),
      ).thenAnswer(
        (_) async => PantryCheckoffReceipt([
          PantryRowChange.changed(
            before,
            before.copyWith(addedAt: kPantryNow),
            changes: const {},
          ),
        ]),
      );

      await withClock(
        Clock.fixed(kPantryNow),
        () => viewModel.markAtHome('i1'),
      );

      verify(
        () => tracker.logPantryHaveAtHomeTapped(inPantry: true, age: '6-14'),
      ).called(1);
    },
  );

  group('Ångra', () {
    final receipt = createdReceipt();
    final MarkedAtHome marked = (item: row, listId: _listId, receipt: receipt);

    test('puts the row back and takes the pantry back', () async {
      expect(
        await viewModel.undoMarkAtHome(marked),
        PantryUndoOutcome.done,
      );

      verify(() => shopping.restoreItemsTo(_listId, [row])).called(1);
      verify(() => checkoff.takeBack(_me, receipt)).called(1);
    });

    for (final (error, outcome) in [
      (
        const PantryRowChangedByOtherException(),
        PantryUndoOutcome.changedByOther,
      ),
      (StateError('refused'), PantryUndoOutcome.failed),
    ]) {
      test('the row comes back when the pantry refuses, and it is said: '
          '${outcome.name}', () async {
        when(
          () => checkoff.takeBack(any(), any()),
        ).thenAnswer((_) async => throw error);

        expect(await viewModel.undoMarkAtHome(marked), outcome);

        verify(() => shopping.restoreItemsTo(_listId, [row])).called(1);
      });
    }

    test('a row that cannot be put back is a failure, and the pantry is still '
        'taken back', () async {
      when(
        () => shopping.restoreItemsTo(any(), any()),
      ).thenAnswer((_) async => false);

      expect(
        await viewModel.undoMarkAtHome(marked),
        PantryUndoOutcome.failed,
      );

      verify(() => checkoff.takeBack(_me, receipt)).called(1);
    });

    test('a row that cannot be put back is a failure also when someone else '
        'changed the pantry', () async {
      when(
        () => shopping.restoreItemsTo(any(), any()),
      ).thenAnswer((_) async => false);
      when(() => checkoff.takeBack(any(), any())).thenAnswer(
        (_) async => throw const PantryRowChangedByOtherException(),
      );

      expect(
        await viewModel.undoMarkAtHome(marked),
        PantryUndoOutcome.failed,
      );
    });
  });
}
