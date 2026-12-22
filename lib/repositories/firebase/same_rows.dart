import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:collection/collection.dart';

/// Whether [a] and [b] hold the same documents with the same content, so that
/// only their metadata (cache or server, waiting writes) can differ.
bool sameRows(
  QuerySnapshot<Map<String, dynamic>> a,
  QuerySnapshot<Map<String, dynamic>> b,
) {
  if (a.docs.length != b.docs.length) return false;
  const equality = DeepCollectionEquality();
  for (var i = 0; i < a.docs.length; i++) {
    if (a.docs[i].id != b.docs[i].id) return false;
    if (!equality.equals(a.docs[i].data(), b.docs[i].data())) return false;
  }
  return true;
}
