/// BUT-681: the user's own link rows, and the server's answer for a code.
library;

import 'package:cloud_functions/cloud_functions.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/recipe/linked_recipe.dart';
import 'package:butlery/repositories/firebase/firebase_recipe_link_repository.dart';

import '../../../infrastructure/factories/linked_recipe_answer.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _Functions extends Mock implements FirebaseFunctions {}

class _Callable extends Mock implements HttpsCallable {}

class _Result extends Mock implements HttpsCallableResult<Object?> {}

Matcher _failsWith(LinkedRecipeFailure failure) => throwsA(
  isA<LinkedRecipeException>().having((e) => e.failure, 'failure', failure),
);

void main() {
  late FakeFirebaseFirestore firestore;
  late FakeAuthRepository auth;
  late _Functions functions;
  late _Callable callable;
  late FirebaseRecipeLinkRepository repository;

  setUpAll(() async => BaseUnitTest.setupUnit());

  setUp(() {
    firestore = FakeFirebaseFirestore();
    auth = FakeAuthRepository()
      ..setAuthState(user: FakeUser(), userId: 'me', isAuthenticated: true);
    functions = _Functions();
    callable = _Callable();
    when(
      () => functions.httpsCallable(
        'getLinkedRecipe',
        options: any(named: 'options'),
      ),
    ).thenReturn(callable);
    repository = FirebaseRecipeLinkRepository(
      firestore: firestore,
      authRepository: auth,
      functions: functions,
    );
  });

  void answers(Object? data) {
    final result = _Result();
    when(() => result.data).thenReturn(data);
    when(() => callable.call<Object?>(any())).thenAnswer((_) async => result);
  }

  void refuses(String code, [String message = 'x']) => when(
    () => callable.call<Object?>(any()),
  ).thenThrow(FirebaseFunctionsException(message: message, code: code));

  Future<void> row(String uid, String recipeId, String code) => firestore
      .collection('users')
      .doc(uid)
      .collection('recipe_links')
      .doc(recipeId)
      .set({'code': code, 'open': true, 'blockedBy': <String>[]});

  test('finds only the own recipe the code belongs to', () async {
    await row('me', 'my-other', 'Zz9876543210jihgfedcbA');
    await row('friend', 'theirs', linkedRecipeCode);
    expect(await repository.ownRecipeIdFor(linkedRecipeCode), isNull);

    await row('me', 'my-stew', linkedRecipeCode);
    expect(await repository.ownRecipeIdFor(linkedRecipeCode), 'my-stew');
  });

  test('sends the code alone and reads the answer', () async {
    answers(linkedRecipeAnswer());

    final linked = await repository.readLinkedRecipe(linkedRecipeCode);

    expect(linked.recipe.title, 'Dillkött');
    expect(
      verify(() => callable.call<Object?>(captureAny())).captured.single,
      {'code': linkedRecipeCode},
    );
  });

  test('the server refusals', () async {
    const cases = {
      ('not-found', 'recipe-link-gone'): LinkedRecipeFailure.gone,
      // The function itself is not there.
      ('not-found', 'NOT_FOUND'): LinkedRecipeFailure.other,
      ('resource-exhausted', 'x'): LinkedRecipeFailure.rateLimited,
      ('unavailable', 'x'): LinkedRecipeFailure.offline,
      ('deadline-exceeded', 'x'): LinkedRecipeFailure.offline,
      ('unauthenticated', 'x'): LinkedRecipeFailure.other,
      ('internal', 'x'): LinkedRecipeFailure.other,
    };
    for (final MapEntry(key: (code, message), value: failure)
        in cases.entries) {
      refuses(code, message);
      await expectLater(
        repository.readLinkedRecipe(linkedRecipeCode),
        _failsWith(failure),
        reason: '$code $message',
      );
    }
  });

  test('an answer that cannot be read is a failure, not a recipe', () async {
    for (final data in [
      null,
      'nej',
      linkedRecipeAnswer({'ingredients': null}),
    ]) {
      answers(data);
      await expectLater(
        repository.readLinkedRecipe(linkedRecipeCode),
        _failsWith(LinkedRecipeFailure.other),
      );
    }
  });

  test('nothing is asked for without a signed-in user', () async {
    auth.setAuthState();

    await expectLater(
      repository.ownRecipeIdFor(linkedRecipeCode),
      _failsWith(LinkedRecipeFailure.signedOut),
    );
    await expectLater(
      repository.readLinkedRecipe(linkedRecipeCode),
      _failsWith(LinkedRecipeFailure.signedOut),
    );
    verifyNever(
      () => functions.httpsCallable(any(), options: any(named: 'options')),
    );
  });
}
