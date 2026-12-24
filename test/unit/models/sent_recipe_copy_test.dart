// BUT-2660: a copy somebody sent, read from its `shared_content` row.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/router/recipe_detail_route_args.dart';
import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/group_shared_content_service.dart';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';

import '../../test_support/sent_recipe_copy.dart';

void main() {
  test('the whole recipe is read, and its sender from the row', () {
    final shared = sentCopy(message: 'Prova!');
    final copy = shared.sentCopy!;

    expect(shared.sharedByUserId, 'malin');
    expect(shared.shareMessage, 'Prova!');
    expect(copy.id, 'r1');
    expect(copy.ingredients, ['400 g svamp', '2 dl grädde']);
    expect(copy.instructions, ['Stek', 'Koka']);
    expect(copy.portions, 4);
    // Not the name inside the copy: whose word a correction is follows it.
    expect(copy.createdBy, 'malin');
    expect(copy.core.origin?.copiedFromUserId, 'malin');
    expect(
      copy.tagOverrides?.allergenOverrides,
      {'milk': TriState.contains},
    );
    expect(shared.contentSnapshot, same(copy));
  });

  test('a copy that cannot be read leaves a row without one', () {
    final shared = SharedRecipe.fromMap('rc_1', sentCopyRow(copy: 'trasig'));
    expect(shared.sentCopy, isNull);
    expect(shared.recipeTitle, 'Svamppasta');
  });

  test('an older share holds no copy and names its sharer', () {
    final row = sentCopyRow()
      ..remove('copySenderId')
      ..['sharedByUserId'] = 'malin';
    final shared = SharedRecipe.fromMap('s1', row);
    expect(shared.sentCopy, isNull);
    expect(shared.sharedByUserId, 'malin');
  });

  test('a status change keeps the copy', () {
    expect(sentCopy().copyWith(viewCount: 1).sentCopy, isNotNull);
  });

  test('the route carries the share only when it is given', () {
    final shared = sentCopy();
    expect(
      decodeRecipeDetailRouteArgs(<String, dynamic>{
        'recipe': shared.sentCopy,
        'receivedCopy': shared,
      }).receivedCopy,
      same(shared),
    );
    expect(
      decodeRecipeDetailRouteArgs(shared.sentCopy).receivedCopy,
      isNull,
    );
  });

  test('the group page names the sender', () async {
    final firestore = FakeFirebaseFirestore();
    final ref = firestore.collection('shared_content').doc('rc_1');
    await ref.set(sentCopyRow());
    final DocumentSnapshot doc = await ref.get();
    expect(
      SharedContentItem.fromFirestore(doc, 'recipe').sharedByUserId,
      'malin',
    );
  });
}
