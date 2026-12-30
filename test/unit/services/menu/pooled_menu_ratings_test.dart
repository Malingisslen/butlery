import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/repositories/interfaces/ratings_repository.dart';
import 'package:butlery/services/menu/pooled_menu_ratings.dart';

void main() {
  test('draws share overlapping and missing pools for one session', () async {
    final session = PooledMenuRatings();
    final calls = <List<String>>[];
    const score = PooledStats(count: 6, average: 4.5);
    final first = Completer<Map<String, PooledStats>>();
    Future<Map<String, PooledStats>> fetch(List<String> keys) async {
      calls.add(keys);
      if (calls.length == 1) return first.future;
      return {for (final key in keys) key: score};
    }

    final a = session.read(['a', 'unknown', '', 'a'], fetch);
    final b = session.read(['a', 'b'], fetch);
    first.complete({'a': score});
    expect(await a, {'a': score});
    expect(await b, {'a': score, 'b': score});
    expect(await session.read(['unknown', 'b'], fetch), {'b': score});
    expect(calls, [
      ['a', 'unknown'],
      ['b'],
    ]);
    await PooledMenuRatings().read(['a'], fetch);
    expect(calls.last, ['a']);
    expect(calls, hasLength(3));
  });

  test('a failed batch can be fetched again', () async {
    final session = PooledMenuRatings();
    await expectLater(
      session.read(['a', 'b'], (_) async => throw StateError('offline')),
      throwsStateError,
    );
    final result = await session.read(['a', 'b'], (keys) async {
      expect(keys, ['a', 'b']);
      return {'a': const PooledStats(count: 7)};
    });
    expect(result['a']?.count, 7);
  });
}
