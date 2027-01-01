import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/extensions/iterable_extensions.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rxdart/rxdart.dart';

/// Only listens to the participants of the open conversation.
class TypingModule {
  TypingModule(this._store);
  final FirestoreRepository _store;

  CollectionReference<Map<String, dynamic>> get _participants =>
      _store.firestore.collection(FirestoreCollections.presence);

  Future<void> setTyping(String uid, String conversationId, bool typing) =>
      _participants.doc(uid).set({
        'typingIn': {
          conversationId: typing
              ? FieldValue.serverTimestamp()
              : FieldValue.delete(),
        },
      }, SetOptions(merge: true));

  Future<void> delete(String uid) => _participants.doc(uid).delete();

  Stream<Map<String, Map<String, dynamic>>> watchParticipants(
    Iterable<String> participants,
  ) {
    final ids = participants.toSet().toList(growable: false);
    if (ids.isEmpty) return Stream.value(const {});
    final streams = ids
        .chunked(kFirestoreWhereInLimit)
        .map(
          (chunk) => _participants
              .where(FieldPath.documentId, whereIn: chunk)
              .limit(chunk.length)
              .snapshots()
              .map((page) => {for (final doc in page.docs) doc.id: doc.data()}),
        )
        .toList();
    if (streams.length == 1) return streams.single;
    return Rx.combineLatestList(
      streams,
    ).map((pages) => {for (final page in pages) ...page});
  }
}
