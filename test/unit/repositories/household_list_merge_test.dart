/// The week menu's merge into the household's one shared list, and its Ångra
/// (del 4).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/firebase/household_shopping_repository.dart';
import 'package:butlery/repositories/firebase/modules/household_list_merge.dart';
import 'package:butlery/repositories/firebase/modules/household_list_row_payload.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart';

class _MockHousehold extends Mock
    implements FirebaseHouseholdShoppingRepository {}

const _week = '2026-W51';
const _household = 'hh1';

UnifiedShoppingItem _row(
  String id, {
  String? week,
  bool bought = false,
  String? generatedFrom,
}) => UnifiedShoppingItem(
  id: id,
  name: 'Mjölk $id',
  amount: 1,
  bought: bought,
  generatedFrom: generatedFrom,
  origins: week == null
      ? null
      : ShoppingItemOrigins.of(const []).withWeek(week),
);

UnifiedShoppingList _list(
  List<UnifiedShoppingItem> items, {
  String household = _household,
}) => UnifiedShoppingList(
  id: UnifiedShoppingList.householdListId,
  name: 'Hushållet',
  ownerId: household,
  ownerDisplayName: '',
  items: items,
  type: ListType.household,
);

void main() {
  late _MockHousehold repository;

  setUpAll(() {
    registerFallbackValue(<UnifiedShoppingItem>[]);
    registerFallbackValue(<String>[]);
  });

  setUp(() {
    repository = _MockHousehold();
    when(() => repository.householdId).thenReturn(_household);
    when(() => repository.addBatch(any())).thenAnswer((_) async {});
    when(() => repository.removeBatch(any())).thenAnswer((_) async {});
    when(() => repository.updateBatch(any())).thenAnswer((_) async {});
    when(
      () => repository.writeSync(
        add: any(named: 'add'),
        update: any(named: 'update'),
        remove: any(named: 'remove'),
      ),
    ).thenAnswer((_) async {});
  });

  group('apply', () {
    test('the sync sees only the rows written for the request\'s week, not '
        'a typed row or another week\'s row', () async {
      final typed = _row('typed');
      final otherWeek = _row('old', week: '2026-W50');
      final thisWeek = _row('mine', week: _week);
      List<UnifiedShoppingItem>? seen;

      await HouseholdListMerge.apply(
        repository,
        _list([typed, otherWeek, thisWeek]),
        PersonalMergeRequest(
          generatedForWeek: _week,
          sync: (rows) {
            seen = rows;
            return const PersonalMergeWrite();
          },
        ),
      );

      expect([for (final r in seen!) r.id], ['mine']);
    });

    test('a new row gets an id every phone computes alike and carries the '
        'week', () async {
      PersonalMergeWrite sync(List<UnifiedShoppingItem> _) =>
          PersonalMergeWrite(
            add: [_row('random-uuid', generatedFrom: 'plan')],
          );
      final request = PersonalMergeRequest(
        generatedForWeek: _week,
        sync: sync,
      );

      final first = await HouseholdListMerge.apply(
        repository,
        _list(const []),
        request,
      );
      final second = await HouseholdListMerge.apply(
        repository,
        _list(const []),
        request,
      );

      final row = first.added.single;
      expect(row.id, startsWith('hh-'));
      expect(row.id, isNot('random-uuid'));
      expect(row.origins?.week, _week);
      expect(second.added.single.id, row.id);
      expect(
        row.id,
        HouseholdListRowPayload.generatedId(_week, 'plan', 'Mjölk random-uuid'),
      );
    });

    test('weeks sent together hand the sync the rows of each, and a new row '
        'keeps the week it names, in its id too (BUT-2548)', () async {
      List<UnifiedShoppingItem>? seen;
      final result = await HouseholdListMerge.apply(
        repository,
        _list([
          _row('typed'),
          _row('before', week: '2026-W50'),
          _row('first', week: _week),
          _row('second', week: '2026-W52'),
        ]),
        PersonalMergeRequest(
          generatedForWeek: _week,
          weeks: const [_week, '2026-W52'],
          sync: (rows) {
            seen = rows;
            return PersonalMergeWrite(
              add: [_row('new', week: '2026-W52', generatedFrom: 'plan')],
            );
          },
        ),
      );

      expect([for (final r in seen!) r.id], ['first', 'second']);
      expect(result.added.single.origins!.week, '2026-W52');
      expect(
        result.added.single.id,
        HouseholdListRowPayload.generatedId('2026-W52', 'plan', 'Mjölk new'),
      );
    });

    test('a second purchase of a food has an id of its own, the same on a '
        'phone that never saw the first (BUT-2545)', () async {
      UnifiedShoppingItem part(int part) => UnifiedShoppingItem(
        id: 'random$part',
        name: 'Kycklingfilé',
        amount: 600,
        unit: 'g',
        generatedFrom: 'plan',
        generatedAs: 'kycklingfile|g|600|meat|',
        origins: ShoppingItemOrigins.of(const []).withPart(part),
      );
      Future<List<UnifiedShoppingItem>> send(List<int> parts) async =>
          (await HouseholdListMerge.apply(
            repository,
            _list(const []),
            PersonalMergeRequest(
              generatedForWeek: _week,
              sync: (_) => PersonalMergeWrite(
                add: [for (final p in parts) part(p)],
              ),
            ),
          )).added;

      final both = await send([1, 2]);
      final onlySecond = await send([2]);

      expect(
        both.first.id,
        HouseholdListRowPayload.generatedId(_week, 'plan', 'kycklingfile|g'),
        reason: 'the first purchase keeps the id rows had before parts',
      );
      expect(both.last.id, isNot(startsWith(both.first.id)));
      expect(onlySecond.single.id, both.last.id);
      expect(onlySecond.single.origins!.part, 2);
      expect(onlySecond.single.origins!.week, _week);
    });

    test('two new rows that compute the same id are told apart', () async {
      final result = await HouseholdListMerge.apply(
        repository,
        _list(const []),
        PersonalMergeRequest(
          generatedForWeek: _week,
          sync: (_) => PersonalMergeWrite(
            add: [
              _row('a', generatedFrom: 'plan').copyWith(name: 'Mjölk'),
              _row('b', generatedFrom: 'plan').copyWith(name: 'Mjölk'),
            ],
          ),
        ),
      );

      expect({for (final r in result.added) r.id}, hasLength(2));
    });

    test('a ticked row the sync wants gone is not removed', () async {
      final ticked = _row('ticked', week: _week, bought: true);
      final open = _row('open', week: _week);

      final result = await HouseholdListMerge.apply(
        repository,
        _list([ticked, open]),
        PersonalMergeRequest(
          generatedForWeek: _week,
          sync: (_) => PersonalMergeWrite(remove: [ticked, open]),
        ),
      );

      final captured =
          verify(
                () => repository.writeSync(
                  add: any(named: 'add'),
                  update: any(named: 'update'),
                  remove: captureAny(named: 'remove'),
                ),
              ).captured.single
              as List<UnifiedShoppingItem>;
      expect([for (final r in captured) r.id], ['open']);
      expect([for (final r in result.list.items) r.id], ['ticked']);
    });

    test('a base read from another household throws and nothing is '
        'written', () async {
      await expectLater(
        HouseholdListMerge.apply(
          repository,
          _list(const [], household: 'other'),
          PersonalMergeRequest(
            generatedForWeek: _week,
            sync: (_) => PersonalMergeWrite(
              add: [_row('a', generatedFrom: 'plan')],
            ),
          ),
        ),
        throwsStateError,
      );

      verifyNever(() => repository.addBatch(any()));
      verifyNever(
        () => repository.writeSync(
          add: any(named: 'add'),
          update: any(named: 'update'),
          remove: any(named: 'remove'),
        ),
      );
    });

    test('a new row whose computed id is already on the list gets a '
        'suffixed id and the existing row is left as it is', () async {
      final newRow = _row('x', generatedFrom: 'plan').copyWith(name: 'Mjölk');
      final taken = HouseholdListRowPayload.generatedId(
        _week,
        'plan',
        'Mjölk',
      );
      final existing = _row(taken, week: _week);

      final result = await HouseholdListMerge.apply(
        repository,
        _list([existing]),
        PersonalMergeRequest(
          generatedForWeek: _week,
          sync: (_) => PersonalMergeWrite(add: [newRow]),
        ),
      );

      expect(result.added.single.id, '$taken-2');
      expect(
        [for (final r in result.list.items) r.id],
        unorderedEquals([taken, '$taken-2']),
      );
      expect(
        result.list.items.firstWhere((r) => r.id == taken).name,
        existing.name,
      );
    });

    test('generatedAs keys the id on its first two segments only, so rows '
        'differing in the third collide and are told apart', () async {
      final result = await HouseholdListMerge.apply(
        repository,
        _list(const []),
        PersonalMergeRequest(
          generatedForWeek: _week,
          sync: (_) => PersonalMergeWrite(
            add: [
              _row('a', generatedFrom: 'plan').copyWith(
                generatedAs: 'mjölk|dl|first',
              ),
              _row('b', generatedFrom: 'plan').copyWith(
                generatedAs: 'mjölk|dl|second',
              ),
            ],
          ),
        ),
      );

      final first = HouseholdListRowPayload.generatedId(
        _week,
        'plan',
        'mjölk|dl',
      );
      expect([for (final r in result.added) r.id], [first, '$first-2']);
    });
  });

  group('undo', () {
    test('an added row someone has ticked since stays; an untouched one '
        'goes', () async {
      final ticked = _row('ticked', week: _week, bought: true);
      final untouched = _row('untouched', week: _week);

      final list = await HouseholdListMerge.undo(
        repository,
        _list([ticked, untouched]),
        addedIds: const ['ticked', 'untouched'],
        restore: const [],
      );

      verify(() => repository.removeBatch(['untouched'])).called(1);
      expect([for (final r in list.items) r.id], ['ticked']);
    });

    test('the rows to bring back are written and shown again', () async {
      final restored = _row('back', week: _week);

      final list = await HouseholdListMerge.undo(
        repository,
        _list(const []),
        addedIds: const [],
        restore: [restored],
      );

      verify(() => repository.updateBatch([restored])).called(1);
      expect([for (final r in list.items) r.id], ['back']);
    });

    test('a base read from another household throws and nothing is '
        'written', () async {
      await expectLater(
        HouseholdListMerge.undo(
          repository,
          _list(const [], household: 'other'),
          addedIds: const ['a'],
          restore: [_row('back', week: _week)],
        ),
        throwsStateError,
      );

      verifyNever(() => repository.removeBatch(any()));
      verifyNever(() => repository.updateBatch(any()));
    });

    test('a row to bring back that someone has ticked in the live list '
        'since is not written over; an unticked one is', () async {
      final tickedLive = _row('ticked', week: _week, bought: true);
      final openLive = _row('open', week: _week);
      final staleTicked = _row('ticked', week: _week).copyWith(name: 'Old');
      final staleOpen = _row('open', week: _week).copyWith(name: 'Old');

      final list = await HouseholdListMerge.undo(
        repository,
        _list([tickedLive, openLive]),
        addedIds: const [],
        restore: [staleTicked, staleOpen],
      );

      verify(() => repository.updateBatch([staleOpen])).called(1);
      final byId = {for (final r in list.items) r.id: r};
      expect(byId['ticked']!.bought, isTrue);
      expect(byId['ticked']!.name, tickedLive.name);
      expect(byId['open']!.name, 'Old');
    });
  });
}
