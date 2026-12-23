/// One refused query must not hide what the others may read (BUT-2624).
library;

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/repositories/firebase/readable_queries.dart';

// ignore: subtype_of_sealed_class
class _MockQuery extends Mock implements Query<Map<String, dynamic>> {}

class _MockSnapshot extends Mock
    implements QuerySnapshot<Map<String, dynamic>> {}

FirebaseException _failure(String code) =>
    FirebaseException(plugin: 'cloud_firestore', code: code);

_MockQuery _answers(QuerySnapshot<Map<String, dynamic>> snapshot) {
  final query = _MockQuery();
  when(query.get).thenAnswer((_) async => snapshot);
  when(query.snapshots).thenAnswer((_) => Stream.value(snapshot));
  return query;
}

_MockQuery _fails(String code) {
  final query = _MockQuery();
  when(query.get).thenAnswer((_) async => throw _failure(code));
  when(query.snapshots).thenAnswer((_) => Stream.error(_failure(code)));
  return query;
}

Matcher _throwsCode(String code) => throwsA(
  isA<FirebaseException>().having((e) => e.code, 'code', code),
);

void main() {
  final first = _MockSnapshot();
  final second = _MockSnapshot();

  group('readableQueries', () {
    test('a refused query keeps the answers of the others', () async {
      final read = await readableQueries([
        _answers(first),
        _fails('permission-denied'),
        _answers(second),
      ], what: 'test');

      expect(read, [first, second]);
    });

    test('throws when every query is refused', () async {
      await expectLater(
        readableQueries([
          _fails('permission-denied'),
          _fails('permission-denied'),
        ], what: 'test'),
        _throwsCode('permission-denied'),
      );
    });

    test('another error is not swallowed, even beside an answer', () async {
      await expectLater(
        readableQueries([
          _answers(first),
          _fails('unavailable'),
        ], what: 'test'),
        _throwsCode('unavailable'),
      );
    });

    test('no queries reads nothing', () async {
      expect(await readableQueries([], what: 'test'), isEmpty);
    });
  });

  group('watchReadableQueries', () {
    test('a refused query leaves the others live', () async {
      final updates = StreamController<QuerySnapshot<Map<String, dynamic>>>();
      final live = _MockQuery();
      when(live.snapshots).thenAnswer((_) => updates.stream);
      final seen = <List<QuerySnapshot<Map<String, dynamic>>>>[];
      final subscription = watchReadableQueries([
        live,
        _fails('permission-denied'),
      ], what: 'test').listen(seen.add, onError: (Object e) => fail('$e'));
      addTearDown(() async {
        await subscription.cancel();
        await updates.close();
      });

      updates.add(first);
      await pumpEventQueue();
      updates.add(second);
      await pumpEventQueue();

      expect(seen, [
        [first],
        [second],
      ]);
    });

    test('errors when every query is refused', () async {
      await expectLater(
        watchReadableQueries([_fails('permission-denied')], what: 'test'),
        emitsError(isA<FirebaseException>()),
      );
    });

    test('another error reaches the listener', () async {
      await expectLater(
        watchReadableQueries([
          _answers(first),
          _fails('unavailable'),
        ], what: 'test'),
        emitsThrough(
          emitsError(
            isA<FirebaseException>().having(
              (e) => e.code,
              'code',
              'unavailable',
            ),
          ),
        ),
      );
    });

    test('no queries emits one empty list', () async {
      expect(await watchReadableQueries([], what: 'test').toList(), [isEmpty]);
    });
  });
}
