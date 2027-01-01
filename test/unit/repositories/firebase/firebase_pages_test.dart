import 'package:butlery/repositories/firebase/firebase_pages.dart';
import 'package:butlery/repositories/firebase/modules/rating_statistics_module.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'the complete query and the capped preview both span tied page edges',
    () async {
      final db = FakeFirebaseFirestore();
      final rows = db.collection('recipe_ratings');
      final ratings = RatingStatisticsModule(db);
      final batch = db.batch();
      for (var i = 0; i < 206; i++) {
        batch.set(rows.doc('row-${i.toString().padLeft(3, '0')}'), {
          'recipeId': i == 205 ? 'another' : 'mine',
          'userId': 'reader',
          'rating': 4.0,
        });
      }
      await batch.commit();
      final all = await ratings.forRecipe('mine');
      expect(all.length, 205);
      expect(all.map((row) => row.id).toSet().length, 205);
      expect(all.last.id, 'row-204');
      expect((await ratings.forRecipe('mine', maximum: 104)).length, 104);
      expect(await ratings.given('reader'), 206);
      expect(await ratings.forRecipes(['none']), isEmpty);
      final query = rows.orderBy('rating');
      for (final limit in [0, FirebasePages.size, FirebasePages.size + 1]) {
        final page = await FirebasePages.collect(query, maximum: limit);
        expect(page.length, limit);
        expect(page.map((row) => row.id).toSet().length, limit);
      }
      final tied = await FirebasePages.collect(rows.orderBy('rating'));
      expect(tied.map((e) => e.id).toSet().length, 206);
    },
  );

  test(
    'the live queue keeps older cases when the first page changes',
    () async {
      final db = FakeFirebaseFirestore();
      final rows = db.collection('reports');
      for (var i = 0; i <= FirebasePages.size; i++) {
        await rows.doc('r$i').set({'rank': i});
      }
      final snapshots = FirebasePages.watch(
        rows.orderBy('rank'),
      ).map((docs) => docs.map((d) => d.id).toList());
      final first = await snapshots.first;
      expect(first, [for (var i = 0; i <= FirebasePages.size; i++) 'r$i']);
      final changed = snapshots.firstWhere((ids) => !ids.contains('r0'));
      await rows.doc('r0').delete();
      expect(await changed, [
        for (var i = 1; i <= FirebasePages.size; i++) 'r$i',
      ]);
    },
  );
}
