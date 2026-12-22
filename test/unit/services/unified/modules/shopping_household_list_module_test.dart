/// The household's shared list (del 4) opens as the active list when a person
/// gets one, also when they move straight from one household to another, and
/// never for a household they have already left by the time the device's
/// "seen" record has been read.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/cache/json_cache_helper.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/shopping/household_list_feed.dart';
import 'package:butlery/services/unified/modules/shopping_household_list_module.dart';

class _MockFeed extends Mock implements HouseholdListFeed {}

class _MockCache extends Mock implements JsonCacheHelper {}

const _seenKey = 'household_list_preselected';

UnifiedShoppingList _household(String householdId) => UnifiedShoppingList(
  id: UnifiedShoppingList.householdListId,
  name: 'Hushållet',
  ownerId: householdId,
  ownerDisplayName: '',
  items: const [],
  createdAt: DateTime.utc(2026, 12, 16),
  updatedAt: DateTime.utc(2026, 12, 16),
  type: ListType.household,
);

void main() {
  late _MockFeed feed;
  late _MockCache cache;
  late StreamController<UnifiedShoppingList?> fromFeed;
  late List<UnifiedShoppingList> lists;
  late List<String> activated;
  late List<String> gone;
  late String? activeId;
  late bool setSucceeds;
  late ShoppingHouseholdListModule module;

  setUp(() {
    feed = _MockFeed();
    cache = _MockCache();
    fromFeed = StreamController<UnifiedShoppingList?>();
    lists = [];
    activated = [];
    gone = [];
    activeId = null;
    setSucceeds = true;
    when(() => feed.watch()).thenAnswer((_) => fromFeed.stream);
    when(() => feed.stop()).thenReturn(null);
    when(() => cache.loadActiveId(any())).thenAnswer((_) async => null);
    when(() => cache.saveActiveId(any(), any())).thenAnswer((_) async => true);
    module = ShoppingHouseholdListModule(
      feed: feed,
      lists: lists,
      getActiveListId: () => activeId,
      setActiveList: (id) async {
        activated.add(id);
        activeId = id;
        return setSucceeds;
      },
      openAnotherListIfOpen: (id) async => gone.add(id),
      notifyListeners: () {},
      getCacheHelper: () => cache,
    )..start();
  });

  tearDown(() async {
    module.stop();
    await fromFeed.close();
  });

  Future<void> emit(UnifiedShoppingList? list) async {
    fromFeed.add(list);
    await pumpEventQueue();
  }

  test('a person who has never opened the list on this device lands on it '
      'when the household list arrives', () async {
    await emit(_household('hhA'));

    expect(activated, [UnifiedShoppingList.householdListId]);
    verify(() => cache.saveActiveId(_seenKey, 'hhA')).called(1);
    expect(lists.single.ownerId, 'hhA');
  });

  // BUT-2643: otherwise the open list points at a list nobody can see.
  test('leaving the household asks for another list to be opened, and moving '
      'to another household does not', () async {
    await emit(_household('hhA'));
    await emit(_household('hhB'));
    expect(gone, isEmpty);

    await emit(null);

    expect(gone, [UnifiedShoppingList.householdListId]);
    expect(lists, isEmpty);
  });

  test('moving directly from one household to another opens the new '
      "household's list again", () async {
    await emit(_household('hhA'));
    when(() => cache.loadActiveId(_seenKey)).thenAnswer((_) async => 'hhA');
    activated.clear();

    await emit(_household('hhB'));

    expect(activated, [UnifiedShoppingList.householdListId]);
    verify(() => cache.saveActiveId(_seenKey, 'hhB')).called(1);
    expect(lists.single.ownerId, 'hhB');
  });

  test('an update to the same household does not pull the person back onto '
      'the list', () async {
    await emit(_household('hhA'));
    when(() => cache.loadActiveId(_seenKey)).thenAnswer((_) async => 'hhA');
    activeId = 'some-personal-list';
    lists.add(
      UnifiedShoppingList(
        id: 'some-personal-list',
        name: 'Min lista',
        ownerId: 'u1',
        ownerDisplayName: 'U',
        items: const [],
      ),
    );
    activated.clear();

    await emit(_household('hhA'));

    expect(activated, isEmpty);
  });

  test('a household that is gone when the seen record has been read does not '
      'become the active list', () async {
    final read = Completer<String?>();
    when(() => cache.loadActiveId(_seenKey)).thenAnswer((_) => read.future);

    fromFeed.add(_household('hhA'));
    await pumpEventQueue();
    await emit(null);
    read.complete(null);
    await pumpEventQueue();

    expect(activated, isEmpty);
    verifyNever(() => cache.saveActiveId(any(), any()));
    expect(lists, isEmpty);
  });

  test('a household replaced by another while the seen record is read does '
      'not set the old one as active', () async {
    final read = Completer<String?>();
    var reads = 0;
    when(() => cache.loadActiveId(_seenKey)).thenAnswer((_) {
      reads++;
      // The first household's read stays open; the second household has been
      // opened here already and needs nothing.
      return reads == 1 ? read.future : Future.value('hhB');
    });
    activeId = UnifiedShoppingList.householdListId;
    lists.add(_household('hhA'));

    fromFeed.add(_household('hhA'));
    await pumpEventQueue();
    await emit(_household('hhB'));
    read.complete(null);
    await pumpEventQueue();

    expect(activated, isEmpty);
    verifyNever(() => cache.saveActiveId(any(), any()));
  });

  test('a household list that could not be made active is not recorded as '
      'seen, so the next arrival tries again', () async {
    setSucceeds = false;

    await emit(_household('hhA'));

    expect(activated, [UnifiedShoppingList.householdListId]);
    verifyNever(() => cache.saveActiveId(any(), any()));
  });
}
