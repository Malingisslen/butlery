import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// BUT-2737: Firestore's automatic indexes sort the document id ascending
/// only. A query that sorts by the id alone, descending, is refused with
/// FAILED_PRECONDITION until `firestore.indexes.json` declares that index, and
/// neither the emulator nor a fake Firestore says so.
///
/// Every such query, with the collection each one reads, in file order.
const _sites = <String, List<String>>{
  'functions/src/analytics/detect-anomalies.ts': ['daily'],
  'functions/src/analytics/detect-pool-velocity.ts': ['pool_velocity_days'],
  'functions/src/family/on-household-allergen-share-written.ts': ['weeks'],
  'functions/src/family/on-household-written.ts': ['weeks'],
  'lib/repositories/anomaly_repository.dart': ['daily'],
  'lib/repositories/daily_snapshot_repository.dart': ['daily', 'daily'],
  'lib/repositories/engagement_repository.dart': ['daily'],
};

final _descendingId = RegExp(
  r'''\.orderBy\(\s*(?:[\w.]*\bdocumentId(?:\(\))?|['"]__name__['"])\s*,\s*'''
  r'''(?:descending:\s*true|['"]desc['"])''',
);

/// A descending sort right before it: the id then follows that field's
/// direction, which its own index already covers.
final _afterDescendingField = RegExp(
  r'''\.orderBy\([^()]*(?:descending:\s*true|['"]desc['"])\s*,?\s*\)\s*$''',
);

int _countIn(String source) {
  final code = source.replaceAll(
    RegExp(r'^\s*(?://|\*).*$', multiLine: true),
    '',
  );
  return _descendingId
      .allMatches(code)
      .where((m) => !_afterDescendingField.hasMatch(code.substring(0, m.start)))
      .length;
}

void main() {
  test('the scan tells an id-only descending sort from a tie-breaker', () {
    expect(_countIn('q.orderBy(FieldPath.documentId(), "desc")'), 1);
    expect(
      _countIn(
        'q\n  .orderBy(\n    FieldPath.documentId,\n    descending: true,\n  )',
      ),
      1,
    );
    expect(_countIn("q.orderBy('__name__', 'desc')"), 1);
    expect(_countIn('q.orderBy(FieldPath.documentId())'), 0);
    expect(
      _countIn(
        'q.orderBy("at", "desc")\n  .orderBy(FieldPath.documentId(), "desc")',
      ),
      0,
    );
    expect(
      _countIn('q.orderBy("at").orderBy(FieldPath.documentId(), "desc")'),
      1,
    );
  });

  test('every id-only descending query is listed with its collection', () {
    final found = <String, int>{};
    for (final (root, extension) in [
      ('lib', '.dart'),
      ('functions/src', '.ts'),
    ]) {
      for (final file in Directory(root).listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith(extension)) continue;
        final path = file.path.replaceAll(r'\', '/');
        if (path.contains('/__tests__/')) continue;
        final count = _countIn(file.readAsStringSync());
        if (count > 0) found[path] = count;
      }
    }

    expect(
      found,
      {for (final e in _sites.entries) e.key: e.value.length},
      reason:
          'A query that sorts by document id descending needs its own index. '
          'Declare it in firestore.indexes.json (collectionGroup, COLLECTION, '
          '__name__ DESCENDING) and list the query in _sites, or sort '
          'ascending. A query that also filters or sorts on a field needs '
          'that field in the index too.',
    );
  });

  test('every listed collection has the descending id index declared', () {
    final config =
        jsonDecode(File('firestore.indexes.json').readAsStringSync())
            as Map<String, dynamic>;
    final declared = <String>{
      for (final index
          in (config['indexes'] as List).cast<Map<String, dynamic>>())
        if (index['queryScope'] == 'COLLECTION')
          if (index['fields'] case [
            {'fieldPath': '__name__', 'order': 'DESCENDING'},
          ])
            index['collectionGroup'] as String,
    };
    final needed = {for (final names in _sites.values) ...names};

    expect(needed.difference(declared), isEmpty);
  });
}
