import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/lunchbox_days_store.dart';

/// The usual week (meny-inkop 3d): the days that get a middag and the days
/// that get a lunchbox when a week is suggested. One object holds them in
/// memory so the start screen, "Fasta dagar" and the suggestion always see
/// the same choice; [LunchboxDaysStore] keeps it on the device.
///
/// Every read checks the signed-in account: after a switch the previous
/// account's days are dropped, a read still out for it is ignored, and the
/// new account's are read. Until they are, both getters give the defaults
/// (every middag day, no lunchbox day); [ensureLoaded] waits for them.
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
    return false;
  }

  Set<DayOfWeek> get dinnerDays => _sameUser() ? _dinner : everyDay;

  Set<DayOfWeek> get lunchboxDays => _sameUser() ? _lunchbox : const {};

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
    // Another account signed in while the read was out.
    if (_currentUserId() != uid || _userId != uid) return;
    // A tap while the read was out wins over the stored choice.
    if (!_dinnerTouched) _dinner = Set.unmodifiable(dinner);
    if (!_lunchboxTouched) _lunchbox = Set.unmodifiable(lunchbox);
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

  static Set<DayOfWeek> _toggled(Set<DayOfWeek> days, DayOfWeek day) {
    final next = {...days};
    if (!next.remove(day)) next.add(day);
    return Set.unmodifiable(next);
  }
}
