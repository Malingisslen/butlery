/// BUT-2490: `FirebaseChatGroupRepository.setRecurringDayRules` sends the
/// group's fixed days to the `setGroupRecurringDayRules` callable, as the
/// `fixedDays` map `RecurringDayRules.toFirestoreMap` builds, and lets a
/// callable failure reach the caller.
library;

import 'package:cloud_functions/cloud_functions.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/firebase/firebase_chat_group_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

class _MockFunctions extends Mock implements FirebaseFunctions {}

class _MockCallable extends Mock implements HttpsCallable {}

/// Fake instead of Mock: `HttpsCallableResult.data` reads a private field.
class _FakeCallableResult extends Fake
    implements HttpsCallableResult<Map<String, dynamic>> {
  @override
  Map<String, dynamic> get data => <String, dynamic>{};
}

void main() {
  setUpAll(() {
    registerFallbackValue(HttpsCallableOptions());
  });

  late _MockFunctions functions;
  late _MockCallable callable;
  late FakeAuthRepository auth;
  late FirebaseChatGroupRepository repository;

  const tacoFriday = RecurringDayRule(
    day: DayOfWeek.fri,
    meal: MealSlot.middag,
    text: 'Tacos, anpassad kost',
    need: ['gluten'],
  );
  const pausedQuickMonday = RecurringDayRule(
    day: DayOfWeek.mon,
    meal: MealSlot.lunch,
    text: 'Snabbt',
    paused: true,
  );

  setUp(() {
    functions = _MockFunctions();
    callable = _MockCallable();
    auth = FakeAuthRepository()..setAuthState(userId: 'admin-uid');
    repository = FirebaseChatGroupRepository(
      firestore: FakeFirebaseFirestore(),
      authRepository: auth,
      functions: functions,
    );
    when(
      () => functions.httpsCallable(any(), options: any(named: 'options')),
    ).thenReturn(callable);
  });

  test('calls setGroupRecurringDayRules with the fixedDays map', () async {
    when(
      () => callable.call<Map<String, dynamic>>(any()),
    ).thenAnswer((_) async => _FakeCallableResult());

    await repository.setRecurringDayRules('g1', [
      tacoFriday,
      pausedQuickMonday,
    ]);

    verify(
      () => functions.httpsCallable('setGroupRecurringDayRules'),
    ).called(1);
    final payload =
        verify(
              () => callable.call<Map<String, dynamic>>(captureAny()),
            ).captured.single
            as Map<String, dynamic>;
    expect(payload, {
      'groupId': 'g1',
      'fixedDays': {
        '5-middag': {
          'text': 'Tacos, anpassad kost',
          'paused': false,
          'need': ['gluten'],
        },
        '1-lunch': {'text': 'Snabbt', 'paused': true},
      },
    });
  });

  test('an empty list is sent as an empty map', () async {
    when(
      () => callable.call<Map<String, dynamic>>(any()),
    ).thenAnswer((_) async => _FakeCallableResult());

    await repository.setRecurringDayRules('g1', const []);

    final payload =
        verify(
              () => callable.call<Map<String, dynamic>>(captureAny()),
            ).captured.single
            as Map<String, dynamic>;
    expect(payload, {'groupId': 'g1', 'fixedDays': <String, dynamic>{}});
  });

  test('a callable refusal reaches the caller', () async {
    when(() => callable.call<Map<String, dynamic>>(any())).thenThrow(
      FirebaseFunctionsException(
        code: 'permission-denied',
        message: 'Not allowed.',
      ),
    );

    await expectLater(
      repository.setRecurringDayRules('g1', const [tacoFriday]),
      throwsA(
        isA<FirebaseFunctionsException>().having(
          (e) => e.code,
          'code',
          'permission-denied',
        ),
      ),
    );
  });

  test('signed out, nothing is called', () async {
    auth.setAuthState(userId: null);

    await expectLater(
      repository.setRecurringDayRules('g1', const [tacoFriday]),
      throwsA(isA<PermissionDeniedException>()),
    );
    verifyNever(() => functions.httpsCallable(any()));
  });

  group('callable answers', () {
    void answer(Map<String, dynamic> data) {
      when(
        () => callable.call<Map<String, dynamic>>(any()),
      ).thenAnswer((_) async => _AnswerResult(data));
    }

    test('an empty group id is not a created group', () async {
      answer({'groupId': ''});

      await expectLater(
        repository.createGroup(name: 'Familjen', memberIds: const ['b']),
        throwsA(isA<ResourceNotFoundException>()),
      );
    });

    test('an empty conversation id is not a category chat', () async {
      answer({'conversationId': ''});

      await expectLater(
        repository.ensureCategoryChat(ownerId: 'o', categoryId: 'c'),
        throwsA(isA<ResourceNotFoundException>()),
      );
    });

    test('leaving a group succeeds only when the server removed', () async {
      answer({'removed': true});
      await repository.removeMember(groupId: 'g1');

      answer({'removed': false});
      await expectLater(
        repository.removeMember(groupId: 'g1'),
        throwsA(isA<ResourceNotFoundException>()),
      );
    });
  });
}

class _AnswerResult extends Fake
    implements HttpsCallableResult<Map<String, dynamic>> {
  _AnswerResult(this.data);

  @override
  final Map<String, dynamic> data;
}
