/// The test registry snapshot must say what the registry CSV says, because
/// the CSV is what `sync-ingredients.yml` puts in production. A snapshot left
/// behind made every test and the tag scorecard read köttbuljong and gelatin
/// without meat long after production had it (BUT-2573).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tools/ingredient_snapshot.dart';

void main() {
  test('the committed snapshot matches the registry CSV', () {
    final committed = File(snapshotPath).readAsStringSync();
    final previous = (jsonDecode(committed) as List)
        .cast<Map<String, dynamic>>();
    final expected = encodeSnapshot(
      snapshotFromCsv(File(csvPath).readAsStringSync(), previous),
    );
    expect(
      committed == expected,
      isTrue,
      reason:
          '$snapshotPath differs from $csvPath. '
          'Run: dart run tools/ingredient_snapshot.dart',
    );
  });

  test('meat broths and gelatin carry meat in the snapshot', () {
    final rows = (jsonDecode(File(snapshotPath).readAsStringSync()) as List)
        .cast<Map<String, dynamic>>();
    final byId = {for (final r in rows) r['id']: r};
    for (final id in ['köttbuljong', 'beef-broth', 'gelatin', 'gelatinblad']) {
      expect(byId[id]?['properties'], contains('meat'), reason: id);
    }
  });
}
