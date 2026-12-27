/// BUT-2539: `FirebaseUsualWeeksRepository` writes the usual weeks and nothing
/// else, for a member or for oneself only.
///
/// What a write leaves of the document is proved in
/// `usual_weeks_integration_test.dart`: `fake_cloud_firestore` handles neither
/// `mergeFields` nor a `FieldPath` as Firestore does.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_async/fake_async.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/household.dart';
import 'package:butlery/models/menu/usual_week_pattern.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/models/menu/usual_weeks_serialization.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/firebase/firebase_usual_weeks_repository.dart';
import 'package:butlery/repositories/interfaces/usual_weeks_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

const _me = 'user-me';

class _Audit extends Mock implements FirebaseAuditRepository {}

class _Server extends Mock implements FirebaseFirestore {}

// ignore: subtype_of_sealed_class
class _Collection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _Doc extends Mock implements DocumentReference<Map<String, dynamic>> {}

/// A server where every update of the household or the account's settings ends
/// as [answer] does. [sent] gets what was asked for, by document.
FirebaseFirestore _serverAnswering(
  Future<void> Function() answer, {
  Map<String, Map<Object, Object?>>? sent,
}) {
  final server = _Server();
  final households = _Collection();
  final users = _Collection();
  final user = _Doc();
  final settings = _Collection();
  final household = _Doc();
  final own = _Doc();
  when(() => server.collection('households')).thenReturn(households);
  when(() => households.doc('hh')).thenReturn(household);
  when(() => server.collection('users')).thenReturn(users);
  when(() => users.doc(_me)).thenReturn(user);
  when(() => user.collection('settings')).thenReturn(settings);
  when(() => settings.doc('preferences')).thenReturn(own);
  for (final (name, doc) in [('household', household), ('own', own)]) {
    when(() => doc.update(any())).thenAnswer((call) {
      sent?[name] = call.positionalArguments.single as Map<Object, Object?>;
      return answer();
    });
  }
  return server;
}

/// [update] with its paths as text, and a removed key as null.
Map<String, Object?> _readable(Map<Object, Object?> update) => {
  for (final MapEntry(:key, :value) in update.entries)
    (key as FieldPath).components.join('/'): value == FieldValue.delete()
        ? null
        : value,
};

FirebaseException _error(String code) =>
    FirebaseException(plugin: 'cloud_firestore', code: code);

final _usual = UsualWeeks(
  weeks: const [
    NamedUsualWeek(id: 'a', name: 'Barnvecka', dinnerDays: {DayOfWeek.mon}),
    NamedUsualWeek(id: 'b', name: 'Egen vecka', dinnerDays: {}, away: {'c'}),
  ],
  pattern: UsualWeekPattern(
    start: DateTime.utc(2026, 12, 28),
    first: 'a',
    second: 'b',
  ),
  picks: const {'2027-W01': 'flip'},
);

final _household = Household(
  id: 'hh',
  name: 'Hemma',
  members: [
    for (final id in [_me, 'user-other'])
      HouseholdMember(
        userId: id,
        permission: SharedListPermission.view,
        addedAt: DateTime.utc(2026),
      ),
  ],
  createdBy: 'user-other',
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

FirebaseUsualWeeksRepository _repository(
  FirebaseFirestore fs, {
  String uid = _me,
  FirebaseAuditRepository? audit,
}) => FirebaseUsualWeeksRepository(
  firestore: fs,
  auditRepository: audit,
  authRepository: FakeAuthRepository()
    ..setAuthState(
      user: FakeUser(uid: uid),
      userId: uid,
      isAuthenticated: true,
    ),
);

Matcher _fails(UsualWeeksFailure reason) => throwsA(
  isA<UsualWeeksException>().having((e) => e.reason, 'reason', reason),
);

final _refused = _fails(UsualWeeksFailure.refused);

void main() {
  late FakeFirebaseFirestore fs;
  final inHousehold = {
    'name': 'Hemma',
    'usualWeeksEpoch': 2,
    'usualWeeks': usualWeeksToFirestore(_usual, epoch: 2),
  };

  setUp(() async {
    fs = FakeFirebaseFirestore();
    await fs.doc('households/hh').set(inHousehold);
    await fs.doc('users/$_me/settings/preferences').set({
      'portionSize': 'small',
    });
  });

  Future<Map<String, dynamic>> stored(String path) async =>
      (await fs.doc(path).get()).data()!;
  Future<Map<String, dynamic>> own() =>
      stored('users/$_me/settings/preferences');

  test(
    'a save for the household names its epoch and leaves the rest',
    () async {
      final next = _usual.withLeftoverDinners(false);
      await _repository(fs).saveForHousehold(_household, next, epoch: 2);
      final after = await stored('households/hh');
      expect(SavedUsualWeeks.of(after), SavedUsualWeeks(usual: next, epoch: 2));
      expect((after['usualWeeks'] as Map)['epoch'], 2);
      expect(after['name'], 'Hemma');
      expect(after['updatedAt'], isNotNull);
    },
  );

  test('a save for the account goes to the settings', () async {
    await _repository(fs).saveForAccount(_me, _usual, epoch: 0);
    expect(SavedUsualWeeks.of(await own()).usual, _usual);
  });

  test('ending the sharing takes the field, never the epoch', () async {
    await _repository(
      fs,
    ).endSharing(_household, userId: _me, kept: null, epoch: 0);
    final after = await stored('households/hh');
    expect(after.containsKey('usualWeeks'), isFalse);
    expect(after['usualWeeksEpoch'], 2);
    expect((await own()).containsKey('usualWeeks'), isFalse);
  });

  test('and gives the last week to the person when asked to', () async {
    final last = _usual.without('b');
    await _repository(
      fs,
    ).endSharing(_household, userId: _me, kept: last, epoch: 1);
    final after = await own();
    expect(SavedUsualWeeks.of(after).usual, last);
    expect((after['usualWeeks'] as Map)['epoch'], 1);
  });

  test('nobody saves for a household they are not in, or for another '
      'account', () async {
    final stranger = _repository(fs, uid: 'user-stranger');
    await expectLater(
      stranger.saveForHousehold(_household, _usual, epoch: 2),
      _refused,
    );
    await expectLater(
      stranger.savePicksForHousehold(_household, before: _usual, after: _usual),
      _refused,
    );
    await expectLater(
      stranger.endSharing(
        _household,
        userId: 'user-stranger',
        kept: null,
        epoch: 0,
      ),
      _refused,
    );
    await expectLater(
      stranger.saveForAccount(_me, _usual, epoch: 0),
      _refused,
    );
    await expectLater(
      stranger.savePicksForAccount(_me, before: _usual, after: _usual),
      _refused,
    );
    expect((await stored('households/hh'))['usualWeeks'], isNotNull);
    expect((await own()).containsKey('usualWeeks'), isFalse);
  });

  test('a household that is gone is refused', () async {
    await fs.doc('households/hh').delete();
    await expectLater(
      _repository(fs).saveForHousehold(_household, _usual, epoch: 2),
      _refused,
    );
  });

  group('a pick', () {
    final before = UsualWeeks(
      weeks: _usual.weeks,
      picks: const {'2027-W01': 'a', '2027-W02': 'b', '2027-W03': 'a'},
      current: 'a',
    );
    final after = UsualWeeks(
      weeks: _usual.weeks,
      picks: const {'2027-W02': 'b', '2027-W03': 'b', '2027-W04': 'a'},
      current: 'b',
    );

    Future<Map<String, Map<Object, Object?>>> sent(UsualWeeks after) async {
      final sent = <String, Map<Object, Object?>>{};
      final repository = _repository(_serverAnswering(() async {}, sent: sent));
      await repository.savePicksForHousehold(
        _household,
        before: before,
        after: after,
      );
      await repository.savePicksForAccount(_me, before: before, after: after);
      return sent;
    }

    const changedPicks = {
      'usualWeeks/picks/2027-W01': null,
      'usualWeeks/picks/2027-W03': 'b',
      'usualWeeks/picks/2027-W04': 'a',
    };

    test('sends the picks that changed and the current week', () async {
      final updates = await sent(after);
      expect(_readable(updates['own']!), {
        ...changedPicks,
        'usualWeeks/current': 'b',
      });
      expect(_readable(updates['household']!), {
        ...changedPicks,
        'usualWeeks/current': 'b',
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });

    test('leaves a current week that did not change here', () async {
      final updates = await sent(
        UsualWeeks(
          weeks: before.weeks,
          picks: after.picks,
          current: before.current,
        ),
      );
      expect(_readable(updates['own']!), changedPicks);
    });

    test('tells a refusal from any other failure', () async {
      for (final (code, reason) in [
        ('permission-denied', UsualWeeksFailure.refused),
        ('not-found', UsualWeeksFailure.refused),
        ('unavailable', UsualWeeksFailure.unknown),
      ]) {
        await expectLater(
          _repository(
            _serverAnswering(() async => throw _error(code)),
          ).savePicksForAccount(_me, before: before, after: after),
          _fails(reason),
          reason: code,
        );
      }
    });

    test('refused after the wait tells the caller, and only a refusal is '
        'logged as one', () {
      for (final (code, refusals) in [
        ('permission-denied', 1),
        ('unavailable', 0),
      ]) {
        fakeAsync((async) {
          final audit = _Audit();
          Future<void> logged({required bool granted}) =>
              audit.logPermissionCheck(
                userId: _me,
                operation: 'update',
                resourceType: 'usualWeeks',
                granted: granted,
                metadata: any(named: 'metadata'),
              );
          when(() => logged(granted: true)).thenAnswer((_) async {});
          when(() => logged(granted: false)).thenAnswer((_) async {});
          var late = 0;
          _repository(
            _serverAnswering(
              () => Future.delayed(
                const Duration(minutes: 1),
                () => throw _error(code),
              ),
            ),
            audit: audit,
          ).savePicksForAccount(
            _me,
            before: before,
            after: after,
            onLateRefusal: () => late++,
          );
          async.elapse(const Duration(seconds: 10));
          expect(late, 0);
          async.elapse(const Duration(minutes: 1));
          expect(late, 1);
          verify(() => logged(granted: true)).called(1);
          refusals == 0
              ? verifyNever(() => logged(granted: false))
              : verify(() => logged(granted: false)).called(refusals);
        });
      }
    });
  });
}
