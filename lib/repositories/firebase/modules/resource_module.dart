import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firestore_repository.dart';

class ResourceModule {
  ResourceModule(this.firestoreRepository);
  final FirestoreRepository firestoreRepository;
  DocumentReference<Map<String, dynamic>> getResourceDocRef(String resourceId) {
    return firestoreRepository.firestore
        .collection(FirestoreCollections.realtimeResources)
        .doc(resourceId);
  }
}
