// lib/services/shopping/household_list_feed.dart

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/firebase/household_shopping_repository.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';

/// Whether the signed-in person has the household's shared list, and that
/// list live (del 4).
///
/// The list is there when both household switches are on and the person's
/// household standing is shared. Unlike the pantry, an
/// earlier merge does not keep it: with the switch off the app is as before
/// (acceptance 7).
///
/// Not a `BaseService`: it holds a listener and hands out a list, with no
/// operation of its own to guard.
class HouseholdListFeed {
  HouseholdListFeed({
    required HouseholdPantryScope? Function() scope,
    required String? Function() currentUserId,
    required FirebaseHouseholdShoppingRepository Function(String householdId)
    repositoryFor,
  }) : _scope = scope,
       _currentUserId = currentUserId,
       _repositoryFor = repositoryFor;

  final HouseholdPantryScope? Function() _scope;
  final String? Function() _currentUserId;
  final FirebaseHouseholdShoppingRepository Function(String householdId)
  _repositoryFor;

  FirebaseHouseholdShoppingRepository? _repository;
  StreamSubscription<Object?>? _rowsSub;
  StreamSubscription<void>? _scopeSub;
  StreamController<UnifiedShoppingList?>? _out;
  var _generation = 0;
  String? _denied;
  var _showing = false;
  var _answered = false;

  /// The repository behind [listId] while the list is shown, else null.
  FirebaseHouseholdShoppingRepository? repositoryFor(String listId) =>
      listId == UnifiedShoppingList.householdListId ? _repository : null;

  /// The household list as it changes, or null when the person has none.
  /// Nothing is sent while that cannot be told.
  /// One listener at a time: a second call replaces the first.
  Stream<UnifiedShoppingList?> watch() {
    stop();
    final out = StreamController<UnifiedShoppingList?>();
    _out = out;
    _scopeSub = _scope()?.changes.listen((_) => unawaited(_resolve()));
    unawaited(_resolve());
    return out.stream;
  }

  Future<void> _resolve() async {
    final generation = ++_generation;
    final scope = _scope();
    final userId = _currentUserId();
    String? householdId;
    if (scope != null && userId != null && scope.listEnabled) {
      try {
        final standing = await scope.standingFor(userId);
        if (standing != null && standing.shared) {
          householdId = standing.householdId;
        }
      } catch (e) {
        // Unknown (offline with nothing cached): keep what is shown rather
        // than take the list away or show one that may not be the person's.
        AppLogger.warning('Household list: standing unknown: $e');
        return;
      }
    }
    if (generation != _generation) return;
    if (householdId != null && householdId == _repository?.householdId) {
      return;
    }
    // No await from here on: a later resolve or stop() must never meet a
    // listener this one installs after it has looked.
    _detach();
    if (householdId == null) {
      // Decided by whether a list was given out, not by the listener: a
      // refused listener is already gone while its list is still shown.
      if (_showing || !_answered) _out?.add(null);
      _answered = true;
      _showing = false;
      _denied = null;
      return;
    }
    final repository = _repositoryFor(householdId);
    _repository = repository;
    _showing = true;
    late final StreamSubscription<Object?> sub;
    sub = repository.watch().listen(
      (items) {
        _out?.add(_listOf(repository.householdId, items));
      },
      onError: (Object e) {
        AppLogger.warning('Household list stream: $e');
        if (e is! FirebaseException || e.code != 'permission-denied') return;
        if (!identical(sub, _rowsSub)) return;
        // Firestore ends a refused listener, so drop it and ask again whether
        // the person is still a member. Refused twice in a row for the same
        // household: take the list away rather than ask forever.
        _detach();
        // Cached rows can come before the server's refusal, so only an answer
        // from the server counts as let in between (BUT-2615).
        if (_denied == householdId && !repository.answeredByServer) {
          _showing = false;
          _out?.add(null);
          return;
        }
        _denied = householdId;
        _scope()?.invalidate();
      },
    );
    _rowsSub = sub;
  }

  void _detach() {
    final old = _rowsSub;
    _rowsSub = null;
    _repository = null;
    unawaited(old?.cancel());
  }

  static UnifiedShoppingList _listOf(
    String householdId,
    List<UnifiedShoppingItem> items,
  ) {
    final now = clock.now();
    return UnifiedShoppingList(
      id: UnifiedShoppingList.householdListId,
      name: AppLocale.current.shoppingHouseholdListName,
      ownerId: householdId,
      ownerDisplayName: '',
      items: items,
      createdAt: now,
      updatedAt: now,
      type: ListType.household,
    );
  }

  /// Stops listening; the list is gone until the next [watch].
  void stop() {
    _generation++;
    _detach();
    unawaited(_scopeSub?.cancel());
    _scopeSub = null;
    _denied = null;
    _showing = false;
    _answered = false;
    unawaited(_out?.close());
    _out = null;
  }
}
