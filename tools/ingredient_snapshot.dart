// Rebuilds the test registry snapshot (scripts/crf/data/firebase_ingredients.json)
// from the registry CSV that `sync-ingredients.yml` uploads to Firestore, so
// the tests and the tag scorecard read the properties production has.
//
//   dart run tools/ingredient_snapshot.dart
//
// The split rules are `csvToFirestore` in
// functions/src/admin/sync-ingredients-core.ts: properties on ",", Swedish
// aliases on ";" or a comma not followed by a digit. Rows keep the snapshot's
// order; rows the CSV adds go last, rows only the snapshot has stay as they are.
import 'dart:convert';
import 'dart:io';

import 'package:csv/csv.dart';

const csvPath = 'docs/tagging/data/Butlery_Ingredients_INGREDIENTS.csv';
const snapshotPath = 'scripts/crf/data/firebase_ingredients.json';

List<String> _split(String value, Pattern separator) => value
    .split(separator)
    .map((s) => s.trim())
    .where((s) => s.isNotEmpty)
    .toList();

final _aliasSeparator = RegExp(r';|,(?!\d)');

/// The snapshot the CSV describes, in the shape of [previous].
List<Map<String, dynamic>> snapshotFromCsv(
  String csvText,
  List<Map<String, dynamic>> previous,
) {
  final table = csv.decode(csvText);
  final header = [for (final cell in table.first) cell.toString()];
  final fromCsv = <String, Map<String, dynamic>>{};
  for (final cells in table.skip(1)) {
    if (cells.length < header.length) continue;
    final row = {
      for (var i = 0; i < header.length; i++) header[i]: cells[i].toString(),
    };
    final id = row['id']!.trim();
    if (id.isEmpty) continue;
    fromCsv[id] = {
      'id': id,
      'swedish': row['swedish']!.trim(),
      'english': row['english']!.trim().isEmpty
          ? row['swedish']!.trim()
          : row['english']!.trim(),
      'group': row['group']!.trim().isEmpty ? 'other' : row['group']!.trim(),
      'aliasesSv': _split(row['aliases_sv']!, _aliasSeparator),
      'aliasesEn': _split(row['aliases_en']!, _aliasSeparator),
      'searchTerms': _split(row['search_terms']!, _aliasSeparator),
      'properties': _split(row['properties']!, ','),
    };
  }

  Map<String, dynamic> merged(
    Map<String, dynamic> base,
    Map<String, dynamic> row,
  ) => {
    'id': row['id'],
    'swedish': row['swedish'],
    'english': row['english'],
    'group': row['group'],
    'aliasesSv': row['aliasesSv'],
    'aliasesEn': row['aliasesEn'],
    'searchTerms': row['searchTerms'],
    'isCompoundName': base['isCompoundName'] ?? false,
    'properties': row['properties'],
  };

  final out = <Map<String, dynamic>>[];
  for (final row in previous) {
    final fresh = fromCsv.remove(row['id']);
    out.add(fresh == null ? row : merged(row, fresh));
  }
  for (final fresh in fromCsv.values) {
    out.add(merged(const {}, fresh));
  }
  return out;
}

String encodeSnapshot(List<Map<String, dynamic>> rows) =>
    '${const JsonEncoder.withIndent('  ').convert(rows)}\n';

void main() {
  final previous = (jsonDecode(File(snapshotPath).readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();
  final rows = snapshotFromCsv(File(csvPath).readAsStringSync(), previous);
  File(snapshotPath).writeAsStringSync(encodeSnapshot(rows));
  stdout.writeln('Wrote ${rows.length} rows to $snapshotPath');
}
