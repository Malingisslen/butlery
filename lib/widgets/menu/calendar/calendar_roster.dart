/// The household roster the calendar shows: read when it opens, again when a
/// sheet that lists the members opens, and when Mitt hushåll has saved or
/// deleted a diner (BUT-2729). Without the last two a deleted diner stayed a
/// choice in "Vilka äter?" until the week menu was built again.
library;

import 'dart:async';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/read_household_roster.dart';

/// Reads through [HouseholdWeekViewModel] when the page has one, so the top
/// row, the calendar and the trips ([_onChanged] hands them the ids) change
/// together. A failed read replaces nothing.
class CalendarRoster {
  CalendarRoster({
    required HouseholdWeekViewModel? household,
    required void Function(List<HouseholdRosterMember> members) onChanged,
  }) : _household = household,
       _onChanged = onChanged;

  final HouseholdWeekViewModel? _household;
  final void Function(List<HouseholdRosterMember> members) _onChanged;
  StreamSubscription<void>? _dinersSub;
  bool _disposed = false;

  /// Empty until a read succeeds, which hides all presence UI.
  List<HouseholdRosterMember> get members => _members;
  List<HouseholdRosterMember> _members = const [];

  void start() {
    final household = _household;
    if (household != null) {
      household.addListener(_takeShared);
      unawaited(household.sharedRoster().then((_) => _takeShared()));
      return;
    }
    _dinersSub = ServiceLocator.tryGet<HouseholdRosterService>()?.dinersChanged
        .listen((_) => unawaited(_read()));
    unawaited(_read());
  }

  /// [members] read afresh, for a sheet about to list them. After
  /// [rosterPatience] the sheet opens on those already known; a later answer
  /// still replaces them.
  Future<List<HouseholdRosterMember>> forSheet() async {
    final household = _household;
    final read = household == null ? _read() : household.refreshRoster();
    await read.timeout(rosterPatience, onTimeout: () => null);
    if (household != null) _takeShared();
    return _members;
  }

  Future<List<HouseholdRosterMember>?> _read() async {
    final read = await readHouseholdRoster();
    if (read != null) _take(read);
    return read;
  }

  void _takeShared() {
    final household = _household!;
    if (_disposed || !household.rosterKnown) return;
    if (!identical(household.roster, _members)) _take(household.roster);
  }

  void _take(List<HouseholdRosterMember> members) {
    if (_disposed) return;
    _members = members;
    _onChanged(members);
  }

  void dispose() {
    _disposed = true;
    _household?.removeListener(_takeShared);
    unawaited(_dinersSub?.cancel());
  }
}
