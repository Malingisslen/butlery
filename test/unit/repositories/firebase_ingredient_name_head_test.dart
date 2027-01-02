/// BUT-2573: the fuzzy name match over the committed registry snapshot. A name
/// found inside another word counts only as that word's head, so a recipe row
/// is never read as an unrelated food that happens to share letters with it
/// ("randigt fläsk" as läsk made a pork dish vegetarian). The pairs are run
/// through `findByName` on the real registry, not on a hand-made one.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late FirebaseIngredientRepository repo;

  setUpAll(() async {
    final raw =
        jsonDecode(
              File(
                'scripts/crf/data/firebase_ingredients.json',
              ).readAsStringSync(),
            )
            as List;
    final firestore = FakeFirebaseFirestore();
    for (final row in raw.cast<Map<String, dynamic>>()) {
      await firestore
          .collection(FirestoreCollections.ingredients)
          .doc(row['id'] as String)
          .set(row);
    }
    repo = FirebaseIngredientRepository(firestore: firestore);
    await repo.initialize();
  });

  Future<String?> match(String name) async =>
      (await repo.findByName(name))?.swedish;

  group('a name inside another word is not that food', () {
    for (final (input, wrong) in [
      ('randigt flask', 'läsk'),
      ('persikor', 'sik'),
      ('spada skott', 'kött'),
      ('nymald svartpepp', 'mal'),
      ('lantleverkorv', 'nötlever'),
      ('plommontomater', 'plommon'),
      ('korv', 'korvbröd'),
      ('korv', 'färsk körvel'),
      ('thailandsk', 'thailändsk fisksås'),
      ('och', 'brioche'),
      ('alternativ', 'kokosaminos'),
      ('likor', 'körsbär i likör'),
    ]) {
      test('"$input" is not $wrong', () async {
        expect(await match(input), isNot(wrong));
      });
    }
  });

  test('randigt fläsk is pork, so a vegetarian check sees meat', () async {
    final row = await repo.findByName('randigt flask');
    expect(row?.properties, contains('meat'));
  });

  test('jordnötssås is peanut sauce, not peanuts', () async {
    expect((await repo.findByName('jordnotssas'))?.id, 'satay-sauce');
  });

  test('a lone describing word finds nothing rather than a guess', () async {
    expect(await match('thailandsk'), isNull);
    expect(await match('frukostflingor'), isNull);
  });

  group('a compound whose first part is a food with more in it reads '
      'unknown, not as its head', () {
    for (final input in [
      'valnotsbrod',
      'hasselnotsmor',
      'pistagepasta',
      'mandelyoghurt',
      'sojasmor',
      'valnotsragbrod',
      'jordnotsglaserad kyckling',
      'sesamstekt kyckling',
      'parmesangratinerad fisk',
      'ostfylld kyckling',
    ]) {
      test('"$input" finds nothing', () async {
        expect(await match(input), isNull);
      });
    }
  });

  group('a name that is the head of the word is still found', () {
    for (final (input, expected) in [
      ('sotmandel', 'mandel'),
      ('skallad, mald sotmandel', 'mandel'),
      ('mogna tomat', 'tomat'),
      ('vitor', 'äggvitor'),
      ('oliv', 'oliver'),
      ('vindruvor grona', 'vindruvor'),
      ('avokad', 'avokado'),
      ('nymald svartpepp', 'svartpeppar'),
      ('vegansk ost', 'vegansk ost riven'),
      ('persikor', 'persika'),
    ]) {
      test('"$input" is $expected', () async {
        expect(await match(input), expected);
      });
    }
  });

  test('an ending is no match when a food before it adds something', () async {
    expect(await match('sesame almond milk'), isNull);
    expect(await match('unsweetened almond milk'), 'mandeldryck');
  });

  test('an alias that only describes names no food', () async {
    for (final word in ['mix', 'unsweetened', 'styckfrysta']) {
      expect(await match(word), isNull, reason: word);
    }
  });

  test('no list of other names can hold a word that only describes', () async {
    for (final list in ['aliasesSv', 'aliasesEn', 'searchTerms']) {
      final firestore = FakeFirebaseFirestore();
      await firestore.collection(FirestoreCollections.ingredients).doc('x').set(
        {
          'id': 'x',
          'swedish': 'pesto',
          'english': 'pesto',
          'group': 'other/condiment',
          'properties': ['dairy'],
          list: ['mix', 'basilikasås'],
        },
      );
      final one = FirebaseIngredientRepository(firestore: firestore);
      await one.initialize();
      expect(await one.findByName('mix'), isNull, reason: list);
      expect((await one.findByName('basilikasås'))?.id, 'x', reason: list);
    }
  });
}
