import 'package:cloud_firestore/cloud_firestore.dart';

class OnboardingModule {
  OnboardingModule(this._firestore);
  final FirebaseFirestore _firestore;
  DocumentReference<Map<String, dynamic>> _progressDoc(String userId) {
    return _firestore
        .collection('users')
        .doc(userId)
        .collection('onboarding')
        .doc('progress');
  }

  Future<Map<String, dynamic>?> read(String uid) async =>
      (await _progressDoc(uid).get()).data();
  Future<void> save(String userId, String step, bool isFinalStep) =>
      _progressDoc(userId).set({
        'step': step,
        'completedAt': Timestamp.now(),
        'completed': isFinalStep,
      }, SetOptions(merge: true));
}
