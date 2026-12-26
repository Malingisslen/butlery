/// BUT-2541: the write of "Ta med nästa vecka" on the owner's own recipe.
library;

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/repositories/firebase/next_week_mark_write.dart';

import '../../../test_support/fake_field_value_platform.dart';

final _now = DateTime(2026, 2, 3, 12);
final _at = DateTime(2026, 2, 9);

DocumentReference<Map<String, dynamic>> _recipe(
  FakeFirebaseFirestore firestore,
  String userId,
  String recipeId,
) => firestore
    .collection('users')
    .doc(userId)
    .collection('recipes')
    .doc(recipeId);

Future<Map<String, dynamic>> _core(
  FakeFirebaseFirestore firestore,
  String userId,
  String recipeId,
) async =>
    (await _recipe(firestore, userId, recipeId).get()).data()!['core']
        as Map<String, dynamic>;

void main() {
  setUp(installFakeFieldValuePlatform);

  test('addTo sets one mark, deletes another and moves updatedAt, on the '
      'named owner\'s recipes only', () async {
    final firestore = FakeFirebaseFirestore();
    final old = Timestamp.fromDate(DateTime(2026, 1, 1));
    final seed = {
      'core': {'title': 'Gryta', 'nextWeekAt': old, 'updatedAt': old},
    };
    await _recipe(firestore, 'alice', 'set').set({
      'core': {'title': 'Gryta', 'updatedAt': old},
    });
    await _recipe(firestore, 'alice', 'clear').set(seed);
    await _recipe(firestore, 'bob', 'set').set(seed);

    await withClock(Clock.fixed(_now), () async {
      final batch = firestore.batch();
      NextWeekMarkWrite.addTo(batch, firestore, 'alice', {
        'set': _at,
        'clear': null,
      });
      await batch.commit();
    });

    expect(await _core(firestore, 'alice', 'set'), {
      'title': 'Gryta',
      'nextWeekAt': Timestamp.fromDate(_at),
      'updatedAt': Timestamp.fromDate(_now),
    });
    expect(await _core(firestore, 'alice', 'clear'), {
      'title': 'Gryta',
      'updatedAt': Timestamp.fromDate(_now),
    });
    expect(await _core(firestore, 'bob', 'set'), seed['core']);
  });
}
