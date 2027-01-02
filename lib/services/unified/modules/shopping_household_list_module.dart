// lib/services/unified/modules/shopping_household_list_module.dart

import 'dart:async';

import 'package:butlery/core/cache/json_cache_helper.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/shopping/household_list_feed.dart';

/// Keeps the household's shared list (del 4) among the shopping service's
/// lists while the person has one, first in the list.
class ShoppingHouseholdListModule {
  ShoppingHouseholdListModule({
    required HouseholdListFeed? feed,
    required List<UnifiedShoppingList> lists,
    required String? Function() getActiveListId,
    required Future<bool> Function(String listId) setActiveList,
    required Future<void> Function(String goneListId) openAnotherListIfOpen,
    required void Function() notifyListeners,
    required JsonCacheHelper Function() getCacheHelper,
  }) : _feed = feed,
       _lists = lists,
       _getActiveListId = getActiveListId,
       _setActiveList = setActiveList,
       _openAnotherListIfOpen = openAnotherListIfOpen,
       _notifyListeners = notifyListeners,
       _getCacheHelper = getCacheHelper;

  final HouseholdListFeed? _feed;
  final List<UnifiedShoppingList> _lists;
  final String? Function() _getActiveListId;
  final Future<bool> Function(String listId) _setActiveList;
  final Future<void> Function(String goneListId) _openAnotherListIfOpen;
  final void Function() _notifyListeners;
  final JsonCacheHelper Function() _getCacheHelper;

  /// Which household this device has opened the list on once already.
  static const _preselectedKey = 'household_list_preselected';

  StreamSubscription<UnifiedShoppingList?>? _sub;
  UnifiedShoppingList? _current;
  var _answer = Completer<void>();

  /// Whether the feed has said which household list there is, or that there
  /// is none.
  bool get answered => _feed == null || _answer.isCompleted;

  /// [answered], waiting at most [timeout] for it.
  Future<bool> waitForAnswer(Duration timeout) async {
    if (_feed == null) return true;
    // A read that failed sends nothing and nothing else retries it, so every
    // wait without an answer reads again.
    if (!answered) start();
    final answer = _answer;
    await answer.future.timeout(timeout, onTimeout: () {});
    // A stop() meanwhile replaced the completer: that answer is for nobody.
    return identical(answer, _answer) && answer.isCompleted;
  }

  void start() {
    unawaited(_sub?.cancel());
    _sub = _feed?.watch().listen(_onList);
  }

  void _onList(UnifiedShoppingList? list) {
    final arrived = list != null && _current?.ownerId != list.ownerId;
    final left = list == null && _current != null;
    _current = list;
    reinsert();
    if (!_answer.isCompleted) _answer.complete();
    if (left) {
      unawaited(_openAnotherListIfOpen(UnifiedShoppingList.householdListId));
    }
    _notifyListeners();
    if (arrived) unawaited(_preselect(list));
  }

  /// Puts the household list back after the lists were reloaded.
  void reinsert() {
    _lists.removeWhere((l) => l.isHousehold);
    final current = _current;
    if (current != null) _lists.insert(0, current);
  }

  Future<void> _preselect(UnifiedShoppingList list) async {
    try {
      final cache = _getCacheHelper();
      final seenFor = await cache.loadActiveId(_preselectedKey);
      // Signed out or moved household while the cache was read.
      if (_current?.ownerId != list.ownerId) return;
      final active = _getActiveListId();
      final noneOpen = active == null || !_lists.any((l) => l.id == active);
      if (noneOpen || seenFor != list.ownerId) {
        if (!await _setActiveList(list.id)) return;
        await cache.saveActiveId(_preselectedKey, list.ownerId);
      }
    } catch (e) {
      AppLogger.warning('Household list preselect failed: $e');
    }
  }

  /// False when another member's tick of [itemId] reached the server first,
  /// so this phone must not fill the pantry for it.
  bool tickCounted(String itemId) =>
      _feed
          ?.repositoryFor(UnifiedShoppingList.householdListId)
          ?.tookTick(itemId) ??
      true;

  void stop() {
    unawaited(_sub?.cancel());
    _sub = null;
    _current = null;
    final answer = _answer;
    _answer = Completer<void>();
    if (!answer.isCompleted) answer.complete();
    _feed?.stop();
    _lists.removeWhere((l) => l.isHousehold);
  }
}
