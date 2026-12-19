import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/own_upcoming_weeks_reader.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';

enum OwnWeeksState { loading, hidden, ready, failed }

/// The person's own weeks shown under "Dina egna veckor" while the household
/// week is in the week menu (hushållet del 5a-ii). Only an adult sees them,
/// since a teen does not change the household week.
class OwnWeeksViewModel extends BaseViewModel {
  OwnWeeksViewModel({
    required OwnUpcomingWeeksReader reader,
    required HouseholdWeekScope scope,
    required String? Function() currentUserId,
    required bool Function() isAdult,
    DateTime Function()? now,
  }) : _reader = reader,
       _scope = scope,
       _currentUserId = currentUserId,
       _isAdult = isAdult,
       _now = now ?? DateTime.now;

  factory OwnWeeksViewModel.fromLocator() {
    final profiles = ServiceLocator.get<OwnProfileReader>();
    return OwnWeeksViewModel(
      reader: ServiceLocator.get<OwnUpcomingWeeksReader>(),
      scope: ServiceLocator.get<HouseholdWeekScope>(),
      currentUserId: () => profiles.currentUserProfile?.uid,
      isAdult: () => profiles.currentUserProfile?.isAccountAdult ?? false,
    );
  }

  final OwnUpcomingWeeksReader _reader;
  final HouseholdWeekScope _scope;
  final String? Function() _currentUserId;
  final bool Function() _isAdult;
  final DateTime Function() _now;

  OwnWeeksState _state = OwnWeeksState.loading;
  List<WeeklyMenuPlan> _weeks = const [];

  OwnWeeksState get state => _state;
  List<WeeklyMenuPlan> get weeks => _weeks;

  /// True when the sheet has something to show for this section.
  bool get hasContent =>
      _state == OwnWeeksState.failed ||
      (_state == OwnWeeksState.ready && _weeks.isNotEmpty);

  Future<void> load() async {
    _set(OwnWeeksState.loading);
    final uid = _currentUserId();
    if (uid == null || !_isAdult()) return _set(OwnWeeksState.hidden);
    try {
      // A household that cannot be read yet shows no own weeks rather than
      // offering a week list the person may not need.
      final householdId = await _scope.householdIdFor(uid);
      if (householdId == null) return _set(OwnWeeksState.hidden);
      final weeks = await _reader.fetchOwnUpcomingWeeks(
        userId: uid,
        fromWeekStart: IsoWeekUtils.weekStartOf(_now()),
      );
      _weeks = weeks;
      _set(OwnWeeksState.ready);
    } on HouseholdWeekScopeUnknownException {
      _set(OwnWeeksState.hidden);
    } catch (e, stack) {
      AppLogger.error('Own weeks could not be read', e, null, stack);
      _set(OwnWeeksState.failed);
    }
  }

  void _set(OwnWeeksState next) {
    if (isDisposed) return;
    _state = next;
    notifyListeners();
  }
}
