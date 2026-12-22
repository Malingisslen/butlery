import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/repositories/firebase/firebase_pantry_repository.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';

/// One listener on whichever pantry is in scope, for `PantryRouter`: moved
/// when the scope names another pantry.
///
/// A household refusing the listener may mean the person was removed, so the
/// standing is read again and the own pantry followed when it says so. When it
/// still names a household, the listener starts again after a wait from
/// [relistenWaits], and stops once the same household has refused twice in a
/// row or the waits are used up (BUT-2615). A stopped listener tries once more
/// when the scope changes. Only rows from the server start the count over:
/// cached rows can come before every refusal.
class PantryFollow {
  PantryFollow({
    required MultiStreamController<PantrySnapshot> out,
    required HouseholdPantryScope? Function() scope,
    required FirebasePantryRepository personal,
    required Future<FirebasePantryRepository> Function() route,
    required Stream<PantrySnapshot> Function(FirebasePantryRepository repo)
    watch,
  }) : _out = out,
       _scopeNow = scope,
       _scope = scope(),
       _personal = personal,
       _route = route,
       _watch = watch;

  static const relistenWaits = [Duration(seconds: 2), Duration(seconds: 10)];

  final MultiStreamController<PantrySnapshot> _out;
  final HouseholdPantryScope? Function() _scopeNow;

  /// The scope of the sign-in this listener was opened in.
  final HouseholdPantryScope? _scope;
  final FirebasePantryRepository _personal;
  final Future<FirebasePantryRepository> Function() _route;
  final Stream<PantrySnapshot> Function(FirebasePantryRepository) _watch;

  StreamSubscription<void>? _changes;
  StreamSubscription<PantrySnapshot>? _rows;
  Timer? _wait;

  /// The pantry whose listener works, or null when it reported an error.
  FirebasePantryRepository? _working;
  FirebasePantryRepository? _refusedBy;
  int _refusals = 0;

  /// [HouseholdPantryScope.drops] when the route was last asked for.
  int _askedAt = 0;
  int _run = 0;

  void start() {
    _out.onCancel = _stop;
    _changes = _scope?.changes.listen((_) {
      // Already asked for after this change: it was this listener's own.
      if (_scope.drops != _askedAt) unawaited(_resolve());
    });
    unawaited(_resolve());
  }

  bool get _signedInScopeGone => !identical(_scopeNow(), _scope);

  /// [refusedAgain] is null unless this follows a refusal; then whether the
  /// same household had refused the time before too.
  Future<void> _resolve({bool? refusedAgain}) async {
    _wait?.cancel();
    final run = ++_run;
    _askedAt = _scope?.drops ?? 0;
    final FirebasePantryRepository repo;
    try {
      repo = await _route();
    } catch (e, stack) {
      if (run == _run) _out.addError(e, stack);
      return;
    }
    if (run != _run) return;
    if (_signedInScopeGone) return _stop();
    if (identical(repo, _working)) return;
    if (refusedAgain == null || identical(repo, _personal)) {
      return _listen(repo);
    }
    if ((refusedAgain && identical(repo, _refusedBy)) ||
        _refusals > relistenWaits.length) {
      AppLogger.warning('Household pantry listener refused; not started again');
      return;
    }
    _wait = Timer(
      relistenWaits[_refusals - 1],
      () => _signedInScopeGone ? _stop() : _listen(repo),
    );
  }

  void _listen(FirebasePantryRepository repo) {
    unawaited(_rows?.cancel());
    _working = repo;
    _rows = _watch(repo).listen(
      (snapshot) {
        _working = repo;
        if (!snapshot.fromCache) {
          _refusals = 0;
          _refusedBy = null;
        }
        _out.add(snapshot);
      },
      onError: (Object e, StackTrace stack) {
        _working = null;
        final refused =
            e is FirebaseException &&
            e.code == 'permission-denied' &&
            !identical(repo, _personal);
        if (refused && !_signedInScopeGone) _onRefused(repo);
        _out.addError(e, stack);
      },
    );
  }

  void _onRefused(FirebasePantryRepository repo) {
    unawaited(_rows?.cancel());
    _rows = null;
    final again = identical(repo, _refusedBy);
    _refusedBy = repo;
    _refusals++;
    // The other readers of the household are told once, not at every refusal.
    final scope = _scope;
    if (scope != null && scope.drops == _askedAt) {
      _refusals == 1 ? scope.invalidate() : scope.forget();
    }
    unawaited(_resolve(refusedAgain: again));
  }

  void _stop() {
    _run++;
    _wait?.cancel();
    _working = null;
    unawaited(_changes?.cancel());
    unawaited(_rows?.cancel());
  }
}
