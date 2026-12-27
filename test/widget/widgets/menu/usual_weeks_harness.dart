// BUT-2539: the real UsualWeeksService over an in-memory household and account,
// for the tests of the usual weeks views. Every write comes back on the
// household stream or the profile, as Firestore's own cache does.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/usual_week_pattern.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/models/menu/usual_weeks_serialization.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/household_meaning_repository.dart';
import 'package:butlery/repositories/interfaces/usual_weeks_repository.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/family/own_households.dart';
import 'package:butlery/services/menu/usual_week_days.dart';
import 'package:butlery/services/menu/usual_weeks_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/usual_weeks_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';

const usualMe = 'anna';

/// A Wednesday.
final usualNow = DateTime(2026, 3, 11, 10);

/// Friday 6 March begins a "Barnvecka", so Friday 13 March begins the other.
UsualWeekPattern usualPattern() =>
    UsualWeekPattern(start: DateTime(2026, 3, 6), first: 'a', second: 'b');

NamedUsualWeek usualWeek(
  String id,
  String name, {
  Set<String> away = const {},
  Set<DayOfWeek>? dinner,
  int? count,
}) => NamedUsualWeek(
  id: id,
  name: name,
  dinnerDays: dinner ?? DayOfWeek.values.toSet(),
  away: away,
  count: count,
);

/// Barnvecka and Egen vecka, the children away in the second.
UsualWeeks usualPair({bool withPattern = true}) => UsualWeeks(
  weeks: [
    usualWeek('a', 'Barnvecka'),
    usualWeek('b', 'Egen vecka', away: {'elsa', 'olle'}),
  ],
  pattern: withPattern ? usualPattern() : null,
  current: withPattern ? null : 'a',
);

final _family = [
  for (final (id, name, child) in const [
    ('anna', 'Anna', false),
    ('erik', 'Erik', false),
    ('elsa', 'Elsa', true),
    ('olle', 'Olle', true),
  ])
    HouseholdRosterMember(
      memberId: id,
      type: child ? HouseholdMemberType.profile : HouseholdMemberType.user,
      displayName: name,
      isMinor: child,
    ),
];

class UsualHarness extends Fake
    implements HouseholdMeaningRepository, UsualWeeksRepository {
  UsualHarness._();

  /// Each write asked for, in order.
  final writes = <(String, UsualWeeks?)>[];
  UsualWeeksFailure? failure;

  /// Whether the household stream has been subscribed to, and how often.
  int follows = 0;

  late final OwnHouseholds households;
  late final UsualWeeksService service;
  late final UsualWeekDays days;
  final profile = UsualProfile();
  final rosters = UsualRosters();
  StreamController<HouseholdsSnapshot>? _stream;
  UsualWeeks? _shared;

  /// Call inside the test body, so that the streams run on its clock.
  ///
  /// [answer] false leaves the household unread. [shared] is the household's
  /// usual weeks, [own] those of the account.
  static Future<UsualHarness> start(
    WidgetTester tester, {
    UsualWeeks? shared,
    UsualWeeks? own,
    bool adult = true,
    bool answer = true,
  }) async {
    SharedPreferences.setMockInitialValues({});
    // The service's sign-in check reads the locator.
    TestServiceLocator.registerMock<AuthRepository>(
      MockFactory.createAuthRepository(isAuthenticated: true, userId: usualMe),
    );
    final h = UsualHarness._().._shared = shared;
    h.profile.currentUserProfile = _profile(own: own, adult: adult);
    h.households = OwnHouseholds(
      repository: h,
      homeHouseholdFor: (_) => null,
      currentUserId: () => usualMe,
      accountChanges: const Stream.empty(),
    )..start();
    h.service = UsualWeeksService(
      repository: h,
      households: h.households,
      householdWeekEnabled: () => true,
      profiles: () => h.profile,
      profileEditor: () => h.profile,
      rereadProfile: () async {},
    );
    h.days = UsualWeekDays(currentUserId: () => usualMe);
    await h.days.ensureLoaded();
    if (answer) h.emit();
    await tester.pump();
    return h;
  }

  UsualWeeksViewModel viewModel({bool enabled = true}) => UsualWeeksViewModel(
    service: service,
    rosters: rosters,
    households: households,
    days: days,
    enabled: enabled,
  );

  /// The household's weeks as they are stored now.
  UsualWeeks? get shared => _shared;

  /// Another phone's save, or the first answer.
  void emit([UsualWeeks? shared]) {
    if (shared != null) _shared = shared;
    _stream!.add((
      households: [_household(_shared)],
      fromCache: false,
    ));
  }

  /// The household read ends with an error.
  void fail() => _stream!.addError(StateError('unreadable'));

  @override
  Stream<HouseholdsSnapshot> watchForUser(String userId) {
    follows++;
    return (_stream = StreamController<HouseholdsSnapshot>()).stream;
  }

  Future<void> _write(String what, UsualWeeks? usual) async {
    if (failure case final f?) throw UsualWeeksException(f);
    writes.add((what, usual));
  }

  @override
  Future<void> saveForHousehold(
    Household household,
    UsualWeeks usual, {
    required int epoch,
  }) async {
    await _write('household', usual);
    emit(usual);
  }

  @override
  Future<void> saveForAccount(
    String userId,
    UsualWeeks usual, {
    required int epoch,
    void Function()? onLateRefusal,
  }) => _write('account', usual);

  @override
  Future<void> endSharing(
    Household household, {
    required String userId,
    required UsualWeeks? kept,
    required int epoch,
    void Function()? onLateRefusal,
  }) async {
    await _write('end', kept);
    _shared = null;
    emit();
  }

  @override
  Future<void> savePicksForHousehold(
    Household household, {
    required UsualWeeks before,
    required UsualWeeks after,
  }) async {
    await _write('pick', after);
    emit(after);
  }

  @override
  Future<void> savePicksForAccount(
    String userId, {
    required UsualWeeks before,
    required UsualWeeks after,
    void Function()? onLateRefusal,
  }) => _write('pick account', after);
}

class UsualProfile extends Fake
    with ChangeNotifier
    implements OwnProfileReader, OwnProfileEditor {
  @override
  UserProfile? currentUserProfile;

  @override
  void usualWeeksSaved(String userId, SavedUsualWeeks saved) {
    currentUserProfile = currentUserProfile!.copyWith(usualWeeks: saved);
    notifyListeners();
  }
}

class UsualRosters extends Fake implements HouseholdRosterService {
  List<HouseholdRosterMember>? roster = _family;

  @override
  Future<List<HouseholdRosterMember>?> tryGetRoster(String householdId) async =>
      roster;
}

Household _household(UsualWeeks? usual) => Household(
  id: 'hh',
  name: 'Hemma',
  members: [
    for (final m in const [usualMe, 'erik'])
      HouseholdMember(
        userId: m,
        permission: SharedListPermission.view,
        addedAt: DateTime.utc(2026),
      ),
  ],
  createdBy: 'erik',
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  sourceGroupId: 'g',
  sourceGroupOwnerId: 'erik',
  householdWeekStartedAt: DateTime.utc(2026),
  usualWeeks: SavedUsualWeeks(usual: usual),
);

UserProfile _profile({required UsualWeeks? own, required bool adult}) =>
    UserProfile(
      uid: usualMe,
      displayName: 'Anna',
      email: '',
      publicRecipeCount: 0,
      friendsCount: 0,
      joinedAt: DateTime.utc(2026),
      lastActiveAt: DateTime.utc(2026),
      settingsMerged: true,
      birthYear: adult ? 1990 : DateTime.now().year - 15,
      usualWeeks: SavedUsualWeeks(usual: own),
    );
