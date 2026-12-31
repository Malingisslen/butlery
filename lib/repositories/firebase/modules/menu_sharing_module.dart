import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firebase/firebase_pages.dart';
import 'package:butlery/repositories/firebase/firestore_batch_utils.dart';
import 'package:butlery/repositories/firebase/rate_limit_stamp.dart';
import 'package:butlery/repositories/firebase/shared_content/shared_menu_owner_lookup.dart';
import 'package:butlery/repositories/firebase/menu_share_writes.dart';

class MenuSharingModule {
  MenuSharingModule(this._firestore);
  final FirebaseFirestore _firestore;
  Future<bool> share({
    required String userId,
    required String sharedByDisplayName,
    required String menuTitle,
    required Map<String, dynamic> menuData,
    required List<String> friendUserIds,
  }) async {
    // The shared document, every recipient's record and both rate-limit
    // stamps commit together, so a refused record cannot leave a shared
    // document that reaches nobody. Every record carries the shared
    // document's id, which is the id both stamps are keyed on.
    final sharedMenuRef = _firestore
        .collection(FirestoreCollections.sharedContent)
        .doc();
    final batch = _firestore.batch();
    batch.set(sharedMenuRef, menuData);
    stampRateLimit(
      batch,
      _firestore,
      userId: userId,
      type: 'shared_content',
      guardedDocId: sharedMenuRef.id,
    );
    stampRateLimit(
      batch,
      _firestore,
      userId: userId,
      type: 'received_menu',
      guardedDocId: sharedMenuRef.id,
    );

    for (final friendId in friendUserIds) {
      final shareRecordRef = _firestore
          .collection(FirestoreCollections.userSharedMenus)
          .doc(friendId)
          .collection(FirestoreCollections.receivedMenus)
          .doc(sharedMenuRef.id);

      batch.set(shareRecordRef, {
        'menuId': sharedMenuRef.id,
        'sharedMenuId': sharedMenuRef.id,
        'sharedByUserId': userId,
        'sharedByDisplayName': sharedByDisplayName,
        'menuTitle': menuTitle,
        'sharedAt': FieldValue.serverTimestamp(),
        'isViewed': false,
        'isImported': false,
      });
    }

    await batch.commit();
    return addMenuShareMembersOrWithdraw(
      _firestore,
      sharedMenuRef,
      sharerId: userId,
      recipientIds: friendUserIds,
    );
  }

  Future<Map<String, Set<String>>> recipients(String uid) {
    return SharedMenuOwnerLookup(
      _firestore.collection(FirestoreCollections.sharedContent),
      () => uid,
    ).recipientsByMenu();
  }

  Future<List<FirebaseRow>> own(String currentUserId, {bool ordered = true}) {
    final query = _firestore
        .collection(FirestoreCollections.sharedContent)
        .where('contentType', isEqualTo: 'menu')
        .where('sharedByUserId', isEqualTo: currentUserId)
        .where('isActive', isEqualTo: true);
    return FirebasePages.collect(
      ordered ? query.orderBy('sharedAt', descending: true) : query,
    );
  }

  Future<List<FirebaseRow>> received(
    String currentUserId, {
    bool ordered = true,
  }) {
    final query = _firestore
        .collection(FirestoreCollections.userSharedMenus)
        .doc(currentUserId)
        .collection(FirestoreCollections.receivedMenus);
    return FirebasePages.collect(
      ordered ? query.orderBy('sharedAt', descending: true) : query,
    );
  }

  Future<Map<String, Map<String, dynamic>>> readable(
    List<String> sharedMenuIds,
  ) => fetchReadableByIds(
    _firestore,
    FirestoreCollections.sharedContent,
    sharedMenuIds,
  );
  Future<DocumentSnapshot<Map<String, dynamic>>> read(String sharedMenuId) =>
      _firestore
          .collection(FirestoreCollections.sharedContent)
          .doc(sharedMenuId)
          .get();
  Future<void> imported(String currentUserId, String sharedMenuId) => _firestore
      .collection(FirestoreCollections.userSharedMenus)
      .doc(currentUserId)
      .collection(FirestoreCollections.receivedMenus)
      .doc(sharedMenuId)
      .update({
        'isImported': true,
        'importedAt': FieldValue.serverTimestamp(),
      });
  Future<void> viewed(String currentUserId, String sharedMenuId) => _firestore
      .collection(FirestoreCollections.userSharedMenus)
      .doc(currentUserId)
      .collection(FirestoreCollections.receivedMenus)
      .doc(sharedMenuId)
      .update({
        'isViewed': true,
        'viewedAt': FieldValue.serverTimestamp(),
      });
  Future<void> withdraw(String sharedMenuId) => _firestore
      .collection(FirestoreCollections.sharedContent)
      .doc(sharedMenuId)
      .update({
        'isActive': false,
        'deletedAt': FieldValue.serverTimestamp(),
      });
}
