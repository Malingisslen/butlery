// Which household-week changes this device has shown stays on the device,
// per account, as `entryId|changedAtMs` and nothing else.

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/services/menu/seen_changes_store.dart';

void main() {
  final now = DateTime(2026, 12, 9, 12);
  final recent = now.subtract(const Duration(hours: 3));

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<List<String>?> stored(String uid) async =>
      (await SharedPreferences.getInstance()).getStringList(
        '${SeenChangesStore.keyPrefix}$uid',
      );

  test('a seen change is remembered, and written as entry id and ms only', () {
    return withClock(Clock.fixed(now), () async {
      final store = SeenChangesStore(writeDelay: Duration.zero);
      await store.load('u1');
      expect(store.isSeen('e1', recent), isFalse);

      store.markSeen([(entryId: 'e1', changedAt: recent)]);
      expect(store.isSeen('e1', recent), isTrue);
      store.dispose();
      await Future<void>.delayed(Duration.zero);

      expect(await stored('u1'), ['e1|${recent.millisecondsSinceEpoch}']);
    });
  });

  test('a later change to the same dish is unseen again', () {
    return withClock(Clock.fixed(now), () async {
      final store = SeenChangesStore(writeDelay: Duration.zero);
      await store.load('u1');
      store.markSeen([(entryId: 'e1', changedAt: recent)]);

      expect(
        store.isSeen('e1', recent.add(const Duration(minutes: 5))),
        isFalse,
      );
    });
  });

  test('posts older than two days are dropped on load', () {
    return withClock(Clock.fixed(now), () async {
      final old = now.subtract(const Duration(days: 3));
      SharedPreferences.setMockInitialValues({
        '${SeenChangesStore.keyPrefix}u1': [
          'old|${old.millisecondsSinceEpoch}',
          'new|${recent.millisecondsSinceEpoch}',
          'garbage',
        ],
      });
      final store = SeenChangesStore(writeDelay: Duration.zero);
      await store.load('u1');

      expect(store.isSeen('old', old), isFalse);
      expect(store.isSeen('new', recent), isTrue);
    });
  });

  test('another account on the same phone starts from nothing', () {
    return withClock(Clock.fixed(now), () async {
      final store = SeenChangesStore(writeDelay: Duration.zero);
      await store.load('u1');
      store.markSeen([(entryId: 'e1', changedAt: recent)]);
      await store.load('u2');
      await Future<void>.delayed(Duration.zero);

      expect(store.isSeen('e1', recent), isFalse);
      expect(await stored('u1'), isNotEmpty);
      expect(await stored('u2'), isNull);
    });
  });

  test(
    'clearAll removes every account\'s posts and leaves other keys',
    () async {
      SharedPreferences.setMockInitialValues({
        '${SeenChangesStore.keyPrefix}u1': ['a|1'],
        '${SeenChangesStore.keyPrefix}u2': ['b|2'],
        'other': 'keep',
      });

      await SeenChangesStore.clearAll();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), {'other'});
    },
  );
}
