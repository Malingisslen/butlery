/// BUT-681: the user's own link rows, and the server's answer for a code.
library;

import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:cloud_functions/cloud_functions.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:mock_exceptions/mock_exceptions.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/recipe/linked_recipe.dart';
import 'package:butlery/models/recipe/own_recipe_link.dart';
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

Matcher _ownFailsWith(OwnRecipeLinkFailure failure) => throwsA(
  isA<OwnRecipeLinkException>().having((e) => e.failure, 'failure', failure),
);

const _url = 'https://butlery.se/r/$linkedRecipeCode';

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
        any(),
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
    verify(
      () => functions.httpsCallable(
        'getLinkedRecipe',
        options: any(named: 'options'),
      ),
    );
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
    for (final ask in [
      () => repository.readOwnLink('my-stew'),
      () => repository.createRecipeLink('my-stew'),
      () => repository.closeRecipeLink('my-stew'),
    ]) {
      await expectLater(ask(), _ownFailsWith(OwnRecipeLinkFailure.signedOut));
    }
    verifyNever(
      () => functions.httpsCallable(any(), options: any(named: 'options')),
    );
  });

  group("the user's own link", () {
    void verifyCalled(String function, Map<String, dynamic> data) {
      verify(
        () => functions.httpsCallable(
          function,
          options: any(named: 'options'),
        ),
      );
      expect(
        verify(() => callable.call<Object?>(captureAny())).captured.single,
        data,
      );
    }

    test('only my own row for the recipe is read', () async {
      await row('friend', 'my-stew', linkedRecipeCode);
      expect(await repository.readOwnLink('my-stew'), isNull);

      await row('me', 'my-stew', linkedRecipeCode);
      final link = await repository.readOwnLink('my-stew');
      expect(link!.code, linkedRecipeCode);
      expect(link.works, isTrue);
    });

    test('open and blocked are read apart', () async {
      const cases = <(Map<String, dynamic>, bool, bool)>[
        ({'open': true, 'blockedBy': <String>[]}, true, false),
        ({'open': false, 'blockedBy': <String>[]}, false, false),
        (
          {
            'open': true,
            'blockedBy': ['moderator'],
          },
          true,
          true,
        ),
        (
          {
            'open': false,
            'blockedBy': ['moderator'],
          },
          false,
          true,
        ),
        // What cannot be read lets nobody in on the server either.
        ({'open': 'ja'}, false, true),
      ];
      for (final (data, isOpen, isBlocked) in cases) {
        final link = OwnRecipeLink.fromRow(data);
        expect(link.isOpen, isOpen, reason: '$data');
        expect(link.isBlocked, isBlocked, reason: '$data');
        expect(link.works, isOpen && !isBlocked, reason: '$data');
        expect(link.code, isNull);
      }
    });

    test('a row that cannot be read is a failure, not "no link"', () async {
      for (final (code, failure) in [
        ('unavailable', OwnRecipeLinkFailure.offline),
        ('permission-denied', OwnRecipeLinkFailure.other),
      ]) {
        final doc = firestore.doc('users/me/recipe_links/$code');
        whenCalling(
          Invocation.method(#get, null),
        ).on(doc).thenThrow(FirebaseException(plugin: 'x', code: code));
        await expectLater(
          repository.readOwnLink(code),
          _ownFailsWith(failure),
        );
      }
    });

    test('opening sends the recipe, and the code only for a reopen', () async {
      answers({'code': linkedRecipeCode, 'url': _url});

      final opened = await repository.createRecipeLink('my-stew');
      expect(opened.code, linkedRecipeCode);
      expect(opened.url, _url);
      verifyCalled('createRecipeLink', {'recipeId': 'my-stew'});

      await repository.createRecipeLink(
        'my-stew',
        reopenCode: linkedRecipeCode,
      );
      verifyCalled('createRecipeLink', {
        'recipeId': 'my-stew',
        'reopenCode': linkedRecipeCode,
      });
    });

    test("only Butlery's own page for the code is handed out", () async {
      for (final data in [
        null,
        {'code': linkedRecipeCode},
        {'code': 'kort', 'url': 'https://butlery.se/r/kort'},
        {
          'code': linkedRecipeCode,
          'url': 'https://evil.example/r/$linkedRecipeCode',
        },
        {
          'code': linkedRecipeCode,
          'url': 'http://butlery.se/r/$linkedRecipeCode',
        },
        {'code': linkedRecipeCode, 'url': 'https://butlery.se/r/annan'},
      ]) {
        answers(data);
        await expectLater(
          repository.createRecipeLink('my-stew'),
          _ownFailsWith(OwnRecipeLinkFailure.other),
          reason: '$data',
        );
      }
    });

    test('closing says whether there was a link to close', () async {
      for (final closed in [true, false]) {
        answers({'closed': closed});
        expect(await repository.closeRecipeLink('my-stew'), closed);
        verifyCalled('closeRecipeLink', {'recipeId': 'my-stew'});
      }

      answers(<Object?, Object?>{});
      await expectLater(
        repository.closeRecipeLink('my-stew'),
        _ownFailsWith(OwnRecipeLinkFailure.other),
      );
    });

    test('the server refusals', () async {
      const cases = {
        ('failed-precondition', 'recipe-links-off'):
            OwnRecipeLinkFailure.linksOff,
        ('failed-precondition', 'recipe-gone'): OwnRecipeLinkFailure.recipeGone,
        ('failed-precondition', 'recipe-shared'):
            OwnRecipeLinkFailure.recipeShared,
        ('failed-precondition', 'account-gone'):
            OwnRecipeLinkFailure.accountGone,
        ('failed-precondition', 'link-blocked'):
            OwnRecipeLinkFailure.linkBlocked,
        ('failed-precondition', 'coarse-words'):
            OwnRecipeLinkFailure.coarseWords,
        ('failed-precondition', 'x'): OwnRecipeLinkFailure.other,
        ('permission-denied', 'guest-not-allowed'): OwnRecipeLinkFailure.guest,
        ('permission-denied', 'x'): OwnRecipeLinkFailure.notAllowed,
        ('resource-exhausted', 'x'): OwnRecipeLinkFailure.rateLimited,
        ('unavailable', 'x'): OwnRecipeLinkFailure.offline,
        ('deadline-exceeded', 'x'): OwnRecipeLinkFailure.offline,
        ('not-found', 'NOT_FOUND'): OwnRecipeLinkFailure.other,
        ('unauthenticated', 'x'): OwnRecipeLinkFailure.other,
        ('internal', 'x'): OwnRecipeLinkFailure.other,
      };
      for (final MapEntry(key: (code, message), value: failure)
          in cases.entries) {
        refuses(code, message);
        for (final ask in [
          () => repository.createRecipeLink('my-stew'),
          () => repository.closeRecipeLink('my-stew'),
        ]) {
          await expectLater(
            ask(),
            _ownFailsWith(failure),
            reason: '$code $message',
          );
        }
      }
    });

    test('the refusals are spelled as the server spells them', () {
      final store = File(
        'functions/src/recipes/recipe-link-store.ts',
      ).readAsStringSync();
      final union = RegExp(
        r'type LinkRefusal =([^;]*);',
      ).firstMatch(store)!.group(1)!;
      expect(
        RegExp('"([^"]+)"').allMatches(union).map((m) => m.group(1)).toSet(),
        FirebaseRecipeLinkRepository.refusals.keys.toSet(),
      );

      final eligibility = File(
        'functions/src/shared/caller-eligibility.ts',
      ).readAsStringSync();
      for (final message in FirebaseRecipeLinkRepository.accountRefusals.keys) {
        expect(eligibility, contains('"$message"'));
      }
    });

    test('no text of the objects holds the code', () {
      const opened = OpenedRecipeLink(code: linkedRecipeCode, url: _url);
      const own = OwnRecipeLink(
        code: linkedRecipeCode,
        isOpen: true,
        isBlocked: false,
      );
      expect('$opened$own', isNot(contains(linkedRecipeCode)));
    });
  });
}
