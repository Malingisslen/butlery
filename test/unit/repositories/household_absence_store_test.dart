// BUT-2840: after an offline start, a person the server has said is in no
// household keeps their own week and pantry. Everyone else stays "unknown".

import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// The phone storage under SharedPreferences, to stage a read that fails.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/types.dart';

import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/repositories/firebase/firebase_pantry_repository.dart';
import 'package:butlery/repositories/household_absence_store.dart';
import 'package:butlery/repositories/household_pantry_scope.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/repositories/pantry_router.dart';

/// Who the phone's sign-in says it is.
String? _signedIn;

HouseholdAbsenceStore _store(HouseholdAbsenceKind kind) =>
    HouseholdAbsenceStore(kind, currentUserId: () => _signedIn);

/// Phone storage that holds a "none" and cannot be read.
class _UnreadableStore extends InMemorySharedPreferencesStore {
  _UnreadableStore()
    : super.withData({'flutter.household_none_v1_week_anna': true});

  @override
  Future<Map<String, Object>> getAll() async => throw StateError('unreadable');

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) async => throw StateError('unreadable');
}

Future<Set<String>> _keys() async =>
    (await SharedPreferences.getInstance()).getKeys();

const _shared = (
  householdId: 'h1',
  shared: true,
  pantryMerged: false,
  mealBoxesMerged: false,
);

Future<String?> _weekUnknown(String _) async =>
    throw const HouseholdWeekScopeUnknownException();

Future<HouseholdShareStanding?> _standingUnknown(String _) async =>
    throw const HouseholdShareStandingUnknownException();

/// A new one per start of the app, over the same phone storage.
HouseholdWeekScope _week(Future<String?> Function(String) resolve) =>
    HouseholdWeekScope(
      enabled: () => true,
      resolve: resolve,
      absence: _store(HouseholdAbsenceKind.week),
    );

HouseholdPantryScope _pantry(
  Future<HouseholdShareStanding?> Function(String) standing,
) => HouseholdPantryScope(
  weekEnabled: () => true,
  listEnabled: () => true,
  standing: standing,
  absence: _store(HouseholdAbsenceKind.pantry),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _signedIn = 'anna';
  });

  group('the week', () {
    final unknown = throwsA(isA<HouseholdWeekScopeUnknownException>());

    test('is the own one offline once the server has said none', () async {
      await _week((_) async => null).householdIdFor('anna');
      await pumpEventQueue();

      expect(await _week(_weekUnknown).householdIdFor('anna'), isNull);
    });

    test('is unknown on a phone that never had an answer', () async {
      await expectLater(_week(_weekUnknown).householdIdFor('anna'), unknown);
    });

    test('is unknown when the phone cannot read what it stored', () async {
      SharedPreferences.resetStatic();
      SharedPreferencesStorePlatform.instance = _UnreadableStore();

      await expectLater(_week(_weekUnknown).householdIdFor('anna'), unknown);
    });

    test('is unknown for another account on the phone', () async {
      await _week((_) async => null).householdIdFor('anna');
      await pumpEventQueue();

      _signedIn = 'bo';
      await expectLater(_week(_weekUnknown).householdIdFor('bo'), unknown);
    });

    test('is unknown again once a household has been seen', () async {
      await _week((_) async => null).householdIdFor('anna');
      await pumpEventQueue();
      await _week((_) async => 'h1').householdIdFor('anna');
      await pumpEventQueue();

      await expectLater(_week(_weekUnknown).householdIdFor('anna'), unknown);
    });

    test('another failure is never answered from memory', () async {
      await _week((_) async => null).householdIdFor('anna');
      await pumpEventQueue();

      await expectLater(
        _week((_) async => throw StateError('x')).householdIdFor('anna'),
        throwsStateError,
      );
    });

    test('a household joined elsewhere is found when the connection is '
        'back', () async {
      await _week((_) async => null).householdIdFor('anna');
      await pumpEventQueue();
      var online = false;
      final scope = _week(
        (uid) async => online ? 'h1' : await _weekUnknown(uid),
      );

      expect(await scope.householdIdFor('anna'), isNull);
      online = true;
      expect(await scope.householdIdFor('anna'), 'h1');
    });

    test(
      'a changed membership forgets "none", a changed home does not',
      () async {
        await _week((_) async => null).householdIdFor('anna');
        await pumpEventQueue();
        final scope = _week(_weekUnknown);

        scope.invalidate(membershipMayHaveChanged: false);
        await pumpEventQueue();
        expect(await scope.householdIdFor('anna'), isNull);

        scope.invalidate();
        await pumpEventQueue();
        await expectLater(scope.householdIdFor('anna'), unknown);
      },
    );

    test('a home loaded while the question waits does not cost "none", a '
        'changed membership does', () async {
      await _week((_) async => null).householdIdFor('anna');
      await pumpEventQueue();

      final loaded = _week(_weekUnknown);
      final own = loaded.householdIdFor('anna');
      loaded.invalidate(membershipMayHaveChanged: false);
      expect(await own, isNull);

      final joined = _week(_weekUnknown);
      final asked = joined.householdIdFor('anna');
      joined.invalidate();
      await expectLater(asked, unknown);
    });

    test('an answer dropped while it was awaited is not remembered', () async {
      final answer = Completer<String?>();
      final scope = _week((_) => answer.future);
      final asked = scope.householdIdFor('anna');
      scope.invalidate();
      answer.complete(null);
      await asked;
      await pumpEventQueue();

      await expectLater(_week(_weekUnknown).householdIdFor('anna'), unknown);
    });
  });

  group('the pantry', () {
    final unknown = throwsA(isA<HouseholdShareStandingUnknownException>());

    test('a ticked-off item goes into the own pantry offline', () async {
      await _pantry((_) async => null).standingFor('anna');
      await pumpEventQueue();
      final db = FakeFirebaseFirestore();
      final scope = _pantry(_standingUnknown);
      final router = PantryRouter(
        personal: FirebasePantryRepository(firestore: db),
        scope: () => scope,
        household: (_) => throw StateError('unexpected household'),
      );

      await router.add(
        'anna',
        PantryItem(
          id: '',
          ingredientName: 'färsk ingefära',
          quantity: 1,
          unit: 'st',
          location: PantryLocation.pantry,
          addedAt: DateTime(2027),
        ),
      );

      final rows = await router.getAll('anna');
      expect(rows.single.ingredientName, 'färsk ingefära');
    });

    test('stays unknown without an earlier answer', () async {
      await expectLater(
        _pantry(_standingUnknown).householdIdFor('anna'),
        unknown,
      );
    });

    test('stays unknown for someone last seen in a household', () async {
      await _pantry((_) async => null).standingFor('anna');
      await pumpEventQueue();
      await _pantry((_) async => _shared).standingFor('anna');
      await pumpEventQueue();

      await expectLater(
        _pantry(_standingUnknown).householdIdFor('anna'),
        unknown,
      );
      await expectLater(
        _pantry(_standingUnknown).mealBoxHouseholdIdFor('anna'),
        unknown,
      );
    });

    test('a household joined elsewhere is found when the connection is '
        'back', () async {
      await _pantry((_) async => null).standingFor('anna');
      await pumpEventQueue();
      var online = false;
      final scope = _pantry(
        (uid) async => online ? _shared : await _standingUnknown(uid),
      );

      expect(await scope.householdIdFor('anna'), isNull);
      online = true;
      expect(await scope.householdIdFor('anna'), 'h1');
    });

    test('a refused household pantry forgets "none"', () async {
      await _pantry((_) async => null).standingFor('anna');
      await pumpEventQueue();
      final scope = _pantry(_standingUnknown)..forget();
      await pumpEventQueue();

      await expectLater(scope.householdIdFor('anna'), unknown);
    });
  });

  // The last account on a shared phone must not decide for the next one.
  for (final next in [null, 'bo']) {
    final who = next ?? 'nobody';
    test('an answer that arrives with $who signed in leaves no key', () async {
      final week = Completer<String?>();
      final standing = Completer<HouseholdShareStanding?>();
      final asked = [
        _week((_) => week.future).householdIdFor('anna'),
        _pantry((_) => standing.future).standingFor('anna'),
      ];

      _signedIn = next;
      week.complete(null);
      standing.complete(null);
      await Future.wait(asked);
      await pumpEventQueue();

      expect(await _keys(), isEmpty);
    });

    test('a remembered "none" is not used with $who signed in', () async {
      await _week((_) async => null).householdIdFor('anna');
      await pumpEventQueue();

      _signedIn = next;
      await expectLater(
        _week(_weekUnknown).householdIdFor('anna'),
        throwsA(isA<HouseholdWeekScopeUnknownException>()),
      );
    });
  }

  test('a question about another account is never an answer to keep', () async {
    // What `shareStanding` says of anyone but the signed-in account.
    _signedIn = 'bo';
    final answer = Completer<HouseholdShareStanding?>();
    final asked = _pantry((_) => answer.future).standingFor('anna');
    _signedIn = 'anna';
    answer.complete(null);
    await asked;
    await pumpEventQueue();

    expect(await _keys(), isEmpty);
  });

  // Marking a group as the household on this phone: the server makes the
  // household a moment later, so the first answers after it still say none.
  test('after a change of membership "none" is not remembered again until '
      'the app is started again', () async {
    final scope = _week((_) async => null);
    await scope.householdIdFor('anna');
    scope.invalidate();
    await scope.householdIdFor('anna');
    await pumpEventQueue();
    expect(await _keys(), isEmpty);

    await _week((_) async => null).householdIdFor('anna');
    await pumpEventQueue();
    expect(await _keys(), hasLength(1));
  });

  test('the week\'s answer says nothing of the pantry\'s', () async {
    await _week((_) async => null).householdIdFor('anna');
    await pumpEventQueue();

    await expectLater(
      _pantry(_standingUnknown).householdIdFor('anna'),
      throwsA(isA<HouseholdShareStandingUnknownException>()),
    );
  });
}
