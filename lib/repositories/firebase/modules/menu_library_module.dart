import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firebase/firebase_pages.dart';

class MenuLibraryModule {
  MenuLibraryModule(this._firestore);
  final FirebaseFirestore _firestore;
  Future<List<FirebaseRow>> owned(String userId) => FirebasePages.collect(
    _firestore
        .collection(FirestoreCollections.menus)
        .where('sharedByUserId', isEqualTo: userId),
  );
  Future<List<FirebaseRow>> joined(String userId) => FirebasePages.collect(
    _firestore
        .collection(FirestoreCollections.realtimeResources)
        .where('participantIds', arrayContains: userId),
  );
  Future<DocumentReference<Map<String, dynamic>>> create(
    Map<String, dynamic> menuData,
  ) => _firestore.collection(FirestoreCollections.menus).add(menuData);
  Future<void> update(String id, Map<String, dynamic> menuData) => _firestore
      .collection(FirestoreCollections.menus)
      .doc(id)
      .update(menuData);
  Future<void> remove(String menuId) =>
      _firestore.collection(FirestoreCollections.menus).doc(menuId).delete();
}
