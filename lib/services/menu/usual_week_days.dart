import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/lunchbox_days_store.dart';

/// The usual week (meny-inkop 3d): the days that get a middag, the days that
/// get a lunchbox and whether an evening may be leftovers (BUT-2540) when a
/// week is suggested. One object holds them in
/// memory so the start screen, "Fasta dagar" and the suggestion always see
/// the same choice; [LunchboxDaysStore] keeps it on the device.
///
/// Every read checks the signed-in account: after a switch the previous
/// account's days are dropped, a read still out for it is ignored, and the
/// new account's are read. Until they are, the getters give the defaults
/// (every middag day, no lunchbox day, leftovers wanted); [ensureLoaded]
/// waits for them.
class UsualWeekDays extends ChangeNotifier {
  UsualWeekDays({
    required String? Function() currentUserId,
    LunchboxDaysStore store = const LunchboxDaysStore(),
  }) : _currentUserId = currentUserId,
       _store = store;

  final String? Function() _currentUserId;
  final LunchboxDaysStore _store;

  static final Set<DayOfWeek> everyDay = Set.unmodifiable(DayOfWeek.values);

  String? _userId;
  Future<void>? _load;
  bool _loaded = false;
  bool _dinnerTouched = false;
  bool _lunchboxTouched = false;
  Set<DayOfWeek> _dinner = everyDay;
  Set<DayOfWeek> _lunchbox = const {};
  bool _leftoverTouched = false;
  bool _leftoverDinners = true;

  bool _sameUser() {
    final uid = _currentUserId();
    if (uid == _userId) return true;
    _userId = uid;
    _load = null;
    _loaded = false;
    _dinnerTouched = false;
    _lunchboxTouched = false;
    _dinner = everyDay;
    _lunchbox = const {};
    _leftoverTouched = false;
    _leftoverDinners = true;
    return false;
  }

  Set<DayOfWeek> get dinnerDays => _sameUser() ? _dinner : everyDay;

  Set<DayOfWeek> get lunchboxDays => _sameUser() ? _lunchbox : const {};

  /// Whether the app may make an evening of leftovers. An evening the wish
  /// asks for is made whatever this says.
  bool get leftoverDinners => _sameUser() ? _leftoverDinners : true;

  bool get isLoaded => _sameUser() && _loaded;

  /// Reads the signed-in account's days once; later calls wait for the same
  /// read. Signed out, there is nothing to read and the defaults stand.
  Future<void> ensureLoaded() {
    _sameUser();
    final uid = _userId;
    if (uid == null) return Future.value();
    return _load ??= _read(uid);
  }

  Future<void> _read(String uid) async {
    final dinner = await _store.readDinnerDays(uid);
    final lunchbox = await _store.read(uid);
    final leftovers = await _store.readLeftoverDinners(uid);
    // Another account signed in while the read was out.
    if (_currentUserId() != uid || _userId != uid) return;
    // A tap while the read was out wins over the stored choice.
    if (!_dinnerTouched) _dinner = Set.unmodifiable(dinner);
    if (!_lunchboxTouched) _lunchbox = Set.unmodifiable(lunchbox);
    if (!_leftoverTouched) _leftoverDinners = leftovers;
    _loaded = true;
    notifyListeners();
  }

  void toggleDinnerDay(DayOfWeek day) {
    _sameUser();
    _dinnerTouched = true;
    _dinner = _toggled(_dinner, day);
    notifyListeners();
    final uid = _userId;
    if (uid != null) unawaited(_store.writeDinnerDays(uid, _dinner));
  }

  void toggleLunchboxDay(DayOfWeek day) {
    _sameUser();
    _lunchboxTouched = true;
    _lunchbox = _toggled(_lunchbox, day);
    notifyListeners();
    final uid = _userId;
    if (uid != null) unawaited(_store.write(uid, _lunchbox));
  }

  void setLeftoverDinners(bool wanted) {
    _sameUser();
    _leftoverTouched = true;
    _leftoverDinners = wanted;
    notifyListeners();
    final uid = _userId;
    if (uid != null) unawaited(_store.writeLeftoverDinners(uid, wanted));
  }

  static Set<DayOfWeek> _toggled(Set<DayOfWeek> days, DayOfWeek day) {
    final next = {...days};
    if (!next.remove(day)) next.add(day);
    return Set.unmodifiable(next);
  }
}
