/// Emulator-lane test: the usual weeks saved from two phones, one of them
/// without a connection (BUT-2539).
///
/// The fake merges a map where Firestore replaces it and takes no `FieldPath`,
/// so what a save leaves behind shows only against a real Firestore. The other
/// phone writes through the emulator's REST door, since this device has one
/// Firestore with one network.
@Tags(['integration', 'firebase'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/household.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/models/menu/usual_weeks_serialization.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/firebase/firebase_usual_weeks_repository.dart';

import '../../../infrastructure/firebase/firebase_test_helper.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/emulator_lane.dart';

const _uid = 'alice';
const _household = 'households/hh';
const _settings = 'users/$_uid/settings/preferences';

final _usual = UsualWeeks(
  weeks: const [
    NamedUsualWeek(id: 'a', name: 'Barnvecka', dinnerDays: {DayOfWeek.mon}),
    NamedUsualWeek(id: 'b', name: 'Egen vecka', dinnerDays: {}, away: {'c'}),
  ],
  picks: const {'2099-W01': 'a'},
);

Household _home() => Household(
  id: 'hh',
  name: 'Hemma',
  members: [
    HouseholdMember(
      userId: _uid,
      permission: SharedListPermission.view,
      addedAt: DateTime.utc(2026),
    ),
  ],
  createdBy: _uid,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

/// Sets, or with a null [value] removes, one field as another phone would.
Future<void> _otherPhone(String path, String field, String? value) async {
  final client = HttpClient();
  try {
    final request = await client.patchUrl(
      Uri.http(
        '${FirebaseTestHelper.emulatorHost}:${FirebaseTestHelper.firestorePort}',
        '/v1/projects/${Firebase.app().options.projectId}'
            '/databases/(default)/documents/$path',
        {'updateMask.fieldPaths': field},
      ),
    );
    request.headers
      ..set('Authorization', 'Bearer owner')
      ..contentType = ContentType.json;
    Object body = {'stringValue': value};
    for (final part in field.split('.').reversed) {
      final name = part.replaceAll('`', '');
      body = {
        'mapValue': {
          'fields': {name: body},
        },
      };
    }
    final fields = ((body as Map)['mapValue'] as Map)['fields'];
    request.add(
      utf8.encode(jsonEncode({'fields': value == null ? {} : fields})),
    );
    final response = await request.close();
    final answer = await utf8.decodeStream(response);
    if (response.statusCode != 200) {
      throw StateError('HTTP ${response.statusCode}: $answer');
    }
  } finally {
    client.close();
  }
}

void main() {
  group('the usual weeks from two phones (emulator)', () {
    late FirebaseFirestore firestore;
    late FirebaseUsualWeeksRepository repository;

    setUp(() async {
      firestore = await firestoreForLane();
      await clearLane();
      repository = FirebaseUsualWeeksRepository(
        firestore: firestore,
        authRepository: FakeAuthRepository()
          ..setAuthState(
            user: FakeUser(uid: _uid),
            userId: _uid,
            isAuthenticated: true,
          ),
      );
      final weeks = usualWeeksToFirestore(_usual, epoch: 2);
      await firestore.doc(_household).set({
        'name': 'Hemma',
        'usualWeeksEpoch': 2,
        'usualWeeks': weeks,
      });
      await firestore.doc(_settings).set({
        'portionSize': 'small',
        'usualWeeks': weeks,
      });
    });

    // The lane shares one Firestore instance across suites.
    tearDown(() => firestore.enableNetwork());

    Future<Map<String, dynamic>> stored(String path) async =>
        (await firestore.doc(path).get(const GetOptions(source: Source.server)))
            .data()!;
    Future<UsualWeeks> household() async =>
        SavedUsualWeeks.of(await stored(_household)).usual!;
    Future<void> reconnect() async {
      await firestore.enableNetwork();
      await firestore.waitForPendingWrites();
    }

    UsualWeeks picked(String week, String? pick) =>
        _usual.withPick(week, pick, now: DateTime(2026, 12, 26));

    test('picks for different weeks are both kept', () async {
      await firestore.disableNetwork();
      await repository.savePicksForHousehold(
        _home(),
        before: _usual,
        after: picked('2099-W02', 'b'),
      );
      await _otherPhone(_household, 'usualWeeks.picks.`2099-W03`', 'b');
      await reconnect();
      expect((await household()).picks, {
        '2099-W01': 'a',
        '2099-W02': 'b',
        '2099-W03': 'b',
      });
    });

    test('a pick taken away leaves the others', () async {
      final two = picked('2099-W02', 'b');
      await repository.saveForHousehold(_home(), two, epoch: 2);
      await repository.savePicksForHousehold(
        _home(),
        before: two,
        after: two.withPick('2099-W01', null, now: DateTime(2026, 12, 26)),
      );
      expect((await household()).picks, {'2099-W02': 'b'});
      expect((await household()).weeks, _usual.weeks);
    });

    test('the last whole save wins, picks included', () async {
      await firestore.disableNetwork();
      final next = picked('2099-W01', null).withLeftoverDinners(false);
      await repository.saveForHousehold(_home(), next, epoch: 2);
      await _otherPhone(_household, 'usualWeeks.picks.`2099-W03`', 'b');
      await reconnect();
      expect(await household(), next);
      expect((await stored(_household))['name'], 'Hemma');
    });

    test('a save to the account replaces the weeks and nothing else', () async {
      final next = picked('2099-W01', null).without('b');
      await repository.saveForAccount(_uid, next, epoch: 2);
      final after = await stored(_settings);
      expect(SavedUsualWeeks.of(after).usual, next);
      expect(after['portionSize'], 'small');
    });

    test('ending the sharing offline moves the last week in one go', () async {
      await firestore.disableNetwork();
      final last = _usual.without('b');
      await repository.endSharing(
        _home(),
        userId: _uid,
        kept: last,
        epoch: 0,
      );
      await reconnect();
      final home = await stored(_household);
      expect(home.containsKey('usualWeeks'), isFalse);
      expect(home['usualWeeksEpoch'], 2);
      expect(SavedUsualWeeks.of(await stored(_settings)).usual, last);
    });
  }, skip: emulatorOnlySkip);
}
