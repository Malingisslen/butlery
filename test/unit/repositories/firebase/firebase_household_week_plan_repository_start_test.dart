/// BUT-2561: `startHouseholdWeek` is a callable the resolver swallows every
/// failure of, so a wrong name or payload would never show. These tests pin
/// what is sent, how long it may take, and that a server refusal leaves an
/// audit row.
// ignore_for_file: subtype_of_sealed_class
library;

import 'package:cloud_functions/cloud_functions.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/firebase/firebase_household_week_plan_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

class _MockFunctions extends Mock implements FirebaseFunctions {}

class _MockCallable extends Mock implements HttpsCallable {}

const _alice = 'user-alice';

void main() {
  late _MockFunctions functions;
  late _MockCallable callable;
  late FakeFirebaseFirestore audit;
  late FirebaseHouseholdWeekPlanRepository repo;
  late List<HttpsCallableOptions> options;
  late List<String> names;

  setUpAll(() => registerFallbackValue(HttpsCallableOptions()));

  setUp(() {
    functions = _MockFunctions();
    callable = _MockCallable();
    audit = FakeFirebaseFirestore();
    options = [];
    names = [];
    when(
      () => functions.httpsCallable(any(), options: any(named: 'options')),
    ).thenAnswer((inv) {
      names.add(inv.positionalArguments.single as String);
      options.add(inv.namedArguments[#options] as HttpsCallableOptions);
      return callable;
    });
    repo = FirebaseHouseholdWeekPlanRepository(
      homeHouseholdFor: (_) => null,
      firestore: FakeFirebaseFirestore(),
      authRepository: FakeAuthRepository()
        ..setAuthState(
          user: FakeUser(uid: _alice),
          userId: _alice,
          isAuthenticated: true,
        ),
      auditRepository: FirebaseAuditRepository(audit),
      functions: functions,
    );
  });

  Future<List<Map<String, dynamic>>> rows() async {
    await pumpEventQueue();
    final snap = await audit.collection('audit_logs').get();
    return snap.docs.map((d) => d.data()).toList();
  }

  test('asks the server to start the household\'s week, naming the household, '
      'and does not wait longer than 15 seconds for it', () async {
    when(() => callable.call<Object?>(any())).thenAnswer((_) async => _Done());

    await repo.startHouseholdWeek('hh1');

    expect(names, ['startHouseholdWeek']);
    expect(options.single.timeout, const Duration(seconds: 15));
    verify(() => callable.call<Object?>({'householdId': 'hh1'})).called(1);
    expect(await rows(), isEmpty);
  });

  test('a refusal by the server is rethrown and audited as denied against '
      'the household', () async {
    when(() => callable.call<Object?>(any())).thenThrow(
      FirebaseFunctionsException(
        code: 'permission-denied',
        message: 'under 18',
      ),
    );

    await expectLater(
      repo.startHouseholdWeek('hh1'),
      throwsA(isA<FirebaseFunctionsException>()),
    );

    final written = await rows();
    expect(written, hasLength(1));
    expect(written.single['granted'], false);
    expect(written.single['operation'], 'startHouseholdWeek');
    expect(written.single['userId'], _alice);
    expect(written.single['resourceType'], 'households');
    expect(written.single['resourceId'], 'hh1');
  });

  test('any other failure is rethrown without a denial row', () async {
    when(() => callable.call<Object?>(any())).thenThrow(
      FirebaseFunctionsException(code: 'unavailable', message: 'network'),
    );

    await expectLater(
      repo.startHouseholdWeek('hh1'),
      throwsA(isA<FirebaseFunctionsException>()),
    );

    expect(await rows(), isEmpty);
  });
}

class _Done extends Fake implements HttpsCallableResult<Object?> {
  @override
  Object? get data => null;
}
