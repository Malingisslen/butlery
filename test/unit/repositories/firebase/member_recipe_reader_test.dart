/// BUT-2651: another person's recipe is read from the copy that holds nothing
/// of the owner's own, and from the recipe only where there is no copy.
library;

import 'dart:async';

import 'package:butlery/repositories/firebase/modules/member_recipe_reader.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Firestore extends Mock implements FirebaseFirestore {}

// ignore: subtype_of_sealed_class
class _Collection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _Ref extends Mock implements DocumentReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _Doc extends Mock implements DocumentSnapshot<Map<String, dynamic>> {
  _Doc(this.name, {this.exists = true});
  final String name;
  @override
  final bool exists;
  @override
  String toString() => name;
}

FirebaseException _error(String code) =>
    FirebaseException(plugin: 'cloud_firestore', code: code);

void main() {
  const owner = 'owner';
  const member = 'member';
  final copy = _Doc('copy');
  final recipe = _Doc('recipe');
  final missing = _Doc('missing', exists: false);
  final denied = _error('permission-denied');

  late _Ref copyRef;
  late _Ref recipeRef;
  late MemberRecipeReader reader;

  setUpAll(() => registerFallbackValue(const GetOptions()));

  setUp(() {
    final firestore = _Firestore();
    final users = _Collection();
    final ownerDoc = _Ref();
    final copies = _Collection();
    final recipes = _Collection();
    copyRef = _Ref();
    recipeRef = _Ref();
    when(() => firestore.collection('users')).thenReturn(users);
    when(() => users.doc(owner)).thenReturn(ownerDoc);
    when(() => ownerDoc.collection('member_recipes')).thenReturn(copies);
    when(() => ownerDoc.collection('recipes')).thenReturn(recipes);
    when(() => copies.doc('r1')).thenReturn(copyRef);
    when(() => recipes.doc('r1')).thenReturn(recipeRef);
    reader = MemberRecipeReader(
      firestore,
      retryDelays: const [Duration.zero, Duration.zero],
    );
  });

  /// Answers [ref]'s reads in turn; the last one repeats.
  void answer(_Ref ref, List<Object> answers) {
    var at = 0;
    when(() => ref.get(any())).thenAnswer((_) async {
      final next = answers[at < answers.length - 1 ? at++ : at];
      if (next is _Doc) return next;
      throw next;
    });
  }

  group('read', () {
    Future<Object?> read({String readerId = member}) =>
        reader.read(ownerId: owner, recipeId: 'r1', readerId: readerId);

    test('the copy is read, and the recipe is never asked for', () async {
      answer(copyRef, [copy]);
      expect(await read(), copy);
      verifyNever(() => recipeRef.get(any()));
    });

    test('the owner gets the whole recipe, never the copy', () async {
      answer(recipeRef, [recipe]);
      expect(await read(readerId: owner), recipe);
      verifyNever(() => copyRef.get(any()));
    });

    test('an owner refused their own recipe gets null', () async {
      answer(recipeRef, [denied]);
      expect(await read(readerId: owner), isNull);
    });

    test('a share withdrawn while the copy is awaited ends in null', () async {
      answer(copyRef, [missing, denied]);
      answer(recipeRef, [denied]);
      expect(await read(), isNull);
    });

    test('a recipe shared before the copies existed is read itself', () async {
      answer(copyRef, [missing]);
      answer(recipeRef, [recipe]);
      expect(await read(), recipe);
    });

    test('a household reader, refused the copy, reads the recipe', () async {
      answer(copyRef, [denied]);
      answer(recipeRef, [recipe]);
      expect(await read(), recipe);
    });

    test('refused both, the recipe is not shared with the reader', () async {
      answer(copyRef, [denied]);
      answer(recipeRef, [denied]);
      expect(await read(), isNull);
      verify(() => copyRef.get(any())).called(1);
    });

    test('a copy on its way is waited for', () async {
      answer(copyRef, [missing, missing, copy]);
      answer(recipeRef, [denied]);
      expect(await read(), copy);
    });

    test('a copy that never comes ends in null', () async {
      answer(copyRef, [missing]);
      answer(recipeRef, [denied]);
      expect(await read(), isNull);
    });

    test('offline with the recipe on the phone, it opens', () async {
      answer(copyRef, [_error('unavailable')]);
      answer(recipeRef, [recipe]);
      expect(await read(), recipe);
    });

    test('any other error is passed on, not read as "gone"', () async {
      answer(copyRef, [_error('internal')]);
      await expectLater(read(), throwsA(isA<FirebaseException>()));
    });
  });

  group('watch', () {
    late StreamController<DocumentSnapshot<Map<String, dynamic>>> copies;
    late StreamController<DocumentSnapshot<Map<String, dynamic>>> recipes;
    late List<Object?> seen;
    late StreamSubscription<Object?> sub;

    void watch({String readerId = member}) {
      sub = reader
          .watch(ownerId: owner, recipeId: 'r1', readerId: readerId)
          .listen(seen.add, onError: seen.add);
    }

    setUp(() {
      copies = StreamController.broadcast();
      recipes = StreamController.broadcast();
      seen = [];
      when(() => copyRef.snapshots()).thenAnswer((_) => copies.stream);
      when(() => recipeRef.snapshots()).thenAnswer((_) => recipes.stream);
    });

    tearDown(() async {
      await sub.cancel();
      await copies.close();
      await recipes.close();
    });

    test('follows the copy without opening the recipe', () async {
      watch();
      copies
        ..add(copy)
        ..add(copy);
      await pumpEventQueue();
      expect(seen, [copy, copy]);
      verifyNever(() => recipeRef.snapshots());
    });

    test('the owner follows the recipe itself', () async {
      watch(readerId: owner);
      recipes.add(recipe);
      await pumpEventQueue();
      expect(seen, [recipe]);
      verifyNever(() => copyRef.snapshots());
    });

    test('a missing copy follows the recipe until the copy comes', () async {
      watch();
      copies.add(missing);
      await pumpEventQueue();
      recipes.add(recipe);
      await pumpEventQueue();
      copies.add(copy);
      await pumpEventQueue();
      expect(recipes.hasListener, isFalse);
      expect(seen, [recipe, copy]);
    });

    test('a copy on its way never reads as access lost', () async {
      answer(copyRef, [missing]);
      watch();
      copies.add(missing);
      await pumpEventQueue();
      recipes.addError(denied);
      await pumpEventQueue();
      expect(seen, isEmpty);
      copies.add(copy);
      await pumpEventQueue();
      expect(seen, [copy]);
    });

    test('a copy that comes while the server is asked is not taken back by a '
        'late refusal', () async {
      final asked = Completer<_Doc>();
      when(() => copyRef.get(any())).thenAnswer((_) => asked.future);
      watch();
      copies.add(missing);
      await pumpEventQueue();
      recipes.addError(denied);
      await pumpEventQueue();
      copies.add(copy);
      await pumpEventQueue();
      asked.completeError(denied);
      await pumpEventQueue();
      expect(seen, [copy]);
    });

    test('a share given back opens the recipe again too', () async {
      answer(copyRef, [missing]);
      watch();
      copies.add(missing);
      await pumpEventQueue();
      recipes.addError(denied);
      await pumpEventQueue();
      copies.add(copy);
      await pumpEventQueue();
      copies.add(missing);
      await pumpEventQueue();
      recipes.add(recipe);
      await pumpEventQueue();
      expect(seen, [copy, recipe]);
    });

    test('refused both, it ends in null', () async {
      watch();
      copies.addError(denied);
      await pumpEventQueue();
      expect(seen, isEmpty);
      recipes.addError(denied);
      await pumpEventQueue();
      expect(seen, [null]);
    });

    test('a share withdrawn while open ends in null, though the open listener '
        'only saw the copy go', () async {
      answer(copyRef, [denied]);
      watch();
      copies.add(copy);
      await pumpEventQueue();
      copies.add(missing);
      await pumpEventQueue();
      recipes.addError(denied);
      await pumpEventQueue();
      expect(seen, [copy, null]);
    });

    test('a recipe that is gone ends in null', () async {
      watch();
      copies.addError(denied);
      await pumpEventQueue();
      recipes.add(missing);
      await pumpEventQueue();
      expect(seen, [null]);
    });

    test('any other error is passed on', () async {
      final down = _error('unavailable');
      watch();
      copies.addError(down);
      await pumpEventQueue();
      expect(seen, [down]);
    });

    test('any other error on the recipe is passed on, never read as access '
        'lost', () async {
      final down = _error('unavailable');
      watch(readerId: owner);
      recipes.addError(down);
      await pumpEventQueue();
      recipes.add(recipe);
      await pumpEventQueue();
      expect(seen, [down, recipe]);
    });

    test('a listener that leaves ends the looks for a copy', () async {
      answer(copyRef, [missing]);
      watch();
      copies.add(missing);
      await pumpEventQueue();
      recipes.addError(denied);
      await sub.cancel();
      await pumpEventQueue();
      verifyNever(() => copyRef.get(any()));
    });
  });
}
