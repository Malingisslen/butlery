import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rxdart/rxdart.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/social_request.dart';

/// The list and recipe invitations that wait for the user's answer, read by
/// one listener however many views show them (BUT-2660). It runs for as long
/// as anyone listens.
///
/// While recipe invitations are off it asks for list invitations alone.
class IncomingInvitations {
  IncomingInvitations({
    required FirebaseFirestore firestore,
    required bool Function() recipeInvitationsOn,
  }) : _firestore = firestore,
       _recipeInvitationsOn = recipeInvitationsOn;

  static const int _perType = 50;

  final FirebaseFirestore _firestore;
  final bool Function() _recipeInvitationsOn;

  /// By what is asked for: a listener that began before recipe invitations
  /// were switched on does not have them.
  final Map<({String userId, bool withRecipes}), Stream<List<SocialRequest>>>
  _live = {};

  /// Pending, unexpired invitations of [type] addressed to [userId], newest
  /// first.
  Stream<List<SocialRequest>> watch(String userId, SocialRequestType type) =>
      Rx.defer(() => _shared(userId), reusable: true).map(
        (rows) => [
          for (final row in rows)
            if (row.type == type && !row.isExpired) row,
        ]..sort((a, b) => b.sentAt.compareTo(a.sentAt)),
      );

  Stream<List<SocialRequest>> _shared(String userId) {
    final key = (userId: userId, withRecipes: _recipeInvitationsOn());
    final running = _live[key];
    if (running != null) return running;

    late final Stream<List<SocialRequest>> started;
    void ended() {
      if (identical(_live[key], started)) _live.remove(key);
    }

    started = _query(userId, withRecipes: key.withRecipes)
        .snapshots()
        .map(
          (snapshot) => [
            for (final doc in snapshot.docs)
              SocialRequest.fromMap(doc.id, doc.data()),
          ],
        )
        .doOnError((_, _) => ended())
        .doOnCancel(ended)
        .shareReplay(maxSize: 1);
    return _live[key] = started;
  }

  /// Equality filters only (`whereIn` is several of them), so the automatic
  /// single-field indexes serve it; the order is applied in [watch].
  Query<Map<String, dynamic>> _query(
    String userId, {
    required bool withRecipes,
  }) {
    final addressed = _firestore
        .collection(FirestoreCollections.socialRequests)
        .where('toUserId', isEqualTo: userId);
    final types = [
      SocialRequestType.listInvitation.name,
      if (withRecipes) SocialRequestType.recipeInvitation.name,
    ];
    return (withRecipes
            ? addressed.where('type', whereIn: types)
            : addressed.where('type', isEqualTo: types.single))
        .where('status', isEqualTo: SocialRequestStatus.pending.name)
        .limit(_perType * types.length);
  }
}
