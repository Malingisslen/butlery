import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';

enum HomeChoiceError { failed, gone }

/// What a successful change leaves for the view: the name to announce and the
/// stored value to put back on Ångra.
typedef HomeChoiceDone = ({String name, String? previousId});

/// "Mitt hem" on Familj & hushåll: the person's households, the current home
/// and the choice made in the sheet.
class HomeHouseholdViewModel extends BaseViewModel {
  HomeHouseholdViewModel({
    HouseholdService? households,
    OwnProfileReader? profileReader,
    OwnProfileEditor? profileEditor,
    bool Function()? weekEnabled,
  }) : _weekEnabled = weekEnabled ?? _sharedWeekEnabled,
       _households = households ?? ServiceLocator.get<HouseholdService>(),
       _reader = profileReader ?? ServiceLocator.get<OwnProfileReader>(),
       _editor = profileEditor ?? ServiceLocator.get<OwnProfileEditor>();

  static bool _sharedWeekEnabled() =>
      ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
        FeatureFlags.enableHouseholdWeek,
      ) ??
      true;

  final bool Function() _weekEnabled;
  final HouseholdService _households;
  final OwnProfileReader _reader;
  final OwnProfileEditor _editor;

  List<Household>? _list;
  String? _selectedId;
  bool _isSaving = false;
  HomeChoiceError? _choiceError;

  bool get isSaving => _isSaving;
  HomeChoiceError? get choiceError => _choiceError;
  List<Household> get households => _list ?? const [];

  /// Hidden while loading and when the read failed: the row is a choice, not
  /// information that has to be shown.
  bool get isVisible => !isLoading && (_list?.length ?? 0) >= 2;

  String? get _uid => _reader.currentUserProfile?.uid;
  String? get storedHomeId => _reader.currentUserProfile?.homeHouseholdId;

  Household? get current {
    final uid = _uid;
    final list = _list;
    if (uid == null || list == null) return null;
    return Household.pickActive(list, uid, homeHouseholdId: storedHomeId);
  }

  String? get selectedId => _selectedId ?? current?.id;

  bool get canChoose => !_isSaving && selectedId != current?.id;

  bool hasSharedWeek(Household h) {
    final uid = _uid;
    return uid != null && _weekEnabled() && h.weekCanApplyFor(uid);
  }

  bool get showCopyNote {
    final from = current;
    final to = households.where((h) => h.id == selectedId).firstOrNull;
    return from != null &&
        to != null &&
        hasSharedWeek(from) &&
        !hasSharedWeek(to);
  }

  Future<void> load() async {
    setLoading(true);
    try {
      _list = await _households.householdsForCurrentUser();
    } catch (_) {
      _list = null;
    }
    setLoading(false);
  }

  void beginChoice() {
    _selectedId = null;
    _choiceError = null;
    notifyListeners();
  }

  void select(String id) {
    if (_isSaving) return;
    _selectedId = id;
    _choiceError = null;
    notifyListeners();
  }

  /// Null when the change did not happen; [choiceError] then says why.
  Future<HomeChoiceDone?> confirm() async {
    final to = households.where((h) => h.id == selectedId).firstOrNull;
    if (to == null || !canChoose) return null;
    final previousId = storedHomeId;
    _isSaving = true;
    _choiceError = null;
    notifyListeners();
    try {
      await _editor.setHomeHousehold(to.id);
      _isSaving = false;
      notifyListeners();
      return (name: to.name, previousId: previousId);
    } on HomeHouseholdRefusedException {
      _choiceError = HomeChoiceError.gone;
      _isSaving = false;
      _selectedId = null;
      notifyListeners();
      await load();
      return null;
    } on HomeHouseholdChangeException {
      _choiceError = HomeChoiceError.failed;
    } catch (_) {
      _choiceError = HomeChoiceError.failed;
    }
    _isSaving = false;
    notifyListeners();
    return null;
  }

  /// Puts back the value stored before the change, null included. False when
  /// it could not be done.
  Future<bool> undo(String? previousId) async {
    try {
      await _editor.setHomeHousehold(previousId);
      return true;
    } catch (_) {
      return false;
    } finally {
      if (!isDisposed) notifyListeners();
    }
  }
}
