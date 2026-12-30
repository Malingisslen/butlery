import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firebase/firebase_pages.dart';

class RatingStatisticsModule {
  RatingStatisticsModule(this._db);
  final FirebaseFirestore _db;
  static const String _socialStatsCollection = 'recipe_social_stats';
  CollectionReference<Map<String, dynamic>> get _ratings =>
      _db.collection(FirestoreCollections.recipeRatings);
  Future<List<FirebaseRow>> forRecipe(String id, {int? maximum}) =>
      FirebasePages.collect(
        _ratings.where('recipeId', isEqualTo: id),
        maximum: maximum,
      );
  Future<List<FirebaseRow>> forRecipes(List<String> ids) =>
      FirebasePages.collect(_ratings.where('recipeId', whereIn: ids));
  Future<int> given(String uid) async => (await FirebasePages.collect(
    _ratings.where('userId', isEqualTo: uid),
  )).length;
  Future<void> patch(
    String recipeOwnerId,
    String recipeId,
    Map<String, dynamic> updates,
  ) => _db
      .collection(FirestoreCollections.users)
      .doc(recipeOwnerId)
      .collection(FirestoreCollections.recipes)
      .doc(recipeId)
      .update(updates);
  Future<DocumentSnapshot<Map<String, dynamic>>> cached(String id) =>
      _db.collection(_socialStatsCollection).doc(id).get();
  Future<List<FirebaseRow>> cachedGroup(List<String> ids) async =>
      (await _db
              .collection(_socialStatsCollection)
              .where(FieldPath.documentId, whereIn: ids)
              .limit(ids.length)
              .get())
          .docs;
}
