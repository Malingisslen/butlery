import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';

class MessageReactionsModule {
  MessageReactionsModule(this._firestoreRepository);
  final FirestoreRepository _firestoreRepository;
  Future<void> toggle(String messageId, String userId, String emoji) async {
    final messageRef = _firestoreRepository.firestore
        .collection(FirestoreCollections.messages)
        .doc(messageId);
    final field = 'reactions.$emoji';

    // Not a transaction: a transaction cannot run without a connection, and
    // arrayUnion/arrayRemove are applied on the server whatever the array
    // holds by then, so a reaction made offline is kept (BUT-2291).
    final doc = await messageRef.get();
    if (!doc.exists) {
      AppLogger.warning('Message $messageId not found for reaction toggle');
      return;
    }

    final reactions = doc.data()?['reactions'] as Map<String, dynamic>? ?? {};
    final currentVoters =
        (reactions[emoji] as List<dynamic>?)?.cast<String>() ?? [];

    await awaitOrLeaveQueued(
      messageRef.update({
        field: currentVoters.contains(userId)
            ? FieldValue.arrayRemove([userId])
            : FieldValue.arrayUnion([userId]),
      }),
      what: 'reaction on $messageId',
    );
  }
}
