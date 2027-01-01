import 'package:butlery/core/extensions/iterable_extensions.dart';
import 'package:butlery/repositories/firebase/firebase_pages.dart';
import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/models/friend_request.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firebase/rate_limit_stamp.dart';

/// Firebase synchronization operations for friends data.
/// Handles direct Firebase operations for friend requests, friend relationships,
/// and blocked users synchronization.
class FriendsFirebaseSyncOperations {
  final FirebaseFirestore firestore;
  final String? Function() getCurrentUserId;

  FriendsFirebaseSyncOperations({
    required this.firestore,
    required this.getCurrentUserId,
  });

  /// Sync friend request to Firebase
  Future<void> syncFriendRequestToFirebase(FriendRequest request) async {
    try {
      final ref = firestore
          .collection(FirestoreCollections.socialRequests)
          .doc();
      final batch = firestore.batch();
      batch.set(ref, {
        'type': 'friend',
        'fromUserId': request.fromUserId,
        'toUserId': request.toUserId,
        'message': request.message,
        'sentAt': request.sentAt,
        'status': request.status.toString().split('.').last,
      });
      stampRateLimit(
        batch,
        firestore,
        userId: request.fromUserId,
        type: 'social_requests',
        guardedDocId: ref.id,
      );
      await batch.commit();
      AppLogger.success('Synced friend request to Firebase');
    } catch (e) {
      AppLogger.error('Failed to sync friend request to Firebase', e);
      rethrow;
    }
  }

  /// Update friend request status in Firebase.
  /// For cancellation (by sender), uses delete since Firestore rules only
  /// allow the recipient to update status. The delete rule permits both parties.
  ///
  /// Only unanswered friend requests are touched: an answered one, or a group
  /// invitation, between the same two people stays in the collection.
  Future<void> updateFriendRequestStatus(FriendRequest request) async {
    try {
      final pending = await FirebasePages.collect(
        firestore
            .collection(FirestoreCollections.socialRequests)
            .where('fromUserId', isEqualTo: request.fromUserId)
            .where('toUserId', isEqualTo: request.toUserId)
            .where('type', isEqualTo: 'friend')
            .where('status', isEqualTo: FriendRequestStatus.pending.name),
      );
      for (final page in pending.chunked(FirebasePages.size)) {
        final batch = firestore.batch();
        for (final doc in page) {
          if (request.status == FriendRequestStatus.cancelled) {
            // Firestore rules block sender updates, so a cancel deletes.
            batch.delete(doc.reference);
          } else {
            batch.update(doc.reference, {
              'status': request.status.name,
              'respondedAt': request.respondedAt ?? clock.now(),
            });
          }
        }
        await batch.commit();
      }
      AppLogger.success('Updated friend request status in Firebase');
    } catch (e) {
      AppLogger.error('Failed to update friend request status', e);
      rethrow;
    }
  }

  /// Sync friend to Firebase
  /// WARNING: Do not use for friend request acceptance.
  /// Use FriendRelationshipRepository.addMutualFriends() instead, which properly handles
  /// atomic operations, counter updates, and consistent field structures.
  /// This method uses different field names and doesn't update friendsCount.
  Future<void> syncFriendToFirebase(UserProfile friend) async {
    try {
      final userId = getCurrentUserId();
      if (userId == null) return;

      // Add to friends subcollection
      await firestore
          .collection(FirestoreCollections.users)
          .doc(userId)
          .collection(FirestoreCollections.userFriends)
          .doc(friend.uid)
          .set({
            'friendSince': clock.now(),
            'displayName': friend.displayName,
            'displayNameLower': friend.displayName.toLowerCase(),
          });

      // Also add reverse relationship
      await firestore
          .collection(FirestoreCollections.users)
          .doc(friend.uid)
          .collection(FirestoreCollections.userFriends)
          .doc(userId)
          .set({
            'friendSince': clock.now(),
          });

      AppLogger.success('Synced friend to Firebase');
    } catch (e) {
      AppLogger.error('Failed to sync friend to Firebase', e);
      rethrow;
    }
  }

  /// Remove friend from Firebase
  Future<void> removeFriendFromFirebase(String friendId) async {
    try {
      final userId = getCurrentUserId();
      if (userId == null) return;

      // Remove from friends subcollection
      await firestore
          .collection(FirestoreCollections.users)
          .doc(userId)
          .collection(FirestoreCollections.userFriends)
          .doc(friendId)
          .delete();

      // Also remove reverse relationship
      await firestore
          .collection(FirestoreCollections.users)
          .doc(friendId)
          .collection(FirestoreCollections.userFriends)
          .doc(userId)
          .delete();

      AppLogger.success('Removed friend from Firebase');
    } catch (e) {
      AppLogger.error('Failed to remove friend from Firebase', e);
      rethrow;
    }
  }
}
