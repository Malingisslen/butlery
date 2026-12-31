import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/core/constants/firestore_collections.dart';

class TagConfigModule {
  TagConfigModule(this._firestore);
  final FirebaseFirestore _firestore;
  static const _names = [
    'allergens',
    'dietary',
    'cuisines',
    'properties',
    'display',
  ];
  Future<List<DocumentSnapshot<Map<String, dynamic>>>> read({
    bool serverOnly = false,
  }) {
    final collection = _firestore.collection(FirestoreCollections.tagConfigs);
    return Future.wait([
      for (final id in _names)
        collection
            .doc(id)
            .get(
              serverOnly
                  ? const GetOptions(source: Source.server)
                  : const GetOptions(),
            ),
    ]);
  }
}
