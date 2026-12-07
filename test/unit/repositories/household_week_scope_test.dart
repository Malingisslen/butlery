import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/repositories/household_week_scope.dart';

void main() {
  late List<String> resolved;
  late bool enabled;
  late Future<String?> Function(String uid) resolver;
  late HouseholdWeekScope scope;

  setUp(() {
    resolved = [];
    enabled = true;
    resolver = (uid) async => 'hh-of-$uid';
    scope = HouseholdWeekScope(
      enabled: () => enabled,
      resolve: (uid) {
        resolved.add(uid);
        return resolver(uid);
      },
    );
  });

  test('flag off answers null without ever resolving', () async {
    enabled = false;
    expect(await scope.householdIdFor('alice'), isNull);
    expect(resolved, isEmpty);
  });

  test('many reads for one person resolve once', () async {
    for (var i = 0; i < 5; i++) {
      expect(await scope.householdIdFor('alice'), 'hh-of-alice');
    }
    expect(resolved, ['alice']);
  });

  test('concurrent reads share one resolve', () async {
    final all = await Future.wait([
      scope.householdIdFor('alice'),
      scope.householdIdFor('alice'),
    ]);
    expect(all, ['hh-of-alice', 'hh-of-alice']);
    expect(resolved, ['alice']);
  });

  test('another person resolves separately', () async {
    await scope.householdIdFor('alice');
    expect(await scope.householdIdFor('bob'), 'hh-of-bob');
    expect(resolved, ['alice', 'bob']);
  });

  test('a failed resolve is not remembered', () async {
    resolver = (_) async => throw StateError('offline');
    await expectLater(scope.householdIdFor('alice'), throwsStateError);
    resolver = (uid) async => 'hh-of-$uid';
    expect(await scope.householdIdFor('alice'), 'hh-of-alice');
    expect(resolved, ['alice', 'alice']);
  });

  test('invalidate makes the next read resolve again', () async {
    await scope.householdIdFor('alice');
    scope.invalidate();
    await scope.householdIdFor('alice');
    expect(resolved, ['alice', 'alice']);
  });

  test('flag turned off after a remembered answer reads null', () async {
    expect(await scope.householdIdFor('alice'), 'hh-of-alice');
    enabled = false;
    expect(await scope.householdIdFor('alice'), isNull);
  });

  test('a remembered null answer is also kept', () async {
    resolver = (_) async => null;
    expect(await scope.householdIdFor('alice'), isNull);
    expect(await scope.householdIdFor('alice'), isNull);
    expect(resolved, ['alice']);
  });
}
