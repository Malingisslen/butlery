import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/repositories/interfaces/household_meaning_repository.dart';

/// What is known of the households the signed-in account is in.
enum OwnHouseholdsStatus {
  /// Nothing yet, or only that this device has none stored, which offline says
  /// nothing about the account.
  notRead,

  read,

  /// The read ended with an error; the next account event reads again.
  failed,
}

/// The households of whoever is signed in, followed with one listener for
/// every service that needs them (BUT-2539). Tells its listeners when the
/// account, the households or "Mitt hem" changes.
class OwnHouseholds extends ChangeNotifier {
  OwnHouseholds({
    required HouseholdMeaningRepository repository,
    required HomeHouseholdLookup homeHouseholdFor,
    required String? Function() currentUserId,
    required Stream<String?> accountChanges,
  }) : _repository = repository,
       _homeHouseholdFor = homeHouseholdFor,
       _currentUserId = currentUserId,
       _accountChanges = accountChanges;

  final HouseholdMeaningRepository _repository;
  final HomeHouseholdLookup _homeHouseholdFor;
  final String? Function() _currentUserId;
  final Stream<String?> _accountChanges;

  StreamSubscription<String?>? _accountSub;
  StreamSubscription<HouseholdsSnapshot>? _householdsSub;

  String? _account;
  List<Household>? _households;
  Household? _active;
  bool _confirmed = false;
  bool _failed = false;

  /// Whose households these are. Can be behind the sign-in for a moment; see
  /// [isCurrentAccount].
  String? get account => _account;

  bool get isCurrentAccount => _account != null && _account == _currentUserId();

  /// Whether anything has been answered, this device's own copy included.
  bool get hasSnapshot => _households != null;

  OwnHouseholdsStatus get status {
    if (_failed) return OwnHouseholdsStatus.failed;
    final households = _households;
    return households == null || (households.isEmpty && !_confirmed)
        ? OwnHouseholdsStatus.notRead
        : OwnHouseholdsStatus.read;
  }

  /// The household in use, or null for none; [status] says whether that is
  /// known.
  Household? get active => _active;

  /// The one of [households] that is in use for [userId].
  Household? pick(Iterable<Household> households, String userId) =>
      Household.pickActive(
        households,
        userId,
        homeHouseholdId: _homeHouseholdFor(userId),
      );

  /// Starts following. Every service that uses this calls it; only the first
  /// call does anything.
  void start() {
    if (_accountSub != null) return;
    _follow(_currentUserId());
    _accountSub = _accountChanges.listen(_follow);
  }

  /// Follows the households again after a failed read.
  void retry() {
    if (_failed) _follow(_account);
  }

  /// The person's "Mitt hem" is another household than before.
  void homeHouseholdChanged() {
    final account = _account;
    final households = _households;
    if (account == null || households == null || !isCurrentAccount) return;
    _active = pick(households, account);
    notifyListeners();
  }

  void _follow(String? userId) {
    if (userId == _account && _householdsSub != null) return;
    unawaited(_householdsSub?.cancel());
    _householdsSub = null;
    _account = userId;
    _forget();
    if (userId != null) {
      _householdsSub = _repository
          .watchForUser(userId)
          .listen(
            (snapshot) {
              if (_account != userId) return;
              _households = snapshot.households;
              _confirmed = !snapshot.fromCache;
              _active = pick(snapshot.households, userId);
              notifyListeners();
            },
            onError: (Object e) {
              AppLogger.warning('Households not read (${e.runtimeType})');
              if (_account != userId) return;
              // An error ends the stream.
              _householdsSub = null;
              _forget();
              _failed = true;
              notifyListeners();
            },
          );
    }
    notifyListeners();
  }

  void _forget() {
    _households = null;
    _active = null;
    _confirmed = false;
    _failed = false;
  }

  @override
  void dispose() {
    unawaited(_accountSub?.cancel());
    unawaited(_householdsSub?.cancel());
    super.dispose();
  }
}
