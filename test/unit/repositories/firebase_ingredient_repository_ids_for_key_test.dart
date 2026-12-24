/// Intent: `idsForKey` reports EVERY ingredient that owns a name or alias
/// key, so the id resolver can refuse an ambiguous name ("bringa" is beef and
/// lamb) that `findByAlias` would silently resolve to whichever doc loaded
/// last.
library;

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late FirebaseIngredientRepository repo;

  Future<void> seed(
    String id, {
    required String swedish,
    List<String> aliasesSv = const [],
    List<String> properties = const [],
  }) async {
    await firestore.collection(FirestoreCollections.ingredients).doc(id).set({
      'id': id,
      'swedish': swedish,
      'english': id,
      'group': 'protein/meat',
      'properties': properties,
      'aliasesSv': aliasesSv,
      'aliasesEn': <String>[],
    });
  }

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    await seed('beef-brisket', swedish: 'Oxbringa', aliasesSv: ['bringa']);
    await seed('lamb-brisket', swedish: 'Lammbringa', aliasesSv: ['bringa']);
    await seed('onion', swedish: 'Lök', aliasesSv: ['gul lök']);
    repo = FirebaseIngredientRepository(firestore: firestore);
  });

  test('an alias two ingredients share yields both ids', () async {
    expect(await repo.idsForKey('bringa'), {'beef-brisket', 'lamb-brisket'});
  });

  test('a unique name yields its one id, diacritics folded', () async {
    expect(await repo.idsForKey('lok'), {'onion'});
    expect(await repo.idsForKey('Lök'), {'onion'});
  });

  test('an alias yields the id of the ingredient that owns it', () async {
    expect(await repo.idsForKey('gul lok'), {'onion'});
  });

  test('an unknown name yields an empty set', () async {
    expect(await repo.idsForKey('zaatar'), isEmpty);
  });

  test('the returned set is a copy the caller cannot corrupt', () async {
    (await repo.idsForKey('bringa')).add('intruder');
    expect(await repo.idsForKey('bringa'), {'beef-brisket', 'lamb-brisket'});
  });

  group('idsNear', () {
    setUp(() async {
      await seed(
        'peanut-butter',
        swedish: 'Jordnötssmör',
        aliasesSv: ['jordnöts smör'],
        properties: ['peanut'],
      );
      await seed('stock', swedish: 'Buljong', properties: ['animal-product']);
    });

    test('a food with an allergen or an animal, one slip away', () async {
      expect(await repo.idsNear('jordnötssmö'), {'peanut-butter'});
      expect(await repo.idsNear('jordnotsssmor'), {'peanut-butter'});
      expect(await repo.idsNear('buljnog'), {'stock'});
    });

    test('a space is no slip, typed or in the name', () async {
      expect(await repo.idsNear('jordnöts smr'), {'peanut-butter'});
      expect(await repo.idsNear('jord nötssmör'), {'peanut-butter'});
    });

    test('not two slips away, nor a food with neither', () async {
      expect(await repo.idsNear('buljno'), isEmpty);
      expect(await repo.idsNear('oxbrnga'), isEmpty);
    });

    test('a food added to a loaded registry is found', () async {
      expect(await repo.idsNear('selleir'), isEmpty);
      await seed('celery', swedish: 'Selleri', properties: ['celery']);
      repo.clearCache();
      expect(await repo.idsNear('selleir'), {'celery'});
    });
  });
}
