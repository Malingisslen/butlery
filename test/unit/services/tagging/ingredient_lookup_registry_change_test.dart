library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';

import '../../../infrastructure/helpers/registry_snapshot.dart';

class _Registry extends FirebaseIngredientRepository {
  _Registry({required super.firestore});

  final listening = <void Function()>[];

  @override
  void addCacheInvalidationListener(void Function() listener) {
    listening.add(listener);
    super.addCacheInvalidationListener(listener);
  }

  @override
  void removeCacheInvalidationListener(void Function() listener) {
    listening.remove(listener);
    super.removeCacheInvalidationListener(listener);
  }
}

void main() {
  late FakeFirebaseFirestore firestore;
  late _Registry registry;
  late IngredientLookupService service;

  Future<void> seed(List<String> properties, int hour) =>
      firestore.collection(FirestoreCollections.ingredients).doc('a').set({
        'id': 'a',
        'swedish': 'kanel',
        'english': 'cinnamon',
        'group': 'spice',
        'properties': properties,
        'aliasesSv': <String>[],
        'aliasesEn': <String>[],
        'updatedAt': Timestamp.fromDate(DateTime.utc(2026, 1, 1, hour)),
      });

  Future<List<String>> properties() async => [
    ...(await service.lookupIngredients([
      'kanel',
    ])).matched.single.properties,
  ];

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    await seed(const [], 12);
    registry = _Registry(firestore: firestore);
    service = IngredientLookupService(
      ingredientRepository: registry,
      userIngredientRepository: NoUserIngredients(),
    );
    await service.initialize();
  });

  test(
    'an answer already looked up is dropped when the registry changes',
    () async {
      expect(await properties(), isEmpty);

      await seed(const ['contains-gluten'], 13);
      await registry.refreshTo(DateTime.utc(2026, 1, 1, 13));

      expect(await properties(), ['contains-gluten']);
    },
  );

  test('dispose stops listening to the registry', () async {
    expect(registry.listening, hasLength(1));

    await service.dispose();

    expect(registry.listening, isEmpty);
  });
}
