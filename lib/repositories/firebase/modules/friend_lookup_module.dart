import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firebase/firebase_pages.dart';

class FriendLookupModule {
  FriendLookupModule(this._db);
  final FirebaseFirestore _db;
  DocumentReference<Map<String, dynamic>> request(String id) =>
      _db.collection(FirestoreCollections.socialRequests).doc(id);
  Future<Set<String>> friendIds(String uid) async {
    final rows = await FirebasePages.collect(
      _db
          .collection(FirestoreCollections.users)
          .doc(uid)
          .collection(FirestoreCollections.userFriends),
    );
    return rows.map((r) => r.id).toSet();
  }
}
