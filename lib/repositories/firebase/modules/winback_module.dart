import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/repositories/firebase/startup_account_fields.dart';

class WinbackModule {
  WinbackModule(this._firestoreRepository);
  final FirestoreRepository _firestoreRepository;
  Future<Map<String, dynamic>> read(
    String userId,
    DateTime? lastSignIn,
  ) async => StartupAccountFields.read(
    firestore: _firestoreRepository.firestore,
    userId: userId,
    lastSignIn: lastSignIn,
    reader: AccountReader.winback,
    load: () async => (await _firestoreRepository.getDocument(
      _userDocRef(userId),
    )).data(),
  );
  Future<void> clear(String userId) async {
    final docRef = _userDocRef(userId);
    await docRef.update(<String, Object?>{
      'lastWinBackVariant': FieldValue.delete(),
      'lastWinBackChannel': FieldValue.delete(),
      'lastWinBackBucket': FieldValue.delete(),
      'lastWinBackSentAt': FieldValue.delete(),
    });
  }

  DocumentReference<Map<String, dynamic>> _userDocRef(String userId) {
    return _firestoreRepository.firestore
        .collection(FirestoreCollections.users)
        .doc(userId);
  }
}
