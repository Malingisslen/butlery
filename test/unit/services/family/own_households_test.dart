/// BUT-2539: what is known of the signed-in account's households, for every
/// service that asks, from one listener.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/household.dart';
import 'package:butlery/repositories/interfaces/household_meaning_repository.dart';
import 'package:butlery/services/family/own_households.dart';

class _Repository extends Fake implements HouseholdMeaningRepository {
  final streams = <String, StreamController<HouseholdsSnapshot>>{};
  final asked = <String>[];

  @override
  Stream<HouseholdsSnapshot> watchForUser(String userId) {
    asked.add(userId);
    return (streams[userId] = StreamController()).stream;
  }
}

Household _household(String id, {int year = 2026, String member = 'malin'}) =>
    Household(
      id: id,
      name: id,
      members: [
        HouseholdMember(
          userId: member,
          permission: SharedListPermission.view,
          addedAt: DateTime.utc(2026),
        ),
      ],
      createdBy: member,
      createdAt: DateTime.utc(year),
      updatedAt: DateTime.utc(2026),
    );

void main() {
  late _Repository repository;
  late StreamController<String?> accounts;
  late String? uid;
  late String? home;
  late int told;
  late OwnHouseholds households;

  setUp(() {
    repository = _Repository();
    accounts = StreamController<String?>.broadcast();
    uid = 'malin';
    home = null;
    told = 0;
    households = OwnHouseholds(
      repository: repository,
      homeHouseholdFor: (_) => home,
      currentUserId: () => uid,
      accountChanges: accounts.stream,
    )..addListener(() => told++);
  });

  tearDown(() async {
    households.dispose();
    await accounts.close();
  });

  Future<void> answer(
    List<Household> list, {
    bool fromCache = false,
    String user = 'malin',
  }) async {
    repository.streams[user]!.add((households: list, fromCache: fromCache));
    await pumpEventQueue();
  }

  test('starting twice follows once', () {
    households
      ..start()
      ..start();
    expect(repository.asked, ['malin']);
    expect(households.status, OwnHouseholdsStatus.notRead);
  });

  test('the same account again keeps what is known', () async {
    households.start();
    await answer([_household('a')]);
    accounts.add('malin');
    await pumpEventQueue();
    expect(repository.asked, ['malin']);
    expect(households.active?.id, 'a');
  });

  test('an empty answer counts only once the server gave it', () async {
    households.start();
    await answer([], fromCache: true);
    expect(households.status, OwnHouseholdsStatus.notRead);
    expect(households.hasSnapshot, isTrue);
    await answer([]);
    expect(households.status, OwnHouseholdsStatus.read);
    expect(households.active, isNull);
  });

  test('a stored household counts at once', () async {
    households.start();
    await answer([_household('a')], fromCache: true);
    expect(households.status, OwnHouseholdsStatus.read);
    expect(households.active?.id, 'a');
  });

  test('another "Mitt hem" is another household, and is told', () async {
    households.start();
    await answer([_household('a', year: 2025), _household('b')]);
    expect(households.active?.id, 'a');
    home = 'b';
    told = 0;
    households.homeHouseholdChanged();
    expect(households.active?.id, 'b');
    expect(told, 1);
  });

  test('a failed read is not "no household", and the next account event '
      'reads again', () async {
    households.start();
    await answer([_household('a')]);
    repository.streams['malin']!.addError(StateError('refused'));
    await pumpEventQueue();
    expect(households.status, OwnHouseholdsStatus.failed);
    expect(households.active, isNull);
    accounts.add('malin');
    await pumpEventQueue();
    expect(repository.asked, ['malin', 'malin']);
    expect(households.status, OwnHouseholdsStatus.notRead);
  });

  test('the next account never sees the one before', () async {
    households.start();
    final before = repository.streams['malin']!;
    await answer([_household('a')]);
    uid = 'johan';
    expect(households.isCurrentAccount, isFalse);
    accounts.add('johan');
    await pumpEventQueue();
    expect(households.account, 'johan');
    expect(households.active, isNull);
    expect(before.hasListener, isFalse);
    await answer([_household('b', member: 'johan')], user: 'johan');
    expect(households.active?.id, 'b');

    uid = null;
    accounts.add(null);
    await pumpEventQueue();
    expect(households.status, OwnHouseholdsStatus.notRead);
    expect(households.active, isNull);
  });
}
