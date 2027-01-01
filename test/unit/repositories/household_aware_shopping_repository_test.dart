/// The shopping service's one repository: the household's list goes to the
/// household's repository, other lists to the person's own (del 4).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/unified/shopping_row_snapshot.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/firebase/household_shopping_repository.dart';
import 'package:butlery/repositories/household_aware_shopping_repository.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart';

class _MockOwn extends Mock implements ShoppingRepository {}

class _MockHousehold extends Mock
    implements FirebaseHouseholdShoppingRepository {}

const _household = UnifiedShoppingList.householdListId;
const _personal = 'personal-1';

UnifiedShoppingItem _row(String id) =>
    UnifiedShoppingItem(id: id, name: 'Mjölk', amount: 1);

UnifiedShoppingList _list(String id, {String owner = 'u1'}) =>
    UnifiedShoppingList(
      id: id,
      name: 'Lista',
      ownerId: owner,
      ownerDisplayName: 'U',
    );

void main() {
  late _MockOwn own;
  late _MockHousehold household;
  late HouseholdAwareShoppingRepository router;

  setUpAll(() {
    registerFallbackValue(_row('fallback'));
    registerFallbackValue(_list('fallback'));
    registerFallbackValue(<UnifiedShoppingItem>[]);
    registerFallbackValue(MembershipWriteIntent.ordinary);
    registerFallbackValue(const PersonalMergeRequest(sync: _noWrite));
    registerFallbackValue(
      ShoppingRowSnapshot(
        id: 'x',
        name: 'x',
        amount: 1,
        unit: '',
        category: 'other',
        at: DateTime.utc(2026),
      ),
    );
  });

  setUp(() {
    own = _MockOwn();
    household = _MockHousehold();
    when(() => household.householdId).thenReturn('hh1');
    router = HouseholdAwareShoppingRepository(
      own: own,
      household: (_) => household,
    );
  });

  group('row writes', () {
    test('add, batch add, update, batch update and removals of the household '
        'list reach the household repository and never the own one', () async {
      when(() => household.add(any())).thenAnswer((_) async {});
      when(() => household.addBatch(any())).thenAnswer((_) async {});
      when(
        () => household.update(any(), before: any(named: 'before')),
      ).thenAnswer((_) async {});
      when(() => household.updateBatch(any())).thenAnswer((_) async {});
      when(() => household.remove(any())).thenAnswer((_) async {});
      when(() => household.removeBatch(any())).thenAnswer((_) async {});
      final before = _row('r1');

      await router.addItem(_household, _row('r1'));
      await router.addItemsBatch(_household, [_row('r2')]);
      await router.updateItem(_household, _row('r1'), before: before);
      await router.updateItemsBatch(_household, [_row('r2')]);
      await router.removeItem(_household, 'r1');
      await router.removeItemsBatch(_household, ['r1', 'r2']);

      verify(() => household.add(any())).called(1);
      verify(() => household.addBatch(any())).called(1);
      verify(() => household.update(any(), before: before)).called(1);
      verify(() => household.updateBatch(any())).called(1);
      verify(() => household.remove('r1')).called(1);
      verify(() => household.removeBatch(['r1', 'r2'])).called(1);
      verifyZeroInteractions(own);
    });

    test('the same calls for any other list reach the own repository and '
        'never the household one', () async {
      when(() => own.addItem(any(), any())).thenAnswer((_) async {});
      when(() => own.addItemsBatch(any(), any())).thenAnswer((_) async {});
      when(
        () => own.updateItem(
          any(),
          any(),
          before: any(named: 'before'),
          knownList: any(named: 'knownList'),
        ),
      ).thenAnswer((_) async {});
      when(() => own.updateItemsBatch(any(), any())).thenAnswer((_) async {});
      when(
        () => own.removeItem(any(), any(), removed: any(named: 'removed')),
      ).thenAnswer((_) async {});
      when(
        () =>
            own.removeItemsBatch(any(), any(), removed: any(named: 'removed')),
      ).thenAnswer((_) async {});

      await router.addItem(_personal, _row('r1'));
      await router.addItemsBatch(_personal, [_row('r2')]);
      await router.updateItem(_personal, _row('r1'));
      await router.updateItemsBatch(_personal, [_row('r2')]);
      await router.removeItem(_personal, 'r1');
      await router.removeItemsBatch(_personal, ['r1']);

      verify(() => own.addItem(_personal, any())).called(1);
      verify(() => own.addItemsBatch(_personal, any())).called(1);
      verify(
        () => own.updateItem(
          _personal,
          any(),
          before: any(named: 'before'),
          knownList: any(named: 'knownList'),
        ),
      ).called(1);
      verify(() => own.updateItemsBatch(_personal, any())).called(1);
      verify(
        () => own.removeItem(_personal, 'r1', removed: any(named: 'removed')),
      ).called(1);
      verify(
        () => own.removeItemsBatch(
          _personal,
          ['r1'],
          removed: any(named: 'removed'),
        ),
      ).called(1);
      verifyZeroInteractions(household);
    });

    test('a write to the household list while it is not shown throws instead '
        'of falling through to the own repository', () async {
      final hidden = HouseholdAwareShoppingRepository(
        own: own,
        household: (_) => null,
      );

      expect(() => hidden.addItem(_household, _row('r1')), throwsStateError);
      verifyZeroInteractions(own);
    });
  });

  group('restore and confirm', () {
    test('household rows have nothing to restore or confirm, and the own '
        'repository is not asked', () async {
      final snapshot = ShoppingRowSnapshot(
        id: 'r1',
        name: 'Mjölk',
        amount: 1,
        unit: '',
        category: 'other',
        at: DateTime.utc(2026),
      );

      expect(await router.restoreRemovedRow(_household, snapshot), isNull);
      expect(await router.restoreChangedRow(_household, 'r1'), isNull);
      expect(await router.confirmPersistedItemCount(_household), isNull);
      verifyZeroInteractions(own);
    });

    test('another list delegates all three and returns what the own '
        'repository answered', () async {
      final restored = _row('r1');
      final snapshot = ShoppingRowSnapshot(
        id: 'r1',
        name: 'Mjölk',
        amount: 1,
        unit: '',
        category: 'other',
        at: DateTime.utc(2026),
      );
      when(
        () => own.restoreRemovedRow(any(), any()),
      ).thenAnswer((_) async => restored);
      when(
        () => own.restoreChangedRow(any(), any()),
      ).thenAnswer((_) async => restored);
      when(
        () => own.confirmPersistedItemCount(any()),
      ).thenAnswer((_) async => 7);

      expect(await router.restoreRemovedRow(_personal, snapshot), restored);
      expect(await router.restoreChangedRow(_personal, 'r1'), restored);
      expect(await router.confirmPersistedItemCount(_personal), 7);
    });
  });

  group('list-level calls', () {
    test('update, delete, mutate and membership change throw for the '
        'household list and touch nothing', () {
      expect(() => router.update(_list(_household)), throwsUnsupportedError);
      expect(() => router.delete(_household), throwsUnsupportedError);
      expect(
        () => router.mutateCollaborativeList(_household, (live) => live),
        throwsUnsupportedError,
      );
      expect(
        () => router.updateCollaborativeListMembership(
          _list(_household),
          _list(_household),
          intent: MembershipWriteIntent.ordinary,
        ),
        throwsUnsupportedError,
      );
      verifyZeroInteractions(own);
      verifyZeroInteractions(household);
    });

    test(
      'the same calls for another list delegate to the own repository',
      () async {
        when(() => own.update(any())).thenAnswer((_) async {});
        when(() => own.delete(any())).thenAnswer((_) async {});
        when(
          () => own.mutateCollaborativeList(any(), any()),
        ).thenAnswer((_) async => _list(_personal));
        when(
          () => own.updateCollaborativeListMembership(
            any(),
            any(),
            intent: any(named: 'intent'),
          ),
        ).thenAnswer((_) async => _list(_personal));

        await router.update(_list(_personal));
        await router.delete(_personal);
        await router.mutateCollaborativeList(_personal, (live) => live);
        await router.updateCollaborativeListMembership(
          _list(_personal),
          _list(_personal),
          intent: MembershipWriteIntent.ordinary,
        );

        verify(() => own.update(any())).called(1);
        verify(() => own.delete(_personal)).called(1);
        verify(() => own.mutateCollaborativeList(_personal, any())).called(1);
        verify(
          () => own.updateCollaborativeListMembership(
            any(),
            any(),
            intent: MembershipWriteIntent.ordinary,
          ),
        ).called(1);
      },
    );
  });

  group('week merge', () {
    test('a merge into the household list goes to the household repository, '
        'never to the own applyPersonalMerge', () async {
      when(() => household.addBatch(any())).thenAnswer((_) async {});
      when(
        () => household.writeSync(
          add: any(named: 'add'),
          update: any(named: 'update'),
          remove: any(named: 'remove'),
        ),
      ).thenAnswer((_) async {});

      await router.applyPersonalMerge(
        _list(_household, owner: 'hh1'),
        const PersonalMergeRequest(
          sync: _noWrite,
          generatedForWeek: '2026-W51',
        ),
      );

      verify(
        () => household.writeSync(
          add: any(named: 'add'),
          update: any(named: 'update'),
          remove: any(named: 'remove'),
        ),
      ).called(1);
      verifyNever(() => own.applyPersonalMerge(any(), any()));
    });

    test(
      'Ångra of a household merge goes to the household repository',
      () async {
        when(() => household.removeBatch(any())).thenAnswer((_) async {});
        when(() => household.updateBatch(any())).thenAnswer((_) async {});

        await router.undoPersonalMerge(
          _list(_household, owner: 'hh1'),
          addedIds: const [],
          restore: const [],
        );

        verify(() => household.updateBatch(any())).called(1);
        verifyZeroInteractions(own);
      },
    );

    test('a merge into another list is the own repository\'s', () async {
      when(() => own.applyPersonalMerge(any(), any())).thenAnswer(
        (_) async => PersonalMergeResult(
          list: _list(_personal),
          added: const [],
          removed: const [],
          concurrentChange: false,
        ),
      );

      await router.applyPersonalMerge(
        _list(_personal),
        const PersonalMergeRequest(sync: _noWrite),
      );

      verify(() => own.applyPersonalMerge(any(), any())).called(1);
      verifyZeroInteractions(household);
    });
  });
}

PersonalMergeWrite _noWrite(List<UnifiedShoppingItem> rows) =>
    const PersonalMergeWrite();
