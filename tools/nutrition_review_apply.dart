/// Brings Malin's marks from the private review page (BUT-2499 del G) into
/// her review file, once, when the admin view's Nutrition tab takes over.
///
/// ```
/// dart run tools/nutrition_review_apply.dart <marks.json>
/// ```
///
/// `<marks.json>` is the page's `marks` collection as the artefact database
/// returns it: a JSON array or one JSON object per line, each a mark
/// `{id, s, t, at, sig}` or a document wrapping one under `data`.
///
/// A mark whose page signature still matches the row becomes a line in
/// `nutrition_malin_review.csv` under the row's current signature, "ok" or
/// "fel" with her comment. Marks made on values that have changed since, and
/// marks on ingredients with no row, are printed for the thread to act on.
/// NUTRITION.csv is not touched.
library;

import 'dart:convert';
import 'dart:io';

import 'nutrition_review_data.dart'
    show csvCell, legacyRowSig, reviewHeader, reviewPath, rowKey, rowSig;
import 'nutrition_table_build.dart' show nutritionCsvPath, parseCsv;

List<Map<String, dynamic>> readMarks(String text) {
  final trimmed = text.trim();
  final raw = trimmed.startsWith('[')
      ? jsonDecode(trimmed) as List
      : [
          for (final l in const LineSplitter().convert(trimmed))
            if (l.trim().isNotEmpty) jsonDecode(l),
        ];
  return [
    for (final m in raw.cast<Map<String, dynamic>>())
      (m['data'] as Map<String, dynamic>?) ?? m,
  ];
}

/// A comment as one safe CSV cell: one line, no control characters, and a
/// spreadsheet formula prefix defused.
String cleanComment(String text) {
  final flat = text
      .replaceAll(RegExp(r'[\x00-\x1f\x7f]+'), ' ')
      .replaceAll(RegExp(r' +'), ' ')
      .trim();
  return RegExp(r'^[=+\-@]').hasMatch(flat) ? "'$flat" : flat;
}

/// The review file with [marks] applied: a mark replaces any earlier line
/// for its row.
({String text, List<String> wrong, List<String> stale, int ok}) applyMarks(
  List<Map<String, dynamic>> marks,
  List<Map<String, String>> rows,
  String reviewText,
  String today,
) {
  final byKey = {for (final r in rows) rowKey(r): r};
  final lines = <String, String>{
    for (final e in parseCsv(reviewText))
      e['key']!: [
        for (final c in reviewHeader.split(',')) csvCell(e[c] ?? ''),
      ].join(','),
  };
  final wrong = <String>[], stale = <String>[];
  var ok = 0;
  for (final m in marks) {
    final id = m['id'] as String? ?? '';
    final row = byKey[id];
    final comment = cleanComment(m['t'] as String? ?? '');
    final status = m['s'] == 'ok' ? 'ok' : 'fel';
    if (row == null) {
      wrong.add('$id (utan livsmedel): $comment');
    } else if (m['sig'] != legacyRowSig(row)) {
      stale.add('$id: markerad $status på äldre värden: $comment');
    } else if (status == 'fel' && comment.isEmpty) {
      stale.add('$id: markerad fel utan kommentar');
    } else {
      if (status == 'ok') ok++;
      if (status == 'fel') wrong.add('$id: $comment');
      lines[id] = [
        id,
        rowSig(row),
        status,
        comment,
        today,
      ].map(csvCell).join(',');
    }
  }
  final keys = lines.keys.toList()..sort();
  return (
    text: '${[reviewHeader, for (final k in keys) lines[k]].join('\n')}\n',
    wrong: wrong,
    stale: stale,
    ok: ok,
  );
}

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('usage: dart run tools/nutrition_review_apply.dart <marks>');
    exit(64);
  }
  final result = applyMarks(
    readMarks(File(args.first).readAsStringSync()),
    parseCsv(File(nutritionCsvPath).readAsStringSync()),
    File(reviewPath).readAsStringSync(),
    DateTime.now().toIso8601String().substring(0, 10),
  );
  File(reviewPath).writeAsStringSync(result.text);
  stdout
    ..writeln('Stämmer: ${result.ok}')
    ..writeln('Fel att åtgärda: ${result.wrong.length}')
    ..writeAll(result.wrong.map((w) => '  $w\n'))
    ..writeln('Markerade på äldre värden: ${result.stale.length}')
    ..writeAll(result.stale.map((w) => '  $w\n'))
    ..writeln('Kör sedan: dart run tools/nutrition_table_build.dart');
}
