import 'dart:convert';
import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:butlery/models/tagging/nutrition_review.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/services/nutrition/nutrition_review_service.dart';

NutritionReviewService _serviceFor(Object body, {FirestoreRepository? repo}) =>
    NutritionReviewService(
      httpClient: MockClient(
        (_) async => http.Response.bytes(utf8.encode(jsonEncode(body)), 200),
      ),
      firestore: repo,
    );

void main() {
  test('loadReview parses every field of a row and its comparisons', () async {
    final data = await _serviceFor({
      'rows': [
        {
          'id': 'namn-linser',
          'sig': 'abc123',
          'name': 'linser',
          'group': 'baljvaxt',
          'kind': 'food',
          'foodId': '3824',
          'food': 'Gröna linser',
          'state': 'burk',
          'gPerDl': '80',
          'units': 'burk:240',
          'extra': 'bruna linser',
          'check': 'agent',
          'verdict': 'flag',
          'uncompared': true,
          'uses': 7,
          'cmp': [
            {
              'unit': 'dl',
              'src': 'mvt',
              'ours': '80',
              'g': '100.0',
              'name': 'Linser, grønne',
              'dev': -20,
              'flag': true,
              'approx': false,
            },
            {
              'unit': 'st',
              'src': 'usda',
              'ours': '50',
              'g': '48.5',
              'name': 'Lentils',
              'dev': 3,
              'flag': false,
              'approx': true,
            },
          ],
        },
      ],
      'missing': [
        {'id': 'x1', 'name': 'ingefära', 'group': 'krydda'},
      ],
    }).loadReview();

    final r = data.rows.single;
    expect(r.id, 'namn-linser');
    expect(r.sig, 'abc123');
    expect(r.name, 'linser');
    expect(r.kind, 'food');
    expect(r.group, 'baljvaxt');
    expect(r.foodId, '3824');
    expect(r.food, 'Gröna linser');
    expect(r.state, 'burk');
    expect(r.gPerDl, '80');
    expect(r.units, 'burk:240');
    expect(r.extraNames, 'bruna linser');
    expect(r.check, 'agent');
    expect(r.verdict, NutritionRowVerdict.flag);
    expect(r.uncompared, isTrue);
    expect(r.uses, 7);
    final a = r.comparisons[0];
    expect(
      (a.source, a.unit, a.ours, a.theirs, a.foodName, a.deviation, a.flagged),
      ('mvt', 'dl', '80', '100.0', 'Linser, grønne', -20, true),
    );
    expect(a.approx, isFalse);
    final b = r.comparisons[1];
    expect(
      (b.source, b.theirs, b.deviation, b.approx),
      ('usda', '48.5', 3, true),
    );
    expect(data.missing.single.name, 'ingefära');
  });

  test('the verdict reads flag, mixed and defaults to ok', () async {
    Map<String, dynamic> row(String id, [String? verdict]) => {
      'id': id,
      'verdict': ?verdict,
    };
    final data = await _serviceFor({
      'rows': [row('a', 'flag'), row('b', 'mixed'), row('c')],
      'missing': <Object>[],
    }).loadReview();
    expect(
      [for (final r in data.rows) r.verdict],
      [
        NutritionRowVerdict.flag,
        NutritionRowVerdict.mixed,
        NutritionRowVerdict.ok,
      ],
    );
    expect([for (final r in data.rows) r.isFlagged], [true, false, false]);
  });

  test('a body that is not a JSON object is a load failure', () async {
    final service = _serviceFor(<Object>[]);
    expect(
      service.loadReview(),
      throwsA(
        isA<NutritionReviewLoadException>().having(
          (e) => e.statusCode,
          'statusCode',
          0,
        ),
      ),
    );
  });

  test('the committed review file parses with comparisons intact', () async {
    final json =
        jsonDecode(
              File(
                'docs/tagging/data/naring_granskning.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    final data = NutritionReviewData.fromJson(json);
    expect(data.rows.length, (json['rows'] as List).length);
    expect(data.rows.any((r) => r.comparisons.isNotEmpty), isTrue);
    expect(data.rows.any((r) => r.isFlagged), isTrue);
    expect(data.rows.any((r) => r.uses > 0), isTrue);
    expect(data.missing, isNotEmpty);
  });

  group('loadLvRefs', () {
    late FakeFirebaseFirestore fake;
    late FirestoreRepository repo;

    setUp(() {
      fake = FakeFirebaseFirestore();
      repo = FirestoreRepository(firestore: fake);
    });

    test(
      'reads the admin document and skips entries that are no maps',
      () async {
        await fake.doc('admin_data/naring_lv').set({
          'refs': {
            'a': {
              'name': 'Havregryn',
              'unit': 'dl',
              'grams': 45,
              'approx': true,
            },
            'b': 'skräp',
          },
        });
        final refs = await _serviceFor({}, repo: repo).loadLvRefs();
        expect(refs.keys, ['a']);
        expect(refs['a']!.name, 'Havregryn');
        expect(refs['a']!.unit, 'dl');
        expect(refs['a']!.grams, 45);
        expect(refs['a']!.approx, isTrue);
      },
    );

    test('a missing document or a refs that is no map gives none', () async {
      expect(await _serviceFor({}, repo: repo).loadLvRefs(), isEmpty);
      await fake.doc('admin_data/naring_lv').set({'refs': 'fel'});
      expect(await _serviceFor({}, repo: repo).loadLvRefs(), isEmpty);
    });

    test('without a repository the weights are none', () async {
      expect(await _serviceFor({}).loadLvRefs(), isEmpty);
    });
  });
}
