import 'dart:convert';
import 'dart:io';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

class NoUserIngredients extends Fake implements UserIngredientRepository {
  @override
  Future<IngredientData?> findByName(String userId, String name) async => null;
}

/// The ingredient registry the tagging tests run over: the committed snapshot,
/// read by the repository the app uses.
Future<FirebaseIngredientRepository> registrySnapshot() async {
  final firestore = FakeFirebaseFirestore();
  final rows =
      jsonDecode(
            File(
              'scripts/crf/data/firebase_ingredients.json',
            ).readAsStringSync(),
          )
          as List;
  for (final row in rows.cast<Map<String, dynamic>>()) {
    await firestore
        .collection(FirestoreCollections.ingredients)
        .doc(row['id'] as String)
        .set(row);
  }
  final repo = FirebaseIngredientRepository(firestore: firestore);
  await repo.initialize();
  return repo;
}
