import 'dart:io';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:flutter_test/flutter_test.dart';

/// The keys `firestore.rules` lets a week's `lunchboxes` map hold are one per
/// day and meal: the bare weekday for lunch and `<day>_<slot>` for the other
/// meals. `hasOnly` compares strings, so the list is pinned to the enums.
void main() {
  test('weekLunchboxesBounded lists one key per day and meal', () {
    final rules = File('firestore.rules').readAsStringSync();
    final start = rules.indexOf('function weekLunchboxesBounded(');
    expect(start, greaterThanOrEqualTo(0));
    final open = rules.indexOf('hasOnly(', start);
    final close = rules.indexOf(']', open);
    final listed = RegExp(
      r"'([^']*)'",
    ).allMatches(rules.substring(open, close)).map((m) => m.group(1)!).toList();

    final expected = BoxSlots.all.map(BoxSlots.keyOf).toList();

    expect(listed.toSet(), expected.toSet());
    expect(listed.length, expected.length, reason: 'no key listed twice');
  });
}
