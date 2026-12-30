import 'package:butlery/repositories/firebase/modules/firestore_transaction_boundary.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';

class ImportUsageModule {
  ImportUsageModule(this._firestoreRepo);
  final FirestoreRepository _firestoreRepo;
  DocumentReference<Map<String, dynamic>> _getRateLimitDoc(String userId) {
    return _firestoreRepo.firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.userRateLimits)
        .doc('imports');
  }

  /// The server's AI cost ledger. Read on every AI check, never cached: the
  /// server writes it after each call.
  Future<ServerLlmCost> serverCost(String userId, DateTime now) async {
    final doc = await _firestoreRepo.firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.userRateLimits)
        .doc(ServerLlmCost.docId)
        .get();
    return ServerLlmCost.fromFirestore(doc.data(), now);
  }

  Future<UsageLimits> read(String userId) async {
    final doc = await _getRateLimitDoc(userId).get();
    if (!doc.exists) {
      return UsageLimits.empty();
    } else {
      return UsageLimits.fromFirestore(doc.data()!);
    }
  }

  Future<void> change(
    String userId,
    UsageLimits Function(UsageLimits) transform,
  ) {
    final docRef = _getRateLimitDoc(userId);
    return runTransactionWithNativeErrors<void>(_firestoreRepo.firestore, (
      transaction,
    ) async {
      final doc = await transaction.get(docRef);
      final currentData = doc.exists ? doc.data()! : <String, dynamic>{};
      final usage = UsageLimits.fromFirestore(currentData);

      // Calculate updated usage with window resets
      final updated = transform(usage);

      // The whole document, never a merge: the rules admit only the keys
      // `toFirestore()` writes, and a merge would carry along any other key
      // already stored and be refused.
      transaction.set(docRef, updated.toFirestore());
    });
  }
}
