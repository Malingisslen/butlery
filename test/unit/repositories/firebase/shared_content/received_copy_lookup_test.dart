/// BUT-2660: a copy already received is found by its owner and recipe, newest
/// first, and only while the row still names the signed-in user.
library;

import 'package:butlery/repositories/firebase/shared_content/received_copy_lookup.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../test_support/sent_recipe_copy.dart';

void main() {
  late FakeFirebaseFirestore db;
  late ReceivedCopyLookup lookup;

  Future<void> row(String id, Map<String, dynamic> data) =>
      db.collection('shared_content').doc(id).set(data);

  Future<List<String>> found() async => [
    for (final s in await lookup.find(ownerId: 'malin', recipeId: 'r1')) s.id,
  ];

  setUp(() {
    db = FakeFirebaseFirestore();
    lookup = ReceivedCopyLookup(db.collection('shared_content'), () => 'anna');
  });

  test('gives every version, the newest first', () async {
    Map<String, dynamic> sentOn(int day) =>
        sentCopyRow()
          ..['sharedAt'] = Timestamp.fromDate(DateTime.utc(2026, 12, day));
    await row('rc_a', sentOn(20));
    await row('rc_b', sentOn(22));
    await row('rc_c', sentOn(21));

    expect(await found(), ['rc_b', 'rc_c', 'rc_a']);
  });

  test("leaves out other recipes, other senders, other people's copies and "
      'one a block holds', () async {
    await row('rc_mine', sentCopyRow());
    await row('rc_recipe', sentCopyRow()..['originalRecipeId'] = 'r2');
    await row('rc_sender', sentCopyRow(sender: 'eva'));
    await row('rc_reader', sentCopyRow(recipient: 'eva'));
    await row(
      'rc_held',
      sentCopyRow()
        ..['sharedToUserIds'] = <String>[]
        ..['blockHeldUserIds'] = ['anna'],
    );

    expect(await found(), ['rc_mine']);
  });

  test('leaves out a share that gives access and a copy that cannot be '
      'read', () async {
    await row(
      'old',
      sentCopyRow()
        ..remove('copySenderId')
        ..remove('recipeCopy')
        ..['sharedByUserId'] = 'malin',
    );
    await row('rc_broken', sentCopyRow(copy: 'trasig'));

    expect(await found(), isEmpty);
  });
}
