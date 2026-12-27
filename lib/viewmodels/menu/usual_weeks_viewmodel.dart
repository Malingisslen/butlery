// BUT-2539: the usual weeks as "Fasta dagar" and the empty week show them.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/family/own_households.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/menu/usual_week_days.dart';
import 'package:butlery/services/menu/usual_weeks_service.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';

class UsualWeeksViewModel extends BaseViewModel {
  UsualWeeksViewModel({
    UsualWeeksService? service,
    HouseholdRosterService? rosters,
    OwnHouseholds? households,
    UsualWeekDays? days,
    bool? enabled,
  }) : enabled = enabled ?? _flagIsOn(),
       _service = service ?? ServiceLocator.tryGet<UsualWeeksService>(),
       _rosters = rosters ?? ServiceLocator.tryGet<HouseholdRosterService>(),
       _households = households ?? ServiceLocator.tryGet<OwnHouseholds>(),
       days = days ?? ServiceLocator.tryGet<UsualWeekDays>() {
    if (!this.enabled) return;
    _changes = _service?.changes?..addListener(_onChanged);
    _onChanged();
  }

  static bool _flagIsOn() =>
      ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
        FeatureFlags.enableUsualWeeks,
      ) ??
      false;

  /// Off leaves every view as it is without usual weeks, and reads nothing.
  final bool enabled;
  final UsualWeeksService? _service;
  final HouseholdRosterService? _rosters;
  final OwnHouseholds? _households;

  /// This phone's days, which are the usual week of someone who has one.
  final UsualWeekDays? days;

  Listenable? _changes;
  String? _rosterHousehold;
  List<HouseholdRosterMember>? _roster;

  /// Everyone who can be away; null while the household could not be read, and
  /// then nothing may be saved, since a save drops whoever it does not name.
  List<HouseholdRosterMember>? get roster => _roster;

  /// Null while the weeks are unread or unreadable: no name is shown then.
  UsualWeeksKnown? get known {
    if (!enabled) return null;
    final state = _service?.state;
    return state is UsualWeeksKnown ? state : null;
  }

  UsualWeeks? get usual => known?.usual;

  bool get hasSeveral => (usual?.weeks.length ?? 0) > 1;

  String newId() => const Uuid().v4();

  /// Reads again after a failed read, so that opening "Fasta dagar" is a new
  /// try.
  Future<void> retryIfUnreadable() async {
    if (!enabled) return;
    // A view calls this while it is being built, and a retry tells the other
    // views at once.
    await Future<void>.value();
    if (isDisposed) return;
    await _service?.retryIfUnreadable();
    if (!isDisposed) _onChanged();
  }

  void _onChanged() {
    unawaited(_loadRoster());
    if (!isDisposed) notifyListeners();
  }

  Future<void> _loadRoster() async {
    final state = known;
    if (state == null) return;
    final household = state.household?.id ?? _households?.active?.id;
    if (household == null) {
      _rosterHousehold = null;
      _roster = const [];
      return;
    }
    if (household == _rosterHousehold && _roster != null) return;
    _rosterHousehold = household;
    final read = await _rosters?.tryGetRoster(household);
    if (isDisposed || _rosterHousehold != household) return;
    _roster = read;
    notifyListeners();
  }

  /// Stores what [change] makes of the weeks in [basis]; nothing when it makes
  /// none, as when the weeks it was about are gone.
  Future<UsualWeeksSave> save(
    UsualWeeks? Function(UsualWeeks? current) change, {
    required UsualWeeksKnown basis,
  }) async {
    final service = _service;
    await _loadRoster();
    final people = _roster;
    final next = change(basis.usual);
    if (service == null || people == null || next == null) {
      return UsualWeeksSave.failed;
    }
    final result = await service.save(
      basis,
      next,
      roster: {for (final m in people) m.memberId},
    );
    if (!isDisposed) notifyListeners();
    return result;
  }

  Future<UsualWeeksSave> setPick(String weekKey, String? pick) async {
    final result =
        await _service?.setPick(weekKey, pick) ?? UsualWeeksSave.failed;
    if (!isDisposed) notifyListeners();
    return result;
  }

  @override
  void dispose() {
    _changes?.removeListener(_onChanged);
    super.dispose();
  }
}
