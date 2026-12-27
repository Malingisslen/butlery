/// BUT-2539: whose usual weeks apply, and where a change of them goes.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/household.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/models/menu/usual_weeks_serialization.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/household_meaning_repository.dart';
import 'package:butlery/repositories/interfaces/usual_weeks_repository.dart';
import 'package:butlery/services/family/own_households.dart';
import 'package:butlery/services/menu/usual_weeks_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../test_support/base_unit_test.dart';

const _me = 'malin';

class _Households extends Fake implements HouseholdMeaningRepository {
  late StreamController<HouseholdsSnapshot> stream;

  @override
  Stream<HouseholdsSnapshot> watchForUser(String userId) =>
      (stream = StreamController()).stream;
}

class _Profile extends Fake
    with ChangeNotifier
    implements OwnProfileReader, OwnProfileEditor {
  @override
  UserProfile? currentUserProfile;

  @override
  void usualWeeksSaved(String userId, SavedUsualWeeks saved) =>
      currentUserProfile = currentUserProfile!.copyWith(usualWeeks: saved);
}

/// Says which write was asked for.
class _Repository implements UsualWeeksRepository {
  final asked = <(String, UsualWeeks?, int?)>[];
  UsualWeeksFailure? failure;
  UsualWeeks? before;
  void Function()? late;

  Future<void> _write(
    String what,
    UsualWeeks? usual,
    int? epoch, [
    void Function()? onLateRefusal,
  ]) async {
    if (failure case final failure?) throw UsualWeeksException(failure);
    asked.add((what, usual, epoch));
    late = onLateRefusal;
  }

  @override
  Future<void> saveForHousehold(
    Household household,
    UsualWeeks usual, {
    required int epoch,
  }) => _write('household ${household.id}', usual, epoch);

  @override
  Future<void> saveForAccount(
    String userId,
    UsualWeeks usual, {
    required int epoch,
    void Function()? onLateRefusal,
  }) => _write('account $userId', usual, epoch, onLateRefusal);

  @override
  Future<void> endSharing(
    Household household, {
    required String userId,
    required UsualWeeks? kept,
    required int epoch,
    void Function()? onLateRefusal,
  }) => _write('end ${household.id}', kept, epoch, onLateRefusal);

  @override
  Future<void> savePicksForHousehold(
    Household household, {
    required UsualWeeks before,
    required UsualWeeks after,
  }) {
    this.before = before;
    return _write('pick ${household.id}', after, null);
  }

  @override
  Future<void> savePicksForAccount(
    String userId, {
    required UsualWeeks before,
    required UsualWeeks after,
    void Function()? onLateRefusal,
  }) {
    this.before = before;
    return _write('pick $userId', after, null, onLateRefusal);
  }
}

NamedUsualWeek _week(String id, {Set<String> away = const {}}) =>
    NamedUsualWeek(
      id: id,
      name: 'Vecka $id',
      dinnerDays: const {DayOfWeek.mon},
      away: away,
    );

final _own = UsualWeeks(weeks: [_week('own')]);
final _shared = UsualWeeks(
  weeks: [
    _week('a'),
    _week('b', away: {'barn'}),
  ],
  current: 'a',
);

Household _household({
  String id = 'hh',
  List<String> members = const [_me, 'johan'],
  UsualWeeks? usual,
  int epoch = 0,
  bool started = true,
}) => Household(
  id: id,
  name: id,
  members: [
    for (final m in members)
      HouseholdMember(
        userId: m,
        permission: SharedListPermission.view,
        addedAt: DateTime.utc(2026),
      ),
  ],
  createdBy: members.last,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  sourceGroupId: 'g',
  sourceGroupOwnerId: members.last,
  householdWeekStartedAt: started ? DateTime.utc(2026) : null,
  usualWeeks: SavedUsualWeeks(usual: usual, epoch: epoch),
);

UserProfile _profile({
  UsualWeeks? usual,
  int epoch = 0,
  bool adult = true,
  bool merged = true,
  String uid = _me,
}) => UserProfile(
  uid: uid,
  displayName: uid,
  email: '',
  publicRecipeCount: 0,
  friendsCount: 0,
  joinedAt: DateTime.utc(2026),
  lastActiveAt: DateTime.utc(2026),
  settingsMerged: merged,
  birthYear: adult ? 1990 : clock.now().year - 15,
  usualWeeks: SavedUsualWeeks(usual: usual, epoch: epoch),
);

void main() {
  late _Households source;
  late OwnHouseholds households;
  late _Profile profile;
  late _Repository repository;
  late StreamController<String?> accounts;
  late String? uid;
  late bool weekOn;
  late int rereads;
  late UsualWeeksService service;

  setUp(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    TestServiceLocator.registerMock<AuthRepository>(
      MockFactory.createAuthRepository(isAuthenticated: true, userId: _me),
    );
    source = _Households();
    accounts = StreamController.broadcast();
    uid = _me;
    weekOn = true;
    rereads = 0;
    households = OwnHouseholds(
      repository: source,
      homeHouseholdFor: (_) => null,
      currentUserId: () => uid,
      accountChanges: accounts.stream,
    );
    profile = _Profile()..currentUserProfile = _profile();
    repository = _Repository();
    service = UsualWeeksService(
      repository: repository,
      households: households,
      householdWeekEnabled: () => weekOn,
      profiles: () => profile,
      profileEditor: () => profile,
      rereadProfile: () async => rereads++,
    );
    await service.initialize();
  });

  tearDown(() async {
    households.dispose();
    await accounts.close();
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  Future<void> inHouseholds(List<Household> list, {bool fromCache = false}) {
    source.stream.add((households: list, fromCache: fromCache));
    return pumpEventQueue();
  }

  UsualWeeksKnown known() => service.state as UsualWeeksKnown;
  Future<UsualWeeksSave> save(UsualWeeks next, {UsualWeeksKnown? basis}) =>
      service.save(basis ?? known(), next, roster: {_me, 'johan', 'barn'});

  group('which apply', () {
    test('the own ones when alone, once the household is known', () async {
      profile.currentUserProfile = _profile(usual: _own);
      expect(service.state, isA<UsualWeeksNotRead>());
      await inHouseholds([], fromCache: true);
      expect(service.state, isA<UsualWeeksNotRead>());
      await inHouseholds([]);
      expect(known().usual, _own);
      expect(known().isShared, isFalse);
    });

    test('the household\'s when it has some, and the own ones again after '
        'leaving', () async {
      profile.currentUserProfile = _profile(usual: _own);
      await inHouseholds([_household()]);
      expect(known().usual, _own);
      await inHouseholds([_household(usual: _shared)]);
      expect(known().usual, _shared);
      expect(known().isShared, isTrue);
      expect(known().own.usual, _own);
      await inHouseholds([]);
      expect(known().usual, _own);
    });

    test('the own ones in a household without a shared week', () async {
      profile.currentUserProfile = _profile(usual: _own);
      for (final h in [
        _household(usual: _shared, started: false),
        _household(usual: _shared, members: [_me]),
      ]) {
        await inHouseholds([h]);
        expect(known().usual, _own);
        expect(known().household, isNull);
      }
    });

    test('the own ones, without waiting, when the shared week is off', () {
      weekOn = false;
      profile.currentUserProfile = _profile(usual: _own);
      expect(known().usual, _own);
    });

    test('unreadable is neither none nor waiting', () async {
      profile.currentUserProfile = _profile(merged: false);
      expect(service.state, isA<UsualWeeksUnreadable>());
      profile.currentUserProfile = _profile();
      source.stream.addError(StateError('refused'));
      await pumpEventQueue();
      expect(service.state, isA<UsualWeeksUnreadable>());
    });

    test('nothing of the account before after a switch', () async {
      await inHouseholds([_household(usual: _shared)]);
      uid = 'johan';
      expect(service.state, isA<UsualWeeksNotRead>());
      accounts.add('johan');
      await pumpEventQueue();
      profile.currentUserProfile = _profile(uid: 'johan');
      expect(service.state, isA<UsualWeeksNotRead>());
      await inHouseholds([]);
      expect(known().usual, isNull);
    });

    test('nothing while the profile is still the account before', () async {
      uid = 'johan';
      accounts.add('johan');
      await pumpEventQueue();
      await inHouseholds([]);
      expect(service.state, isA<UsualWeeksNotRead>());
    });

    test('a teen sees the household\'s and changes only the own', () async {
      profile.currentUserProfile = _profile(adult: false);
      await inHouseholds([]);
      expect(known().mayChange, isTrue);
      await inHouseholds([_household(usual: _shared)]);
      expect(known().usual, _shared);
      expect(known().mayChange, isFalse);
      expect(await save(_shared), UsualWeeksSave.refused);
      expect(
        await service.setPick('2027-W01', 'b'),
        UsualWeeksSave.refused,
      );
      expect(repository.asked, isEmpty);
    });

    test('a teen in a household without any keeps a single own one', () async {
      profile.currentUserProfile = _profile(adult: false);
      await inHouseholds([_household()]);
      expect(known().mayChange, isTrue);
      expect(await save(_shared), UsualWeeksSave.refused);
      expect(repository.asked, isEmpty);
      expect(await save(_own), UsualWeeksSave.saved);
      expect(repository.asked.single.$1, 'account $_me');
    });
  });

  group('a save', () {
    test('goes to the own account when alone, two weeks as well', () async {
      profile.currentUserProfile = _profile(epoch: 4);
      await inHouseholds([]);
      expect(await save(_shared), UsualWeeksSave.saved);
      expect(repository.asked, [('account $_me', _shared, 4)]);
      expect(known().usual, _shared);
      expect(known().own.epoch, 4);
    });

    test('of a second week goes to the household and leaves the own', () async {
      profile.currentUserProfile = _profile(usual: _own, epoch: 4);
      await inHouseholds([_household(epoch: 1)]);
      expect(await save(_shared), UsualWeeksSave.saved);
      expect(repository.asked, [('household hh', _shared, 1)]);
      expect(profile.currentUserProfile!.usualWeeks.usual, _own);
    });

    test('of a single week in a household stays with the person', () async {
      await inHouseholds([_household()]);
      expect(await save(_own), UsualWeeksSave.saved);
      expect(repository.asked, [('account $_me', _own, 0)]);
    });

    test('names the epoch from when the sheet opened', () async {
      await inHouseholds([_household(usual: _shared, epoch: 1)]);
      final opened = known();
      await inHouseholds([_household(usual: _shared, epoch: 2)]);
      await save(_shared.withLeftoverDinners(false), basis: opened);
      expect(repository.asked.single.$3, 1);
    });

    test('down to one ends the sharing and gives the person the last one, '
        'unless they have their own', () async {
      final last = _shared.without('b');
      await inHouseholds([_household(usual: _shared)]);
      expect(await save(last), UsualWeeksSave.saved);
      expect(repository.asked.single, ('end hh', last, 0));
      expect(known().own.usual, last);

      repository.asked.clear();
      profile.currentUserProfile = _profile(usual: _own, epoch: 3);
      expect(await save(last), UsualWeeksSave.saved);
      expect(repository.asked.single, ('end hh', null, 3));
      expect(known().own.usual, _own);
    });

    test('drops someone who is no longer in the household', () async {
      await inHouseholds([_household(usual: _shared)]);
      await service.save(known(), _shared, roster: {_me, 'johan'});
      final weeks = repository.asked.single.$2!.weeks;
      expect(weeks.expand((w) => w.away), isEmpty);
    });

    test('does not replace weeks someone else shared meanwhile', () async {
      await inHouseholds([_household()]);
      final opened = known();
      await inHouseholds([_household(usual: _shared)]);
      expect(
        await save(_shared, basis: opened),
        UsualWeeksSave.changedMeanwhile,
      );
      expect(repository.asked, isEmpty);
    });

    test('down to one does not take away a week added meanwhile', () async {
      await inHouseholds([_household(usual: _shared)]);
      final opened = known();
      await inHouseholds([_household(usual: _shared.withWeek(_week('c')))]);
      expect(
        await save(_shared.without('b'), basis: opened),
        UsualWeeksSave.changedMeanwhile,
      );
      expect(repository.asked, isEmpty);
    });

    test('takes as many as four weeks', () async {
      await inHouseholds([_household()]);
      final four = UsualWeeks(
        weeks: [
          for (final id in ['a', 'b', 'c', 'd']) _week(id),
        ],
      );
      expect(await save(four), UsualWeeksSave.saved);
    });

    test('is refused once another account is signed in', () async {
      await inHouseholds([]);
      final opened = known();
      profile.currentUserProfile = _profile(uid: 'johan');
      expect(await save(_own, basis: opened), UsualWeeksSave.refused);
      expect(repository.asked, isEmpty);
    });

    test('that the server refuses reads the profile again, now or '
        'later', () async {
      await inHouseholds([]);
      repository.failure = UsualWeeksFailure.refused;
      expect(await save(_own), UsualWeeksSave.refused);
      expect(rereads, 1);
      expect(known().usual, isNull);

      repository.failure = UsualWeeksFailure.unknown;
      expect(await save(_own), UsualWeeksSave.failed);
      expect(rereads, 2);

      repository.failure = null;
      expect(await save(_own), UsualWeeksSave.saved);
      repository.late!();
      expect(rereads, 3);
      profile.currentUserProfile = _profile(uid: 'johan');
      repository.late!();
      expect(rereads, 3);
    });
  });

  group('Byt', () {
    test('goes where the weeks in force are', () async {
      await inHouseholds([_household(usual: _shared)]);
      expect(await service.setPick('2099-W01', 'b'), UsualWeeksSave.saved);
      expect(repository.asked.single.$1, 'pick hh');
      expect(repository.before, _shared);
      expect(repository.asked.single.$2!.picks, {'2099-W01': 'b'});

      repository.asked.clear();
      profile.currentUserProfile = _profile(usual: _shared, epoch: 2);
      await inHouseholds([]);
      expect(await service.setPick('2099-W01', 'b'), UsualWeeksSave.saved);
      expect(repository.asked.single.$1, 'pick $_me');
      expect(repository.before, _shared);
      expect(known().usual!.picks, {'2099-W01': 'b'});
      expect(known().own.epoch, 2);
    });

    test('in a household without any goes to the own account', () async {
      profile.currentUserProfile = _profile(usual: _shared);
      await inHouseholds([_household()]);
      expect(await service.setPick('2099-W01', 'b'), UsualWeeksSave.saved);
      expect(repository.asked.single.$1, 'pick $_me');
    });

    test('that changes nothing writes nothing', () async {
      profile.currentUserProfile = _profile(usual: _shared);
      await inHouseholds([]);
      expect(await service.setPick('2099-W01', null), UsualWeeksSave.saved);
      expect(repository.asked, isEmpty);
    });

    test('needs weeks to change between', () async {
      await inHouseholds([]);
      expect(await service.setPick('2099-W01', 'b'), UsualWeeksSave.refused);
    });
  });
}
