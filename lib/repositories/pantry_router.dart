import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rxdart/rxdart.dart';

import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/repositories/firebase/firebase_pantry_repository.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';
import 'package:butlery/repositories/pantry_follow.dart';

/// The one [PantryRepository] the app is given: every call goes to the
/// person's own pantry or their household's, as [HouseholdPantryScope]
/// decides (BUT-2561 del 4). Sitting under `PantryService`, it switches every
/// reader of the pantry at once: the menu's scoring, the list's strike-out,
/// the recipe check, Hem and the check-off.
///
/// The Art. 15 export stays the person's own; the household's rows go in the
/// family export.
class PantryRouter implements PantryPreview {
  PantryRouter({
    required FirebasePantryRepository personal,
    required HouseholdPantryScope? Function() scope,
    required FirebasePantryRepository Function(String householdId) household,
  }) : _personal = personal,
       _scope = scope,
       _household = household;

  final FirebasePantryRepository _personal;

  /// Signed-in scope only; with none (signed out) the own pantry is used.
  final HouseholdPantryScope? Function() _scope;
  final FirebasePantryRepository Function(String householdId) _household;
  final Map<String, FirebasePantryRepository> _households = {};

  // This router lives across logins. A weak key ties rows to exactly one
  // signed-in scope, even when the next user belongs to the same household.
  final _sessions = Expando<_PantryReads>();

  _PantryReads _reads(HouseholdPantryScope scope) =>
      _sessions[scope] ??= _PantryReads();

  @override
  void refreshPantry() {
    final session = _scope();
    if (session != null) _sessions[session]?.invalidate();
  }

  @override
  Stream<List<PantryItem>> watchPreview(String userId) {
    final session = _scope();
    if (session == null) return watchAll(userId);
    final changes = _reads(session).changes.stream;
    return Rx.merge<void>([changes, session.changes]).startWith(null).switchMap(
      (_) {
        if (!identical(_scope(), session)) {
          return Stream<List<PantryItem>>.error(
            StateError('Pantry session ended'),
          );
        }
        return getAll(userId).asStream();
      },
    );
  }

  /// A household's pantry refusing a member removed meanwhile drops the kept
  /// standing, so the next call reads it again, as `WeekPlanRouter` does.
  Future<T> _guard<T>(
    String userId,
    Future<T> Function(PantryRepository repo) call, {
    bool writing = true,
  }) async {
    final session = _scope();
    final repo = await _for(userId);
    if (!identical(_scope(), session)) throw StateError('Pantry session ended');
    try {
      return await call(repo);
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied' && !identical(repo, _personal)) {
        // A preview reads again on every scope change. Broadcasting its own
        // refusal would immediately start another refused read.
        if (writing) {
          session?.invalidate();
        } else {
          session?.forget();
        }
      }
      rethrow;
    } finally {
      if (writing && session != null) _sessions[session]?.invalidate();
    }
  }

  Future<FirebasePantryRepository> _for(String userId) async {
    final householdId = await _scope()?.householdIdFor(userId);
    if (householdId == null) return _personal;
    return _households.putIfAbsent(householdId, () => _household(householdId));
  }

  /// [watch] on whichever pantry is in scope, started again when the scope
  /// changes (a merge, a join). See [PantryFollow] for a refused listener.
  Stream<PantrySnapshot> _follow(
    String userId,
    Stream<PantrySnapshot> Function(FirebasePantryRepository repo) watch,
  ) => Stream.multi(
    (out) => PantryFollow(
      out: out,
      scope: _scope,
      personal: _personal,
      route: () => _for(userId),
      watch: watch,
    ).start(),
  );

  @override
  Future<String> add(String userId, PantryItem item) async =>
      _guard(userId, (r) => r.add(userId, item));

  @override
  Future<void> updateFields(
    String userId,
    String itemId,
    Map<String, Object> changes, {
    PantryItem? before,
    bool requireOwnLastChange = false,
  }) => _guard(
    userId,
    (r) => r.updateFields(
      userId,
      itemId,
      changes,
      before: before,
      requireOwnLastChange: requireOwnLastChange,
    ),
  );

  @override
  Future<void> adjustQuantity(
    String userId,
    String itemId,
    double delta,
  ) => _guard(userId, (r) => r.adjustQuantity(userId, itemId, delta));

  @override
  Future<void> remove(String userId, String itemId) async =>
      _guard(userId, (r) => r.remove(userId, itemId));

  @override
  Future<void> updateRows(
    String userId,
    Map<String, Map<String, Object>> changesById,
  ) => _guard(userId, (r) => r.updateRows(userId, changesById));

  @override
  Future<List<PantryItem>> removeRows(
    String userId,
    List<PantryItem> items,
  ) => _guard(userId, (r) => r.removeRows(userId, items));

  @override
  Future<void> takeBack(String userId, List<PantryRowChange> rows) =>
      _guard(userId, (r) => r.takeBack(userId, rows));

  @override
  Future<bool> isHousehold(String userId) async =>
      !identical(await _for(userId), _personal);

  @override
  Future<List<PantryItem>> getAll(String userId) =>
      _guard(userId, (repo) async {
        final session = _scope();
        if (session == null) return repo.getAll(userId);
        final drops = session.drops;
        final rows = await _reads(session).get(repo, userId, drops);
        if (!identical(session, _scope()) || drops != session.drops) {
          throw StateError('Pantry scope changed during read');
        }
        // View models sort and edit their copy.
        return List.of(rows);
      }, writing: false);

  @override
  Stream<List<PantryItem>> watchAll(String userId) => watchAllWithSource(userId)
      // The server confirming the cached rows is for [PantryFollow] only.
      .distinct((a, b) => identical(a.items, b.items))
      .map((s) => s.items);

  @override
  Stream<PantrySnapshot> watchAllWithSource(String userId) =>
      _follow(userId, (repo) => repo.watchAllWithSource(userId));

  @override
  Future<List<Map<String, dynamic>>> exportAllByUser(
    String userId, {
    int maxDocuments = 1000,
  }) => _personal.exportAllByUser(userId, maxDocuments: maxDocuments);
}

/// Menu scoring and recipe previews share one read of the active pantry.
/// Live shopping views still use PantryFollow and its permission checks.
class _PantryReads {
  final changes = StreamController<void>.broadcast();
  (PantryRepository, String, int)? _key;
  Future<List<PantryItem>>? _pending;

  Future<List<PantryItem>> get(PantryRepository repo, String uid, int drops) {
    final key = (repo, uid, drops);
    final saved = _pending;
    if (saved != null && _key == key) return saved;
    _key = key;
    final pending = repo.getAll(uid);
    _pending = pending;
    pending.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_pending, pending)) _pending = null;
      },
    );
    return pending;
  }

  void invalidate() {
    _pending = null;
    changes.add(null);
  }
}
