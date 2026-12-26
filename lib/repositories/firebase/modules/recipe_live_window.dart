/// BUT-2705: the live listener on a user's recipes.
///
/// It covers the most recently changed recipes only, and Firestore reports a
/// recipe pushed out of that window exactly as it reports a deleted one. Here
/// a removal means the recipe is deleted; one that was pushed out is not
/// reported at all.
///
/// A deletion outside the window never reaches the listener. The trash shows
/// it: a deleted recipe is moved there in the same write. A row there is not
/// proof by itself, since a create sent again can bring the recipe back
/// beside it, so the recipes are asked for on the server, many ids to a
/// query; the ones that are gone cost nothing beyond the query. The trash is
/// listened to only once the window is full, since until then no recipe can
/// be outside it.
library;

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/extensions/iterable_extensions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_change.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/trash_item.dart';

class RecipeLiveWindow {
  RecipeLiveWindow({
    required Query<Map<String, dynamic>> newestFirst,
    required Query<Map<String, dynamic>> trash,
    required int size,
    required Recipe Function(DocumentSnapshot<Map<String, dynamic>> doc) parse,
    required Future<QuerySnapshot<Map<String, dynamic>>> Function(
      List<String> ids,
    )
    readOnServer,
    void Function(bool hasPendingWrites, bool isFromCache)? onSyncStatusChanged,
  }) : _recipes = newestFirst.limit(size),
       _trash = trash,
       _size = size,
       _parse = parse,
       _readOnServer = readOnServer,
       _onSyncStatusChanged = onSyncStatusChanged;

  final Query<Map<String, dynamic>> _recipes;
  final Query<Map<String, dynamic>> _trash;
  final int _size;
  final Recipe Function(DocumentSnapshot<Map<String, dynamic>> doc) _parse;
  final Future<QuerySnapshot<Map<String, dynamic>>> Function(List<String> ids)
  _readOnServer;
  final void Function(bool hasPendingWrites, bool isFromCache)?
  _onSyncStatusChanged;

  late final StreamController<List<RecipeChange>> _changes = StreamController(
    sync: true,
    onListen: _start,
    onCancel: _stop,
  );
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _recipesSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _trashSub;

  Set<String> _inWindow = const {};
  Map<String, Recipe> _trashed = const {};

  /// Trash rows already looked up, and those of them reported as deleted.
  final Set<String> _asked = {};
  final Set<String> _reported = {};

  /// What changed, never an empty list. Cancelling stops both listeners.
  Stream<List<RecipeChange>> get changes => _changes.stream;

  void _start() {
    _recipesSub = _recipes.snapshots().listen(
      _onRecipes,
      onError: _changes.addError,
    );
  }

  Future<void> _stop() async {
    await _recipesSub?.cancel();
    await _trashSub?.cancel();
  }

  void _onRecipes(QuerySnapshot<Map<String, dynamic>> snapshot) {
    _onSyncStatusChanged?.call(
      snapshot.metadata.hasPendingWrites,
      snapshot.metadata.isFromCache,
    );
    _inWindow = {for (final doc in snapshot.docs) doc.id};
    _emit([
      for (final change in snapshot.docChanges)
        if (_typeOf(change, snapshot.docs) case final type?)
          RecipeChange(type: type, recipe: _parse(change.doc)),
    ]);
    _settleTrash();
    if (snapshot.docs.length >= _size) _watchTrash();
  }

  void _watchTrash() {
    // With the metadata, a list already on the device is followed by the
    // server's word that it still holds: a cached row may since have been
    // restored on another device.
    _trashSub ??= _trash
        .snapshots(includeMetadataChanges: true)
        .listen(
          _onTrash,
          onError: (Object e) => AppLogger.warning(
            'Recipes deleted outside the live window are not noticed: $e',
          ),
        );
  }

  void _onTrash(QuerySnapshot<Map<String, dynamic>> snapshot) {
    if (snapshot.metadata.isFromCache) return;
    _trashed = {
      for (final doc in snapshot.docs) doc.id: ?_recipeIn(doc),
    };
    _settleTrash();
  }

  /// Null for a row that cannot be read; the other rows still count.
  static Recipe? _recipeIn(QueryDocumentSnapshot<Map<String, dynamic>> row) {
    try {
      return TrashItem.fromFirestore(row.id, row.data())?.recipe;
    } catch (e) {
      AppLogger.warning('Trash row not readable: ${e.runtimeType}');
      return null;
    }
  }

  /// Looks up what the trash says about recipes outside the window: a new row
  /// is a deletion if the recipe is gone, and a reported one whose row has
  /// left is a restore if the recipe is back. A restore keeps the recipe's old
  /// time, so the window may never show it. One in the window is there on the
  /// server, or its own removal is on the way; it is asked about when it
  /// leaves.
  void _settleTrash() {
    final restored = _reported.where((id) => !_trashed.containsKey(id));
    for (final ids in restored.toList().chunked(kFirestoreWhereInLimit)) {
      _reported.removeAll(ids);
      unawaited(_reportRestored(ids));
    }
    _asked.retainWhere(_trashed.containsKey);
    final deleted = _trashed.keys.where(
      (id) => !_inWindow.contains(id) && _asked.add(id),
    );
    for (final ids in deleted.toList().chunked(kFirestoreWhereInLimit)) {
      unawaited(_reportDeleted(ids));
    }
  }

  Future<void> _reportDeleted(List<String> ids) async {
    final live = await _liveAmong(ids);
    // Nothing is known, so nothing is reported; the next change asks again.
    if (live == null) return _asked.removeAll(ids);
    _emit([
      for (final id in ids)
        if (!live.containsKey(id) && !_inWindow.contains(id))
          if (_trashed[id] case final recipe? when _reported.add(id))
            RecipeChange(type: RecipeChangeType.removed, recipe: recipe),
    ]);
  }

  Future<void> _reportRestored(List<String> ids) async {
    final live = await _liveAmong(ids);
    if (live == null) return _reported.addAll(ids);
    _emit([
      for (final MapEntry(key: id, value: doc) in live.entries)
        if (!_inWindow.contains(id) && !_trashed.containsKey(id))
          RecipeChange(type: RecipeChangeType.added, recipe: _parse(doc)),
    ]);
  }

  /// Those of [ids] that exist, or null when the server could not say.
  Future<Map<String, DocumentSnapshot<Map<String, dynamic>>>?> _liveAmong(
    List<String> ids,
  ) async {
    try {
      final found = await _readOnServer(ids);
      return {for (final doc in found.docs) doc.id: doc};
    } catch (e) {
      AppLogger.warning('Deleted recipes could not be looked up: $e');
      return null;
    }
  }

  void _emit(List<RecipeChange> changes) {
    if (changes.isNotEmpty) _changes.add(changes);
  }

  /// Null when the recipe was only pushed out of the window.
  RecipeChangeType? _typeOf(
    DocumentChange<Map<String, dynamic>> change,
    List<DocumentSnapshot<Map<String, dynamic>>> window,
  ) => switch (change.type) {
    DocumentChangeType.added => RecipeChangeType.added,
    DocumentChangeType.modified => RecipeChangeType.modified,
    DocumentChangeType.removed =>
      _wasPushedOut(change.doc, window) ? null : RecipeChangeType.removed,
  };

  /// Whether [removed] sorts after a full [window]. A window with room left
  /// holds every recipe there is, and a deleted recipe's place is taken by an
  /// older one, so it sorts before the last.
  bool _wasPushedOut(
    DocumentSnapshot<Map<String, dynamic>> removed,
    List<DocumentSnapshot<Map<String, dynamic>>> window,
  ) {
    if (window.length < _size) return false;
    final last = window.last;
    final removedAt = _updatedAt(removed);
    final lastAt = _updatedAt(last);
    // Not comparable: a recipe that may exist is kept.
    if (removedAt is! Timestamp || lastAt is! Timestamp) return true;
    // Firestore breaks a tie on the document id, in the same direction.
    final byTime = removedAt.compareTo(lastAt);
    final order = byTime == 0 ? removed.id.compareTo(last.id) : byTime;
    return order.isNegative;
  }

  static Object? _updatedAt(DocumentSnapshot<Map<String, dynamic>> doc) {
    final core = doc.data()?['core'];
    return core is Map ? core['updatedAt'] : null;
  }
}
